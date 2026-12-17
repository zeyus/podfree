//! Golden tests against the Python reference. Regenerate the fixtures with
//! `melos run rust:golden` (`podfree-ml golden`) after changing the model code.

use std::path::{Path, PathBuf};
use std::sync::atomic::AtomicBool;

use podfree_core::analyzer::{self, Cancelled};
use podfree_core::audio;
use podfree_core::model::Model;
use podfree_core::postprocess::{self, PostConfig};
use serde::Deserialize;

fn fixture(name: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("tests/fixtures")
        .join(name)
}

fn model() -> Model {
    Model::from_dir(&fixture("model")).expect("load golden model")
}

fn read_wav(path: &Path) -> Vec<f32> {
    let mut r = hound::WavReader::open(path).unwrap();
    r.samples::<i16>()
        .map(|s| s.unwrap() as f32 / 32768.0)
        .collect()
}

fn decode_all(path: &Path) -> Vec<f32> {
    let mut pcm = Vec::new();
    audio::decode(
        path,
        &mut |b| {
            let _: () = pcm.extend_from_slice(b);
            Ok(())
        },
        &mut |_| Ok(()),
    )
    .unwrap();
    pcm
}

fn max_abs_diff(a: &[f32], b: &[f32]) -> f32 {
    assert_eq!(a.len(), b.len(), "length mismatch");
    a.iter()
        .zip(b)
        .map(|(x, y)| (x - y).abs())
        .fold(0.0, f32::max)
}

#[derive(Deserialize)]
struct PostFixture {
    step: f64,
    frame: f64,
    config: PostConfig,
    cases: Vec<PostCase>,
}

#[derive(Deserialize)]
struct PostCase {
    name: String,
    /// Overrides of the shared config for this case.
    config: Option<CaseConfig>,
    probs: Vec<Vec<f32>>,
    energy: Option<Vec<f32>>,
    expected: Vec<ExpectedSegment>,
    questions: Vec<ExpectedSegment>,
}

#[derive(Deserialize)]
struct CaseConfig {
    promo_weight: Option<f64>,
    hi: Option<f64>,
    lo: Option<f64>,
}

#[derive(Deserialize, Debug)]
struct ExpectedSegment {
    cls: usize,
    start: f64,
    end: f64,
    score: f64,
}

#[test]
fn postprocess_matches_python() {
    let f: PostFixture =
        serde_json::from_slice(&std::fs::read(fixture("postprocess.json")).unwrap()).unwrap();
    assert_eq!(
        f.config,
        PostConfig::default(),
        "Python and Rust defaults differ"
    );
    for case in &f.cases {
        let classes = case.probs[0].len();
        let flat: Vec<f32> = case.probs.iter().flatten().copied().collect();
        let mut cfg = f.config;
        if let Some(c) = &case.config {
            cfg.promo_weight = c.promo_weight.unwrap_or(cfg.promo_weight);
            cfg.hi = c.hi.unwrap_or(cfg.hi);
            cfg.lo = c.lo.unwrap_or(cfg.lo);
        }
        let got = postprocess::segments(
            &flat,
            classes,
            f.step,
            &cfg,
            case.energy.as_deref(),
            f.frame,
        );
        same(&case.name, &got, &case.expected);
        let asked = postprocess::questions(
            &flat,
            classes,
            f.step,
            &cfg,
            case.energy.as_deref(),
            f.frame,
            &got,
        );
        same(
            &format!("{} (questions)", case.name),
            &asked,
            &case.questions,
        );
    }
    // The cases must exercise every rule, including snapping and dropping.
    assert!(f.cases.iter().any(|c| c.expected.is_empty()));
    assert!(f.cases.iter().any(|c| !c.questions.is_empty()));
    assert!(
        f.cases
            .iter()
            .any(|c| c.energy.is_some() && !c.expected.is_empty())
    );
}

#[derive(Deserialize)]
struct ClipFixture {
    probs: Vec<Vec<f32>>,
    energy: Vec<f32>,
}

