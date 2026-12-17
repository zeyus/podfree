//! podfree core: on-device podcast ad detection.
//!
//! [`audio`] decodes any common podcast format to 16 kHz mono, [`model`] runs the
//! exported ONNX graphs with tract, [`analyzer`] streams a whole episode through
//! them, and [`postprocess`] turns probabilities into skip segments. [`api`] is the
//! surface exposed to Dart through flutter_rust_bridge (the `bridge` feature, on by
//! default; the browser build in `web/` has its own surface instead).

pub mod analyzer;
#[cfg(feature = "bridge")]
pub mod api;
pub mod audio;
pub mod loudness;
pub mod model;
pub mod postprocess;

#[cfg(feature = "bridge")]
mod frb_generated;
