//! Decode an audio file to 16 kHz mono f32le on stdout (compare with
//! `ffmpeg -i FILE -ac 1 -ar 16000 -f f32le -`).

use std::io::Write;

fn main() -> anyhow::Result<()> {
    let path = std::env::args()
        .nth(1)
        .expect("usage: decode FILE > out.f32");
    let mut out = std::io::BufWriter::new(std::io::stdout().lock());
    podfree_core::audio::decode(
        std::path::Path::new(&path),
        &mut |pcm| {
            for s in pcm {
                out.write_all(&s.to_le_bytes())?;
            }
            Ok(())
        },
        &mut |_| Ok(()),
    )?;
    out.flush()?;
    Ok(())
}