#[test]
fn streaming_model_matches_pytorch_single_pass() {
    let m = model();
    let pcm = read_wav(&fixture("clip.wav"));
    let reference: ClipFixture =
        serde_json::from_slice(&std::fs::read(fixture("clip.json")).unwrap()).unwrap();
    let a = analyzer::analyze_pcm(&m, &pcm).unwrap();

    assert_eq!(a.steps, reference.probs.len());
    // Several chunks, the last one short, so the streaming path is really exercised.
    assert!(a.steps > 2 * m.meta.chunk_steps && !a.steps.is_multiple_of(m.meta.chunk_steps));
    let want: Vec<f32> = reference.probs.iter().flatten().copied().collect();
    let dp = max_abs_diff(&a.probs, &want);
    assert!(dp < 1e-4, "max |dp| = {dp}");
    let de = max_abs_diff(&a.energy, &reference.energy);
    assert!(de < 1e-3, "max energy diff = {de}");
}

#[test]
fn windowed_student_streaming_matches_pytorch_single_pass() {
    let m = Model::from_dir(&fixture("model_student")).expect("load student model");
    assert!(m.meta.window_steps > 1 && m.meta.lookahead_steps == 1);
    let pcm = read_wav(&fixture("clip.wav"));
    let reference: ClipFixture =
        serde_json::from_slice(&std::fs::read(fixture("clip_student.json")).unwrap()).unwrap();
    let a = analyzer::analyze_pcm(&m, &pcm).unwrap();

    assert_eq!(a.steps, reference.probs.len());
    // Several chunks, the last one shorter than a window, so padding is exercised.
    assert!(!a.steps.is_multiple_of(m.meta.window_steps));
    assert!(a.steps > 2 * m.meta.chunk_steps);
    let want: Vec<f32> = reference.probs.iter().flatten().copied().collect();
    let dp = max_abs_diff(&a.probs, &want);
    assert!(dp < 1e-4, "max |dp| = {dp}");
    let de = max_abs_diff(&a.energy, &reference.energy);
    assert!(de < 1e-3, "max energy diff = {de}");
}

#[test]
fn file_analysis_equals_in_memory_analysis() {
    let m = model();
    let path = fixture("clip.wav");
    let pcm = read_wav(&path);
    assert_eq!(decode_all(&path), pcm, "WAV decode must be exact");

    let mut fractions = Vec::new();
    let a = analyzer::analyze_file(
        &m,
        &path,
        &mut |f| fractions.push(f),
        &AtomicBool::new(false),
    )
    .unwrap();
    let b = analyzer::analyze_pcm(&m, &pcm).unwrap();
    assert_eq!(a.probs, b.probs);
    assert!((a.duration_s - pcm.len() as f64 / 16000.0).abs() < 1e-9);
    assert!(
        fractions.windows(2).all(|w| w[0] <= w[1]),
        "progress must not go backwards"
    );
    assert_eq!(fractions.last(), Some(&1.0));
}

#[test]
fn cancelled_analysis_stops_with_cancelled() {
    let err = analyzer::analyze_file(
        &model(),
        &fixture("clip.wav"),
        &mut |_| {},
        &AtomicBool::new(true),
    )
    .unwrap_err();
    assert!(err.downcast_ref::<Cancelled>().is_some(), "{err}");
}

#[derive(Deserialize)]
struct ToneFixture {
    seconds: f64,
    rms_10ms: Vec<f32>,
    /// ffmpeg's decode of `tone.opus` (lossy at a different level than the MP3).
    opus_rms_10ms: Vec<f32>,
}

fn rms_envelope(pcm: &[f32], win: usize) -> Vec<f32> {
    pcm.chunks_exact(win)
        .map(|c| (c.iter().map(|x| x * x).sum::<f32>() / c.len() as f32).sqrt())
        .collect()
}

