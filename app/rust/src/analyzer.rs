//! Whole-episode analysis: decode -> streaming encoder -> sequence model -> segments.

use std::io::{Read, Seek};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};

use anyhow::{Result, bail};

use crate::audio;
use crate::loudness::LoudnessMeter;
use crate::model::Model;
use crate::postprocess::{self, Segment};

#[derive(Debug)]
pub struct Analysis {
    /// Row-major `(steps, classes)` probabilities.
    pub probs: Vec<f32>,
    /// Log energy per frame.
    pub energy: Vec<f32>,
    pub steps: usize,
    pub duration_s: f64,
    pub segments: Vec<Segment>,
    /// "Maybe an ad" stretches to ask the listener about (not skipped).
    pub questions: Vec<Segment>,
    /// Integrated loudness of the decoded audio, LUFS (files only).
    pub loudness_lufs: Option<f64>,
}

/// Returned (inside `anyhow::Error`) when an analysis is cancelled.
#[derive(Debug)]
pub struct Cancelled;

impl std::fmt::Display for Cancelled {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("analysis cancelled")
    }
}

impl std::error::Error for Cancelled {}

/// Runs the encoder over a stream of audio in chunks, keeping memory bounded.
///
/// Streaming contract (mirrors `export.run_streaming` in Python): chunks of
/// `chunk_steps` whole steps with `context_steps` of extra audio on each side; only
/// the chunk's own steps are kept. A chunk is encoded as soon as its right
/// context has arrived, and audio before the next chunk's left context is dropped.
/// Windowed encoders (`window_steps` > 1) take no context: the last chunk is
/// zero-padded to a whole window, and every chunk is followed by `lookahead_steps`
/// of the audio after it (zeros after the end or after padding).
pub struct StreamingEncoder<'m> {
    model: &'m Model,
    /// Samples from `buf_step` (a step index) onwards.
    buf: Vec<f32>,
    buf_step: usize,
    /// First step not yet encoded.
    next: usize,
    emb: Vec<f32>,
    energy: Vec<f32>,
}

impl<'m> StreamingEncoder<'m> {
    pub fn new(model: &'m Model) -> Self {
        Self {
            model,
            buf: Vec::new(),
            buf_step: 0,
            next: 0,
            emb: Vec::new(),
            energy: Vec::new(),
        }
    }

    fn steps_available(&self) -> usize {
        self.buf_step + self.buf.len() / self.model.meta.samples_per_step
    }

    pub fn push(&mut self, pcm: &[f32]) -> Result<()> {
        self.buf.extend_from_slice(pcm);
        let m = &self.model.meta;
        while self.steps_available()
            >= self.next + m.chunk_steps + m.context_steps + m.lookahead_steps
        {
            self.encode_chunk(
                self.next,
                self.next + m.chunk_steps,
                self.next + m.chunk_steps + m.context_steps,
            )?;
        }
        Ok(())
    }

    /// Encodes the rest (the last partial step is zero-padded) and returns
    /// `(emb, energy, steps)`.
    pub fn finish(mut self) -> Result<(Vec<f32>, Vec<f32>, usize)> {
        let sps = self.model.meta.samples_per_step;
        let rem = self.buf.len() % sps;
        if rem != 0 {
            self.buf.resize(self.buf.len() + sps - rem, 0.0);
        }
        let n = self.steps_available();
        let (chunk, ctx) = (self.model.meta.chunk_steps, self.model.meta.context_steps);
        while self.next < n {
            let b = (self.next + chunk).min(n);
            self.encode_chunk(self.next, b, (b + ctx).min(n))?;
        }
        Ok((self.emb, self.energy, n))
    }

