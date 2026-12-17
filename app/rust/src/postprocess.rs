//! Per-step class probabilities -> skip segments.
//!
//! A line-for-line port of `ml/podfree_ml/postprocess.py`; `tests/golden.rs` checks
//! that both give the same segments. Comparisons happen in `f32` and rounding is
//! ties-to-even, matching numpy and Python's `round`.

use serde::Deserialize;

#[derive(Debug, Clone, Copy, Deserialize, PartialEq)]
pub struct PostConfig {
    /// A segment starts where P(ad) > hi ...
    pub hi: f64,
    /// ... and extends while P(ad) > lo (hysteresis).
    pub lo: f64,
    /// Seconds; join segments separated by less than this.
    pub merge_gap: f64,
    /// Seconds; drop shorter segments.
    pub min_len: f64,
    /// Seconds; move boundaries to the quietest frame within +-snap.
    pub snap: f64,
    /// Share of P(self-promo) (class 2) that counts towards P(skip): 1 skips
    /// self-promo like an ad, 0 never. Models exported before this field existed
    /// were tuned on `1 - P(content)`, so a missing field means 1.
    #[serde(default = "legacy_promo_weight")]
    pub promo_weight: f64,
    /// "Maybe an ad": stretches that would start above this (but never pass `hi`)
    /// are offered to the listener as questions, not skipped. 0 (or >= `hi`):
    /// none; models exported before this field existed ask nothing.
    #[serde(default)]
    pub ask_hi: f64,
}

fn legacy_promo_weight() -> f64 {
    1.0
}

