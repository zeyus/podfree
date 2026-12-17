//! Decode any common podcast format to 16 kHz mono, streaming.

use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, LazyLock};

use anyhow::{Context, Result, anyhow, bail};
use opus_pure::OpusDecoder;
use rubato::audioadapter_buffers::direct::InterleavedSlice;
use rubato::{Fft, FixedSync, Resampler};
use symphonia::core::codecs::audio::well_known::CODEC_ID_OPUS;
use symphonia::core::codecs::audio::{AudioCodecParameters, AudioDecoder, AudioDecoderOptions};
use symphonia::core::errors::Error as SymError;
use symphonia::core::formats::probe::{Hint, Probe, ProbeOptions};
use symphonia::core::formats::{FormatOptions, TrackType};
use symphonia::core::io::{MediaSource, MediaSourceStream};
use symphonia::core::meta::MetadataOptions;
use symphonia::core::packet::Packet;

pub const SAMPLE_RATE: u32 = 16_000;

/// Symphonia's default probe gives up after scanning 1 MB for the audio. Podcast
/// MP3s often start with an ID3 tag holding multi-megabyte cover art; when
/// Symphonia can't parse that tag it scans through it byte by byte and hits the
/// limit before the first audio frame ("no suitable format reader found").
static PROBE: LazyLock<Probe> = LazyLock::new(|| {
    let mut probe = Probe::new_with_options(&ProbeOptions {
        max_probe_depth: 64 * 1024 * 1024,
        ..Default::default()
    });
    symphonia::default::register_enabled_formats(&mut probe);
    probe
});

/// A source that counts how far it has been read, for progress reporting.
struct Counting<R> {
    inner: R,
    len: u64,
    pos: Arc<AtomicU64>,
}

impl<R: Read> Read for Counting<R> {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let n = self.inner.read(buf)?;
        self.pos.fetch_add(n as u64, Ordering::Relaxed);
        Ok(n)
    }
}

impl<R: Seek> Seek for Counting<R> {
    fn seek(&mut self, to: SeekFrom) -> std::io::Result<u64> {
        let p = self.inner.seek(to)?;
        self.pos.store(p, Ordering::Relaxed);
        Ok(p)
    }
}

impl<R: Read + Seek + Send + Sync> MediaSource for Counting<R> {
    fn is_seekable(&self) -> bool {
        true
    }
    fn byte_len(&self) -> Option<u64> {
        Some(self.len)
    }
}

/// Resampling to 16 kHz of a mono stream, with the resampler's delay removed, so
/// output sample `i` lines up with input time `i / 16000`.
enum To16k {
    Passthrough,
    Fft {
        r: Box<Fft<f32>>,
        rate: u32,
        buf: Vec<f32>,
        out: Vec<f32>,
        skip: usize,
        total_in: u64,
        total_out: u64,
    },
}

impl To16k {
    fn new(rate: u32) -> Result<Self> {
        if rate == SAMPLE_RATE {
            return Ok(Self::Passthrough);
        }
        let r = Fft::<f32>::new(
            rate as usize,
            SAMPLE_RATE as usize,
            1024,
            1,
            FixedSync::Input,
        )
        .map_err(|e| anyhow!("resampler: {e}"))?;
        let out = vec![0.0; r.output_frames_max()];
        let skip = r.output_delay();
        Ok(Self::Fft {
            r: Box::new(r),
            rate,
            buf: Vec::new(),
            out,
            skip,
            total_in: 0,
            total_out: 0,
        })
    }

    fn push(&mut self, mono: &[f32], sink: &mut dyn FnMut(&[f32]) -> Result<()>) -> Result<()> {
        let Self::Fft {
            r,
            buf,
            out,
            skip,
            total_in,
            total_out,
            ..
        } = self
        else {
            return sink(mono);
        };
        *total_in += mono.len() as u64;
        buf.extend_from_slice(mono);
        let mut used = 0;
        loop {
            let need = r.input_frames_next();
            if buf.len() - used < need {
                break;
            }
            let input = InterleavedSlice::new(&buf[used..used + need], 1, need)?;
            let cap = out.len();
            let mut output = InterleavedSlice::new_mut(&mut out[..], 1, cap)?;
            let (consumed, produced) = r.process_into_buffer(&input, &mut output, None)?;
            used += consumed;
            emit(&out[..produced], skip, total_out, None, sink)?;
        }
        buf.drain(..used);
        Ok(())
    }