    /// Encodes steps `[a, b)` using audio `[max(0, a - ctx), hi)`, zero-padded to
    /// whole windows, plus the lookahead.
    fn encode_chunk(&mut self, a: usize, b: usize, hi: usize) -> Result<()> {
        let m = &self.model.meta;
        let sps = m.samples_per_step;
        let lo = a.saturating_sub(m.context_steps);
        let pad = (m.window_steps - (hi - lo) % m.window_steps) % m.window_steps;
        let pcm = &self.buf[(lo - self.buf_step) * sps..(hi - self.buf_step) * sps];
        let (emb, energy) = if pad == 0 && m.lookahead_steps == 0 {
            self.model.encode(pcm)?
        } else {
            let mut x = Vec::with_capacity(pcm.len() + (pad + m.lookahead_steps) * sps);
            x.extend_from_slice(pcm);
            if pad == 0 {
                // the audio after the chunk, as far as it exists
                let end = ((hi + m.lookahead_steps - self.buf_step) * sps).min(self.buf.len());
                x.extend_from_slice(&self.buf[(hi - self.buf_step) * sps..end]);
            }
            x.resize(pcm.len() + (pad + m.lookahead_steps) * sps, 0.0);
            self.model.encode(&x)?
        };
        let keep = a - lo;
        self.emb
            .extend_from_slice(&emb[keep * m.emb_dim..(keep + b - a) * m.emb_dim]);
        let fps = m.frames_per_step;
        self.energy
            .extend_from_slice(&energy[keep * fps..(keep + b - a) * fps]);
        self.next = b;
        // Drop audio no later chunk needs.
        let keep_from = b.saturating_sub(m.context_steps).max(self.buf_step);
        self.buf.drain(..(keep_from - self.buf_step) * sps);
        self.buf_step = keep_from;
        Ok(())
    }
}

/// Probabilities and segments from the encoder output of a whole episode.
pub fn finish(model: &Model, emb: &[f32], energy: Vec<f32>, steps: usize) -> Result<Analysis> {
    let m = &model.meta;
    if steps == 0 {
        return Ok(Analysis {
            probs: vec![],
            energy,
            steps,
            duration_s: 0.0,
            segments: vec![],
            questions: vec![],
            loudness_lufs: None,
        });
    }
    let probs = model.sequence(emb)?;
    let segments = postprocess::segments(
        &probs,
        model.n_classes(),
        m.step_seconds,
        &m.postprocess,
        Some(&energy),
        m.frame_seconds,
    );
    let questions = postprocess::questions(
        &probs,
        model.n_classes(),
        m.step_seconds,
        &m.postprocess,
        Some(&energy),
        m.frame_seconds,
        &segments,
    );
    Ok(Analysis {
        probs,
        energy,
        steps,
        duration_s: steps as f64 * m.step_seconds,
        segments,
        questions,
        loudness_lufs: None,
    })
}

/// Analyses 16 kHz mono PCM already in memory.
pub fn analyze_pcm(model: &Model, pcm: &[f32]) -> Result<Analysis> {
    let mut enc = StreamingEncoder::new(model);
    // Feed in uneven blocks, as a decoder would.
    for block in pcm.chunks(4321) {
        enc.push(block)?;
    }
    let (emb, energy, steps) = enc.finish()?;
    finish(model, &emb, energy, steps)
}

/// Analyses an audio file. `progress` receives fractions in `[0, 1]`; set `cancel`
/// to stop early with [`Cancelled`].
pub fn analyze_file(
    model: &Model,
    path: &Path,
    progress: &mut dyn FnMut(f64),
    cancel: &AtomicBool,
) -> Result<Analysis> {
    let (file, len, ext) = audio::open(path)?;
    analyze_source(model, file, len, ext, progress, cancel)
}

/// [`analyze_file`] for any source of `len` bytes; `ext` hints at the format.
pub fn analyze_source<R: Read + Seek + Send + Sync + 'static>(
    model: &Model,
    source: R,
    len: u64,
    ext: Option<&str>,
    progress: &mut dyn FnMut(f64),
    cancel: &AtomicBool,
) -> Result<Analysis> {
    // Decoding and encoding take nearly all the time; the sequence pass is quick.
    const DECODE_SHARE: f64 = 0.95;
    let check = |cancel: &AtomicBool| -> Result<()> {
        if cancel.load(Ordering::Relaxed) {
            Err(Cancelled.into())
        } else {
            Ok(())
        }
    };
    let mut enc = StreamingEncoder::new(model);
    let mut meter = LoudnessMeter::new(audio::SAMPLE_RATE);
    let mut sink = |pcm: &[f32]| {
        meter.push(pcm);
        enc.push(pcm)
    };
    let samples = audio::decode_from(source, len, ext, &mut sink, &mut |f| {
        check(cancel)?;
        progress(f * DECODE_SHARE);
        Ok(())
    })?;
    if samples == 0 {
        bail!("no audio in the file");
    }
    check(cancel)?;
    let (emb, energy, steps) = enc.finish()?;
    let mut analysis = finish(model, &emb, energy, steps)?;
    analysis.duration_s = samples as f64 / audio::SAMPLE_RATE as f64;
    analysis.loudness_lufs = meter.integrated();
    progress(1.0);
    Ok(analysis)
}