impl Default for PostConfig {
    fn default() -> Self {
        Self {
            hi: 0.7,
            lo: 0.4,
            merge_gap: 3.0,
            min_len: 8.0,
            snap: 2.0,
            promo_weight: 0.5,
            ask_hi: 0.7,
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Segment {
    /// Class index (1.. ; 0 is content).
    pub cls: usize,
    pub start: f64,
    pub end: f64,
    /// Mean P(ad) over the segment.
    pub score: f64,
}

/// `probs`: row-major `(n, classes)` softmax output, class 0 = content, 1 = sponsor,
/// 2 = self-promo. P(skip) = 1 - P(content) - (1 - `promo_weight`) * P(self-promo).
/// `energy`: optional per-frame log energy (`frame` seconds per value) for snapping
/// boundaries into pauses.
pub fn segments(
    probs: &[f32],
    classes: usize,
    step: f64,
    cfg: &PostConfig,
    energy: Option<&[f32]>,
    frame: f64,
) -> Vec<Segment> {
    assert!(classes >= 2 && probs.len().is_multiple_of(classes));
    let n = probs.len() / classes;
    let mut p_ad: Vec<f32> = (0..n).map(|i| 1.0f32 - probs[i * classes]).collect();
    if classes > 2 && cfg.promo_weight != 1.0 {
        let w = (1.0 - cfg.promo_weight) as f32;
        for (i, p) in p_ad.iter_mut().enumerate() {
            *p -= w * probs[i * classes + 2];
        }
    }
    let (lo, hi) = (cfg.lo as f32, cfg.hi as f32);

    // Hysteresis: runs above `lo` that contain at least one step above `hi`.
    let mut runs = Vec::new();
    let mut i = 0;
    while i < n {
        if p_ad[i] > lo {
            let a = i;
            while i < n && p_ad[i] > lo {
                i += 1;
            }
            if p_ad[a..i].iter().any(|&p| p > hi) {
                runs.push((a, i));
            }
        } else {
            i += 1;
        }
    }

    // Merge close runs.
    let gap = (cfg.merge_gap / step).round_ties_even() as usize;
    let mut merged: Vec<(usize, usize)> = Vec::new();
    for (a, b) in runs {
        match merged.last_mut() {
            Some(last) if a - last.1 < gap => last.1 = b,
            _ => merged.push((a, b)),
        }
    }

    let mut out = Vec::new();
    for (a, b) in merged {
        if (b - a) as f64 * step < cfg.min_len {
            continue;
        }
        // The ad class with the highest mean probability over the segment.
        let mut cls = 1;
        let mut best = f64::NEG_INFINITY;
        for k in 1..classes {
            let mean = (a..b).map(|i| probs[i * classes + k] as f64).sum::<f64>() / (b - a) as f64;
            if mean > best {
                best = mean;
                cls = k;
            }
        }
        let (mut start, mut end) = (a as f64 * step, b as f64 * step);
        if let Some(e) = energy
            && cfg.snap > 0.0
        {
            start = snap(start, e, frame, cfg.snap);
            end = snap(end, e, frame, cfg.snap);
        }
        let score = p_ad[a..b].iter().map(|&p| p as f64).sum::<f64>() / (b - a) as f64;
        out.push(Segment {
            cls,
            start,
            end,
            score,
        });
    }
    out
}

/// The "maybe an ad" stretches: [`segments`] at start threshold `cfg.ask_hi`
/// (`lo` capped at `ask_hi - 0.1`) that overlap none of `skips` (the skip segments).
pub fn questions(
    probs: &[f32],
    classes: usize,
    step: f64,
    cfg: &PostConfig,
    energy: Option<&[f32]>,
    frame: f64,
    skips: &[Segment],
) -> Vec<Segment> {
    if !(cfg.ask_hi > 0.0 && cfg.ask_hi < cfg.hi) {
        return vec![];
    }
    let ask = PostConfig {
        hi: cfg.ask_hi,
        lo: cfg.lo.min(cfg.ask_hi - 0.1),
        ..*cfg
    };
    segments(probs, classes, step, &ask, energy, frame)
        .into_iter()
        .filter(|q| !skips.iter().any(|s| q.start < s.end && s.start < q.end))
        .collect()
}

fn snap(t: f64, energy: &[f32], frame: f64, radius: f64) -> f64 {
    let c = (t / frame).round_ties_even() as i64;
    let r = (radius / frame).round_ties_even() as i64;
    let lo = (c - r).max(0);
    let hi = (c + r + 1).min(energy.len() as i64);
    if hi <= lo {
        return t;
    }
    let win = &energy[lo as usize..hi as usize];
    let min = win.iter().copied().fold(f32::INFINITY, f32::min);
    // Prefer the quietest frame; among near-ties (0.5 nats), the one closest to t.
    let limit = min + 0.5f32;
    let mut best: Option<i64> = None;
    for (j, &e) in win.iter().enumerate() {
        if e <= limit {
            let idx = lo + j as i64;
            if best.is_none_or(|b| (idx - c).abs() < (b - c).abs()) {
                best = Some(idx);
            }
        }
    }
    best.map_or(t, |b| b as f64 * frame)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn probs(p_ad: &[f32]) -> Vec<f32> {
        p_ad.iter().flat_map(|&p| [1.0 - p, p, 0.0]).collect()
    }

    #[test]
    fn hysteresis_and_min_len() {
        let mut p = vec![0.1f32; 100];
        p[20..50].fill(0.8); // 15 s: kept
        p[60..70].fill(0.8); // 5 s: too short
        p[80..95].fill(0.5); // never above hi
        let s = segments(&probs(&p), 3, 0.5, &PostConfig::default(), None, 0.02);
        assert_eq!(s.len(), 1);
        assert_eq!((s[0].start, s[0].end, s[0].cls), (10.0, 25.0, 1));
    }

    #[test]
    fn snap_prefers_quiet_then_close() {
        let mut e = vec![5.0f32; 1000];
        e[480] = 0.0; // quietest, 20 frames from t = 10.0 s (frame 500)
        e[510] = 0.8; // not within 0.5 of the minimum: ignored
        assert_eq!(snap(10.0, &e, 0.02, 2.0), 480.0 * 0.02);
        e[510] = 0.2; // near-tie and closer: preferred
        assert_eq!(snap(10.0, &e, 0.02, 2.0), 510.0 * 0.02);
        assert_eq!(snap(10.0, &[], 0.02, 2.0), 10.0);
    }
}
