//! Integrated loudness (ITU-R BS.1770-4 / EBU R128): K-weighting, 400 ms blocks
//! with 75 % overlap, absolute (-70 LUFS) and relative (-10 LU) gates.
//!
//! Measured on the analysis stream (16 kHz mono downmix), so it costs one
//! biquad pair per sample and no extra decode. A mono measurement of a stereo
//! programme reads about 3 dB below its stereo LUFS; that is the loudness a
//! listener hears with both ears, the right basis for evening shows out.

/// One second-order IIR section (direct form I).
#[derive(Clone, Copy)]
struct Biquad {
    b: [f64; 3],
    a: [f64; 2],
    x: [f64; 2],
    y: [f64; 2],
}

impl Biquad {
    fn new(b: [f64; 3], a: [f64; 2]) -> Self {
        Self {
            b,
            a,
            x: [0.0; 2],
            y: [0.0; 2],
        }
    }

    #[inline]
    fn run(&mut self, x: f64) -> f64 {
        let y = self.b[0] * x + self.b[1] * self.x[0] + self.b[2] * self.x[1]
            - self.a[0] * self.y[0]
            - self.a[1] * self.y[1];
        self.x = [x, self.x[0]];
        self.y = [y, self.y[0]];
        y
    }
}

/// The K-weighting filter for any sample rate (coefficients as in libebur128).
fn k_weighting(rate: f64) -> (Biquad, Biquad) {
    use std::f64::consts::PI;
    // Stage 1: high shelf, +4 dB above ~1.7 kHz (head effects).
    let (f0, g, q) = (1681.974450955533, 3.999843853973347, 0.7071752369554196);
    let k = (PI * f0 / rate).tan();
    let vh = 10f64.powf(g / 20.0);
    let vb = vh.powf(0.4996667741545416);
    let a0 = 1.0 + k / q + k * k;
    let shelf = Biquad::new(
        [
            (vh + vb * k / q + k * k) / a0,
            2.0 * (k * k - vh) / a0,
            (vh - vb * k / q + k * k) / a0,
        ],
        [2.0 * (k * k - 1.0) / a0, (1.0 - k / q + k * k) / a0],
    );
    // Stage 2: high pass at ~38 Hz (RLB).
    let (f0, q) = (38.13547087602444, 0.5003270373238773);
    let k = (PI * f0 / rate).tan();
    let a0 = 1.0 + k / q + k * k;
    let hp = Biquad::new(
        [1.0, -2.0, 1.0],
        [2.0 * (k * k - 1.0) / a0, (1.0 - k / q + k * k) / a0],
    );
    (shelf, hp)
}

pub struct LoudnessMeter {
    shelf: Biquad,
    hp: Biquad,
    /// Samples per 100 ms (a quarter block).
    hop: usize,
    acc: f64,
    n: usize,
    /// Mean squares of the last 4 quarters.
    quarters: [f64; 4],
    seen: usize,
    /// Mean square of every 400 ms block.
    blocks: Vec<f64>,
}

const ABSOLUTE_GATE: f64 = -70.0;

fn lufs(z: f64) -> f64 {
    -0.691 + 10.0 * z.log10()
}

impl LoudnessMeter {
    pub fn new(rate: u32) -> Self {
        let (shelf, hp) = k_weighting(rate as f64);
        Self {
            shelf,
            hp,
            hop: (rate as usize / 10).max(1),
            acc: 0.0,
            n: 0,
            quarters: [0.0; 4],
            seen: 0,
            blocks: Vec::new(),
        }
    }

    pub fn push(&mut self, pcm: &[f32]) {
        for &s in pcm {
            let y = self.hp.run(self.shelf.run(s as f64));
            self.acc += y * y;
            self.n += 1;
            if self.n == self.hop {
                self.quarters[self.seen % 4] = self.acc / self.hop as f64;
                self.seen += 1;
                if self.seen >= 4 {
                    self.blocks.push(self.quarters.iter().sum::<f64>() / 4.0);
                }
                self.acc = 0.0;
                self.n = 0;
            }
        }
    }

    /// Integrated loudness in LUFS; `None` for silence or under 400 ms.
    pub fn integrated(&self) -> Option<f64> {
        let loud: Vec<f64> = self
            .blocks
            .iter()
            .copied()
            .filter(|&z| z > 0.0 && lufs(z) > ABSOLUTE_GATE)
            .collect();
        if loud.is_empty() {
            return None;
        }
        let relative = lufs(loud.iter().sum::<f64>() / loud.len() as f64) - 10.0;
        let gated: Vec<f64> = loud.into_iter().filter(|&z| lufs(z) > relative).collect();
        if gated.is_empty() {
            return None;
        }
        Some(lufs(gated.iter().sum::<f64>() / gated.len() as f64))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sine(rate: u32, freq: f64, amp: f64, seconds: f64) -> Vec<f32> {
        let n = (rate as f64 * seconds) as usize;
        (0..n)
            .map(|i| {
                (amp * (2.0 * std::f64::consts::PI * freq * i as f64 / rate as f64).sin()) as f32
            })
            .collect()
    }

    #[test]
    fn full_scale_sine_reads_minus_3() {
        // BS.1770: a 0 dBFS 997 Hz sine in one channel measures -3.01 LUFS.
        for rate in [16_000, 44_100, 48_000] {
            let mut m = LoudnessMeter::new(rate);
            m.push(&sine(rate, 997.0, 1.0, 5.0));
            let l = m.integrated().unwrap();
            assert!((l + 3.01).abs() < 0.15, "{rate}: {l}");
        }
    }

    #[test]
    fn level_tracks_amplitude_and_silence_is_gated() {
        let rate = 16_000;
        let mut m = LoudnessMeter::new(rate);
        m.push(&sine(rate, 997.0, 0.1, 10.0)); // -20 dBFS
        m.push(&vec![0.0; rate as usize * 30]); // long pause: gated out
        let l = m.integrated().unwrap();
        assert!((l + 23.01).abs() < 0.2, "{l}");
        assert!(LoudnessMeter::new(rate).integrated().is_none());
    }

    #[test]
    fn quiet_passages_below_the_relative_gate_dont_count() {
        let rate = 16_000;
        let mut m = LoudnessMeter::new(rate);
        m.push(&sine(rate, 997.0, 0.1, 10.0)); // -23 LUFS
        m.push(&sine(rate, 997.0, 0.001, 10.0)); // -63 LUFS, under -33
        let l = m.integrated().unwrap();
        assert!((l + 23.01).abs() < 0.3, "{l}");
    }
}
