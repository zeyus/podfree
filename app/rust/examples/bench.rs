//! Times a full analysis and reports peak memory:
//! `cargo run --release --example bench -- MODEL_DIR AUDIO [THREADS]`.
//! On Android, build for the device and run it via `adb shell` (see README).

use std::path::Path;
use std::sync::atomic::AtomicBool;
use std::time::Instant;

use podfree_core::{analyzer, audio, model::Model};

fn peak_rss_mb() -> Option<f64> {
    let status = std::fs::read_to_string("/proc/self/status").ok()?;
    let line = status.lines().find(|l| l.starts_with("VmHWM:"))?;
    let kb: f64 = line.split_whitespace().nth(1)?.parse().ok()?;
    Some(kb / 1024.0)
}

fn main() -> anyhow::Result<()> {
    let args: Vec<String> = std::env::args().collect();
    anyhow::ensure!(args.len() >= 3, "usage: bench MODEL_DIR AUDIO");
    let (dir, path) = (Path::new(&args[1]), Path::new(&args[2]));

    let t = Instant::now();
    let model = Model::from_dir(dir)?;
    println!("load model      {:>8.2} s", t.elapsed().as_secs_f64());

    let t = Instant::now();
    let samples = audio::decode(path, &mut |_| Ok(()), &mut |_| Ok(()))?;
    let decode = t.elapsed().as_secs_f64();
    let secs = samples as f64 / audio::SAMPLE_RATE as f64;
    println!(
        "decode only     {decode:>8.2} s  ({:.0}x real time, audio {:.1} min)",
        secs / decode,
        secs / 60.0
    );

    let t = Instant::now();
    let a = analyzer::analyze_file(&model, path, &mut |_| {}, &AtomicBool::new(false))?;
    let total = t.elapsed().as_secs_f64();
    println!(
        "full analysis   {total:>8.2} s  ({:.0}x real time)",
        secs / total
    );
    println!("segments        {}", a.segments.len());
    for s in &a.segments {
        println!(
            "  {:>7.1}-{:>7.1} s  {}  p={:.2}",
            s.start, s.end, model.meta.classes[s.cls], s.score
        );
    }
    if let Some(mb) = peak_rss_mb() {
        println!("peak memory     {mb:>8.1} MiB");
    }
    Ok(())
}