    /// Flushes the tail: feeds silence until every input sample has come out.
    fn finish(&mut self, sink: &mut dyn FnMut(&[f32]) -> Result<()>) -> Result<()> {
        let Self::Fft {
            r,
            rate,
            buf,
            out,
            skip,
            total_in,
            total_out,
        } = self
        else {
            return Ok(());
        };
        let expected = (*total_in * SAMPLE_RATE as u64).div_ceil(*rate as u64);
        while *total_out < expected {
            let need = r.input_frames_next();
            buf.resize(need.max(buf.len()), 0.0);
            let input = InterleavedSlice::new(&buf[..need], 1, need)?;
            let cap = out.len();
            let mut output = InterleavedSlice::new_mut(&mut out[..], 1, cap)?;
            let (consumed, produced) = r.process_into_buffer(&input, &mut output, None)?;
            buf.drain(..consumed);
            buf.fill(0.0);
            emit(&out[..produced], skip, total_out, Some(expected), sink)?;
        }
        Ok(())
    }
}

fn emit(
    mut data: &[f32],
    skip: &mut usize,
    total_out: &mut u64,
    limit: Option<u64>,
    sink: &mut dyn FnMut(&[f32]) -> Result<()>,
) -> Result<()> {
    let s = (*skip).min(data.len());
    data = &data[s..];
    *skip -= s;
    if let Some(limit) = limit {
        data = &data[..data.len().min((limit - *total_out) as usize)];
    }
    *total_out += data.len() as u64;
    if data.is_empty() { Ok(()) } else { sink(data) }
}

/// Folds interleaved audio to mono the way ffmpeg's `-ac 1` does, because the
/// training features were made with ffmpeg: stereo is `(L + R) * sqrt(1/2)` (not the
/// average). Other layouts (rare in podcasts) are averaged.
fn downmix(interleaved: &[f32], channels: usize, mono: &mut Vec<f32>) {
    mono.clear();
    match channels {
        1 => mono.extend_from_slice(interleaved),
        2 => mono.extend(
            interleaved
                .chunks_exact(2)
                .map(|f| (f[0] + f[1]) * std::f32::consts::FRAC_1_SQRT_2),
        ),
        n => mono.extend(
            interleaved
                .chunks_exact(n)
                .map(|f| f.iter().sum::<f32>() / n as f32),
        ),
    }
}

/// The longest Opus packet: 120 ms at 48 kHz, per channel.
const OPUS_MAX_FRAME: usize = 5760;

/// One track's decoder, to interleaved f32.
enum TrackDecoder {
    Symphonia(Box<dyn AudioDecoder>),
    /// Symphonia demuxes Opus (Ogg, Matroska/WebM) but has no decoder for it.
    Opus {
        dec: Box<OpusDecoder>,
        channels: usize,
        pcm: Vec<f32>,
        /// Encoder pre-skip not yet dropped (Ogg signals it on the track, not the packets).
        skip: usize,
    },
}

impl TrackDecoder {
    fn new(params: &AudioCodecParameters, delay: Option<u32>) -> Result<Self> {
        if params.codec == CODEC_ID_OPUS {
            // Channel count from the track, else from the OpusHead (byte 9).
            let channels = params
                .channels
                .as_ref()
                .map(|c| c.count())
                .or_else(|| params.extra_data.as_ref()?.get(9).map(|&c| c as usize))
                .unwrap_or(2);
            if !(1..=2).contains(&channels) {
                bail!("unsupported audio codec: {channels}-channel Opus");
            }
            return Ok(Self::Opus {
                dec: OpusDecoder::new(48_000, channels)
                    .map(Box::new)
                    .map_err(|e| anyhow!("opus decoder: {e:?}"))?,
                channels,
                pcm: vec![0.0; OPUS_MAX_FRAME * channels],
                // From the track, else the OpusHead pre-skip (bytes 10..12, LE).
                skip: delay
                    .map(|d| d as usize)
                    .or_else(|| {
                        let h = params.extra_data.as_ref()?.get(10..12)?;
                        Some(u16::from_le_bytes([h[0], h[1]]) as usize)
                    })
                    .unwrap_or(0),
            });
        }
        let dec = symphonia::default::get_codecs()
            .make_audio_decoder(params, &AudioDecoderOptions::default())
            .context("unsupported audio codec")?;
        Ok(Self::Symphonia(dec))
    }