/// 44.1 kHz stereo MP3/AAC (and 48 kHz Opus) decode like ffmpeg's `-ac 1 -ar 16000`: same length,
/// same level (the model was trained on ffmpeg's downmix) and same timing within
/// 30 ms. (symphonia leaves AAC's 1024-sample priming in MP4 untrimmed: ~23 ms.)
#[test]
fn podcast_encodings_decode_like_ffmpeg() {
    let reference: ToneFixture =
        serde_json::from_slice(&std::fs::read(fixture("tone.json")).unwrap()).unwrap();
    for name in ["tone_44k.mp3", "tone_44k.m4a", "tone.opus"] {
        let want = if name.ends_with(".opus") {
            &reference.opus_rms_10ms
        } else {
            &reference.rms_10ms
        };
        let pcm = decode_all(&fixture(name));
        let secs = pcm.len() as f64 / 16000.0;
        assert!((secs - reference.seconds).abs() < 0.06, "{name}: {secs} s");
        let got = rms_envelope(&pcm, 160);
        // Best alignment of the envelopes within +-50 ms.
        let err = |lag: i64| -> f32 {
            let pairs = (10..want.len() - 10).map(|i| (got[(i as i64 + lag) as usize], want[i]));
            pairs.map(|(g, w)| (g - w).abs()).sum::<f32>() / want.len() as f32
        };
        let lag = (-5..=5).min_by(|&a, &b| err(a).total_cmp(&err(b))).unwrap();
        assert!(lag.abs() <= 3, "{name}: offset {} ms", lag * 10);
        let ratios: Vec<f32> = (10..want.len() - 10)
            .filter(|&i| want[i] > 0.01)
            .map(|i| got[(i as i64 + lag) as usize] / want[i])
            .collect();
        let mean = ratios.iter().sum::<f32>() / ratios.len() as f32;
        assert!(
            (mean - 1.0).abs() < 0.03,
            "{name}: level ratio {mean} vs ffmpeg"
        );
    }
}

/// Podcast MP3s often open with an ID3 tag holding megabytes of cover art; the
/// audio after it must still be found (symphonia's default probe gives up after
/// scanning 1 MB).
#[test]
fn mp3_after_a_large_id3_tag_decodes() {
    let audio = std::fs::read(fixture("tone_44k.mp3")).unwrap();
    let syncsafe = |n: usize| {
        [
            (n >> 21) as u8 & 0x7f,
            (n >> 14) as u8 & 0x7f,
            (n >> 7) as u8 & 0x7f,
            n as u8 & 0x7f,
        ]
    };
    // An ID3v2.4 tag with a 3 MB APIC (cover art) frame.
    let mut body = b"\0image/jpeg\0\x03\0\xff\xd8\xff\xe0".to_vec();
    body.extend((0..3_000_000u32).map(|i| (i.wrapping_mul(2_654_435_761) >> 24) as u8));
    let mut frame = b"APIC".to_vec();
    frame.extend(syncsafe(body.len()));
    frame.extend([0, 0]);
    frame.extend(body);
    let mut file = b"ID3\x04\0\0".to_vec();
    file.extend(syncsafe(frame.len()));
    file.extend(frame);
    file.extend(&audio);

    let dir = std::env::temp_dir().join("podfree_core_test");
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join("big_art.mp3");
    std::fs::write(&path, file).unwrap();
    let plain = decode_all(&fixture("tone_44k.mp3"));
    let tagged = decode_all(&path);
    assert_eq!(tagged.len(), plain.len());
    assert!(max_abs_diff(&tagged, &plain) < 1e-6);
}

#[test]
fn unsupported_input_is_an_error_not_a_panic() {
    let dir = std::env::temp_dir().join("podfree_core_test");
    std::fs::create_dir_all(&dir).unwrap();
    let junk = dir.join("junk.mp3");
    std::fs::write(&junk, b"this is not audio at all").unwrap();
    assert!(audio::decode(&junk, &mut |_| Ok(()), &mut |_| Ok(())).is_err());
    assert!(audio::decode(&dir.join("missing.mp3"), &mut |_| Ok(()), &mut |_| Ok(())).is_err());
}

fn same(name: &str, got: &[postprocess::Segment], expected: &[ExpectedSegment]) {
    assert_eq!(got.len(), expected.len(), "{name}: {got:?} vs {expected:?}");
    for (g, e) in got.iter().zip(expected) {
        assert_eq!(g.cls, e.cls, "{name}");
        assert!(
            (g.start - e.start).abs() < 1e-9,
            "{name}: start {} vs {}",
            g.start,
            e.start
        );
        assert!(
            (g.end - e.end).abs() < 1e-9,
            "{name}: end {} vs {}",
            g.end,
            e.end
        );
        assert!(
            (g.score - e.score).abs() < 1e-5,
            "{name}: score {} vs {}",
            g.score,
            e.score
        );
    }
}
