//! The ad detector for browsers, run in a dedicated worker
//! (`app/web/detector/worker.js`).
//!
//! The Dart bridge needs shared memory on the web, and so cross-origin isolation,
//! which stops episodes from hosts that don't opt in from playing at all. This
//! interface needs neither: a few C functions, strings as pointer and length, and
//! the worker provides the functions in [`host`]. Analysis blocks the worker;
//! it's stopped by ending the worker.

use std::io::{self, Read, Seek, SeekFrom};
use std::sync::OnceLock;
use std::sync::atomic::AtomicBool;

use podfree_core::analyzer::{self, Analysis};
use podfree_core::model::Model;
use podfree_core::postprocess::Segment;
use serde_json::{Value, json};

/// What the worker provides. Lengths and positions are in bytes.
mod host {
    #[link(wasm_import_module = "host")]
    unsafe extern "C" {
        /// Reads the episode at `pos`; returns how many bytes, or -1 on failure.
        pub fn read(pos: f64, ptr: *mut u8, len: usize) -> i32;
        pub fn progress(fraction: f64);
        /// The analysis as JSON.
        pub fn result(ptr: *const u8, len: usize);
        pub fn error(ptr: *const u8, len: usize);
        pub fn random(ptr: *mut u8, len: usize);
    }
}

static MODEL: OnceLock<Model> = OnceLock::new();

/// The episode being analysed: a browser `Blob`, read piece by piece.
struct Blob {
    pos: u64,
    len: u64,
}

impl Read for Blob {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let want = (buf.len() as u64).min(self.len.saturating_sub(self.pos)) as usize;
        if want == 0 {
            return Ok(0);
        }
        // SAFETY: `want` is at most `buf.len()`, and the host writes no more than that.
        let n = unsafe { host::read(self.pos as f64, buf.as_mut_ptr(), want) };
        let n = usize::try_from(n).map_err(|_| io::Error::other("couldn't read the episode"))?;
        self.pos += n as u64;
        Ok(n)
    }
}

impl Seek for Blob {
    fn seek(&mut self, to: SeekFrom) -> io::Result<u64> {
        let to = match to {
            SeekFrom::Start(p) => Some(p),
            SeekFrom::End(d) => self.len.checked_add_signed(d),
            SeekFrom::Current(d) => self.pos.checked_add_signed(d),
        };
        self.pos = to.ok_or_else(|| io::Error::from(io::ErrorKind::InvalidInput))?;
        Ok(self.pos)
    }
}

fn report(e: &str) {
    // SAFETY: the host only reads the string, during the call.
    unsafe { host::error(e.as_ptr(), e.len()) }
}

/// # Safety
/// `ptr` must come from [`alloc`] with the same `len`, and not be used again.
unsafe fn take(ptr: *mut u8, len: usize) -> Vec<u8> {
    unsafe { Vec::from_raw_parts(ptr, len, len) }
}

/// Memory for an argument of [`load`] or [`analyze`], which take it over.
#[unsafe(no_mangle)]
pub extern "C" fn alloc(len: usize) -> *mut u8 {
    Box::into_raw(vec![0u8; len].into_boxed_slice()).cast()
}

/// Loads the model (`encoder.onnx`, `sequence.onnx`, `model.json`). Returns whether
/// it worked; if not, `host.error` has been told why.
///
/// # Safety
/// Each pointer must come from [`alloc`] with the length that follows it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn load(
    encoder: *mut u8,
    encoder_len: usize,
    sequence: *mut u8,
    sequence_len: usize,
    meta: *mut u8,
    meta_len: usize,
) -> bool {
    std::panic::set_hook(Box::new(|p| report(&p.to_string())));
    let (encoder, sequence, meta) = unsafe {
        (
            take(encoder, encoder_len),
            take(sequence, sequence_len),
            take(meta, meta_len),
        )
    };
    match Model::from_bytes(&encoder, &sequence, &String::from_utf8_lossy(&meta)) {
        Ok(m) => MODEL.set(m).is_ok(),
        Err(e) => {
            report(&format!("{e:#}"));
            false
        }
    }
}

/// Analyses the episode behind `host.read`, `size` bytes long, with the file
/// extension `ext` as a hint at its format. Reports to `host.progress`, then
/// `host.result` or `host.error`.
///
/// # Safety
/// `ext` must come from [`alloc`] with length `ext_len`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn analyze(size: f64, ext: *mut u8, ext_len: usize) {
    let ext = unsafe { take(ext, ext_len) };
    match run(size as u64, std::str::from_utf8(&ext).ok()) {
        // SAFETY: the host only reads the string, during the call.
        Ok(json) => unsafe { host::result(json.as_ptr(), json.len()) },
        Err(e) => report(&format!("{e:#}")),
    }
}

fn run(len: u64, ext: Option<&str>) -> anyhow::Result<String> {
    let model = MODEL
        .get()
        .ok_or_else(|| anyhow::anyhow!("the model isn't loaded"))?;
    let mut last = -1.0;
    let mut progress = |f: f64| {
        // As in the app's bridge: about 100 updates are plenty.
        if f - last >= 0.01 || f >= 1.0 {
            last = f;
            // SAFETY: takes a plain number.
            unsafe { host::progress(f) }
        }
    };
    let never = AtomicBool::new(false);
    let a = analyzer::analyze_source(model, Blob { pos: 0, len }, len, ext, &mut progress, &never)?;
    Ok(to_json(&a, &model.meta.classes).to_string())
}

fn to_json(a: &Analysis, classes: &[String]) -> Value {
    let segments = |segs: &[Segment]| -> Vec<Value> {
        segs.iter()
            .map(|s| json!({"category": classes[s.cls], "start": s.start, "end": s.end}))
            .collect()
    };
    json!({
        "segments": segments(&a.segments),
        "questions": segments(&a.questions),
        "loudness": a.loudness_lufs,
    })
}

/// Randomness for hash maps and the like, from the browser.
#[unsafe(no_mangle)]
unsafe extern "Rust" fn __getrandom_v03_custom(
    dest: *mut u8,
    len: usize,
) -> Result<(), getrandom::Error> {
    unsafe { host::random(dest, len) };
    Ok(())
}