    /// Decodes `packet` into `out` (interleaved) and returns its sample rate and
    /// channel count, or `None` for a corrupt packet, which is skipped like players do.
    fn decode(&mut self, packet: &Packet, out: &mut Vec<f32>) -> Result<Option<(u32, usize)>> {
        match self {
            Self::Symphonia(dec) => {
                let buf = match dec.decode(packet) {
                    Ok(b) => b,
                    Err(SymError::DecodeError(_)) => return Ok(None),
                    Err(e) => return Err(e.into()),
                };
                let rate = buf.spec().rate();
                let channels = buf.spec().channels().count().max(1);
                out.resize(buf.samples_interleaved(), 0.0);
                buf.copy_to_slice_interleaved(out);
                Ok(Some((rate, channels)))
            }
            Self::Opus {
                dec,
                channels,
                pcm,
                skip,
            } => {
                let Ok(n) = dec.decode(&packet.data, OPUS_MAX_FRAME, pcm) else {
                    return Ok(None);
                };
                // Encoder pre-skip and end padding.
                let start = (packet.trim_start.get() as usize).max(*skip).min(n);
                *skip -= start.min(*skip);
                let end = n - (packet.trim_end.get() as usize).min(n - start);
                out.clear();
                out.extend_from_slice(&pcm[start * *channels..end * *channels]);
                Ok(Some((48_000, *channels)))
            }
        }
    }
}

/// Opens an audio file: the file, its length and its extension.
pub fn open(path: &Path) -> Result<(File, u64, Option<&str>)> {
    let file = File::open(path).with_context(|| format!("opening {}", path.display()))?;
    let len = file.metadata()?.len();
    Ok((file, len, path.extension().and_then(|e| e.to_str())))
}

/// Decodes `path` to 16 kHz mono, passing blocks to `sink` as they are ready.
/// `progress` gets the fraction of the file read so far. Returns the number of samples.
pub fn decode(
    path: &Path,
    sink: &mut dyn FnMut(&[f32]) -> Result<()>,
    progress: &mut dyn FnMut(f64) -> Result<()>,
) -> Result<u64> {
    let (file, len, ext) = open(path)?;
    decode_from(file, len, ext, sink, progress)
}

/// [`decode`] for any source of `len` bytes; `ext` (a file extension) hints at
/// the format. The web build reads browser files this way.
pub fn decode_from<R: Read + Seek + Send + Sync + 'static>(
    source: R,
    len: u64,
    ext: Option<&str>,
    sink: &mut dyn FnMut(&[f32]) -> Result<()>,
    progress: &mut dyn FnMut(f64) -> Result<()>,
) -> Result<u64> {
    let pos = Arc::new(AtomicU64::new(0));
    let source = Counting {
        inner: source,
        len,
        pos: pos.clone(),
    };
    let mss = MediaSourceStream::new(Box::new(source), Default::default());

    let mut hint = Hint::new();
    if let Some(ext) = ext {
        hint.with_extension(ext);
    }
    // Encoder delay/padding (gapless info) is signalled per packet and trimmed by the decoder.
    let fmt_opts = FormatOptions::default();
    let mut format = PROBE
        .probe(&hint, mss, fmt_opts, MetadataOptions::default())
        .context("unrecognised audio format")?;
    let track = format
        .default_track(TrackType::Audio)
        .context("no audio track")?;
    let track_id = track.id;
    let params = track
        .codec_params
        .as_ref()
        .and_then(|p| p.audio())
        .context("not an audio track")?
        .clone();
    let mut decoder = TrackDecoder::new(&params, track.delay)?;

    let mut resampler: Option<(u32, To16k)> = None;
    let mut interleaved: Vec<f32> = Vec::new();
    let mut mono: Vec<f32> = Vec::new();
    let mut total = 0u64;
    let mut counted = |data: &[f32]| -> Result<()> {
        total += data.len() as u64;
        sink(data)
    };
    let mut last_report = 0u64;
    loop {
        let packet = match format.next_packet() {
            Ok(Some(p)) => p,
            Ok(None) => break,
            Err(SymError::IoError(e)) if e.kind() == std::io::ErrorKind::UnexpectedEof => break,
            Err(e) => return Err(e.into()),
        };
        if packet.track_id != track_id {
            continue;
        }
        let Some((rate, channels)) = decoder.decode(&packet, &mut interleaved)? else {
            continue;
        };
        match &mut resampler {
            Some((r, _)) if *r == rate => {}
            // Inserted ads can be encoded at another rate than the show: finish
            // the old stretch and carry on at the new rate.
            Some((r, old)) => {
                old.finish(&mut counted)?;
                *r = rate;
                *old = To16k::new(rate)?;
            }
            None => resampler = Some((rate, To16k::new(rate)?)),
        }
        downmix(&interleaved, channels, &mut mono);
        resampler.as_mut().unwrap().1.push(&mono, &mut counted)?;

        let read = pos.load(Ordering::Relaxed);
        if read - last_report > len / 200 {
            last_report = read;
            progress(read as f64 / len.max(1) as f64)?;
        }
    }
    if let Some((_, r)) = resampler.as_mut() {
        r.finish(&mut counted)?;
    }
    progress(1.0)?;
    Ok(total)
}
