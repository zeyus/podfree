//! The two exported ONNX graphs plus their metadata (`model.json`), run with tract.

use std::path::Path;
use std::sync::Arc;

use anyhow::{Context, Result, ensure};
use serde::Deserialize;
use tract_onnx::prelude::*;

use crate::postprocess::PostConfig;

/// `model.json`, written by `podfree-ml export`.
#[derive(Debug, Clone, Deserialize)]
pub struct ModelMeta {
    pub format: u32,
    pub classes: Vec<String>,
    pub sample_rate: u32,
    pub step_seconds: f64,
    pub samples_per_step: usize,
    pub frames_per_step: usize,
    pub frame_seconds: f64,
    pub emb_dim: usize,
    pub context_steps: usize,
    pub chunk_steps: usize,
    /// Windowed encoders (the distilled student, which attends within fixed 30 s
    /// windows): chunks start at multiples of this and the last one is zero-padded to
    /// a whole window. 1 = any whole number of steps.
    #[serde(default = "one")]
    pub window_steps: usize,
    /// Steps of audio after a chunk that the encoder reads for its last log-mel
    /// frames and then drops (zeros after the end or after padding).
    #[serde(default)]
    pub lookahead_steps: usize,
    pub postprocess: PostConfig,
}

fn one() -> usize {
    1
}

type Plan = Arc<TypedRunnableModel>;

pub struct Model {
    pub meta: ModelMeta,
    encoder: Plan,
    sequence: Plan,
}

impl std::fmt::Debug for Model {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Model")
            .field("meta", &self.meta)
            .finish_non_exhaustive()
    }
}

/// Loads a graph whose input has one variable-length axis (`[1, len, ...rest]`).
/// With `unit` = `(n, extra)` the length is `K * n + extra` for a symbol `K`, which
/// lets tract split a windowed encoder's input into whole windows.
fn load(bytes: &[u8], rest: &[usize], unit: Option<(usize, usize)>) -> Result<Plan> {
    let model = tract_onnx::onnx().model_for_read(&mut std::io::Cursor::new(bytes))?;
    // Without this tract guesses the sign of slice bounds in a way that overflows
    // on 32-bit targets (wasm32, armv7), and the model fails to load.
    if unit.is_some() {
        model.symbols.add_assertion("K>=1")?;
    }
    let len: TDim = match unit {
        Some((n, extra)) => TDim::from(model.sym("K")) * n as i64 + extra as i64,
        None => model.sym("L").into(),
    };
    let mut shape: TVec<TDim> = tvec![1.into(), len];
    shape.extend(rest.iter().map(|&d| d.into()));
    let plan = model
        .with_input_fact(0, InferenceFact::dt_shape(f32::datum_type(), shape))?
        .into_optimized()?
        .into_runnable()?;
    Ok(plan)
}

impl Model {
    pub fn from_bytes(encoder: &[u8], sequence: &[u8], meta_json: &str) -> Result<Self> {
        let meta: ModelMeta = serde_json::from_str(meta_json).context("model.json")?;
        ensure!(meta.format == 1, "unsupported model format {}", meta.format);
        ensure!(
            meta.sample_rate == crate::audio::SAMPLE_RATE,
            "model expects {} Hz",
            meta.sample_rate
        );
        ensure!(
            meta.samples_per_step
                == meta.frames_per_step
                    * (meta.frame_seconds * meta.sample_rate as f64).round() as usize,
            "inconsistent step/frame sizes"
        );
        ensure!(
            meta.window_steps >= 1 && meta.chunk_steps.is_multiple_of(meta.window_steps),
            "chunk_steps must be whole windows"
        );
        ensure!(
            meta.window_steps == 1 || meta.context_steps == 0,
            "windowed encoders take no context"
        );
        // windowed encoders get whole windows plus the lookahead (see StreamingEncoder)
        let unit = (meta.window_steps > 1).then(|| {
            (
                meta.window_steps * meta.samples_per_step,
                meta.lookahead_steps * meta.samples_per_step,
            )
        });
        Ok(Self {
            encoder: load(encoder, &[], unit).context("encoder.onnx")?,
            sequence: load(sequence, &[meta.emb_dim], None).context("sequence.onnx")?,
            meta,
        })
    }

    pub fn from_dir(dir: &Path) -> Result<Self> {
        let read =
            |name: &str| std::fs::read(dir.join(name)).with_context(|| format!("reading {name}"));
        let meta = String::from_utf8(read("model.json")?)?;
        Self::from_bytes(&read("encoder.onnx")?, &read("sequence.onnx")?, &meta)
    }

    pub fn n_classes(&self) -> usize {
        self.meta.classes.len()
    }

    /// `pcm`: whole steps of 16 kHz mono audio, the last `lookahead_steps` of them
    /// lookahead only. Returns `(emb [steps * emb_dim], energy [steps *
    /// frames_per_step])` for the other `steps`.
    pub fn encode(&self, pcm: &[f32]) -> Result<(Vec<f32>, Vec<f32>)> {
        let m = &self.meta;
        ensure!(
            pcm.len().is_multiple_of(m.samples_per_step)
                && pcm.len() / m.samples_per_step > m.lookahead_steps,
            "pcm must be whole steps"
        );
        let steps = pcm.len() / m.samples_per_step - m.lookahead_steps;
        let input = Tensor::from_shape(&[1, pcm.len()], pcm)?;
        let out = self.encoder.run(tvec![input.into()])?;
        let emb = out[0].to_plain_array_view::<f32>()?;
        let energy = out[1].to_plain_array_view::<f32>()?;
        ensure!(
            emb.shape() == [1, steps, m.emb_dim],
            "encoder output {:?}",
            emb.shape()
        );
        ensure!(
            energy.shape() == [1, steps * m.frames_per_step],
            "energy output {:?}",
            energy.shape()
        );
        Ok((
            emb.iter().copied().collect(),
            energy.iter().copied().collect(),
        ))
    }

    /// `emb`: `[steps * emb_dim]` for a whole episode -> probabilities `[steps * classes]`.
    pub fn sequence(&self, emb: &[f32]) -> Result<Vec<f32>> {
        let d = self.meta.emb_dim;
        ensure!(
            emb.len().is_multiple_of(d) && !emb.is_empty(),
            "embedding length"
        );
        let steps = emb.len() / d;
        let input = Tensor::from_shape(&[1, steps, d], emb)?;
        let out = self.sequence.run(tvec![input.into()])?;
        let probs = out[0].to_plain_array_view::<f32>()?;
        ensure!(
            probs.shape() == [1, steps, self.n_classes()],
            "sequence output {:?}",
            probs.shape()
        );
        Ok(probs.iter().copied().collect())
    }
}
