"""Golden fixtures that keep the Rust core in step with the Python reference.

Writes into ``app/rust/tests/fixtures``:

* ``model/``: a tiny seeded model (same architecture, small widths), exported
  exactly like a real one, so the fixtures stay small and reproducible. Its
  ``chunk_steps`` is shortened so a short clip still spans several chunks;
* ``clip.wav`` (16 kHz mono PCM16) + ``clip.json``: PyTorch probabilities and frame
  energy for it, computed in one full pass. The Rust streaming result must match;
* ``tone_44k.mp3`` / ``tone_44k.m4a`` / ``tone.opus`` + ``tone.json``: typical podcast
  encodings (44.1 kHz stereo; Opus is always 48 kHz) and the 10 ms RMS envelope of ffmpeg's 16 kHz mono decode, to
  check the level (downmix) and timing of decoding and resampling;
* ``postprocess.json``: synthetic probability/energy cases and the segments
  ``postprocess.segments`` returns for them.
"""

from __future__ import annotations

import json
import subprocess
import wave
from pathlib import Path

import numpy as np
import torch

from . import postprocess as pp
from .audio import SAMPLE_RATE, load
from .export import export, reference
from .model import AdDetector, ModelConfig

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT.parent / "app" / "rust" / "tests" / "fixtures"

TINY = ModelConfig(
    widths=(8, 8, 12, 12, 16), emb_dim=16, seq_dim=16, tcn_dilations=(1, 2, 4, 8), dropout=0.0
)
# Windowed (distilled-student) encoder; 8-step (4 s) windows so the clip spans several.
TINY_STUDENT = ModelConfig(
    encoder="student",
    student_dim=16,
    student_layers=1,
    student_heads=2,
    student_out=12,
    student_window=8,
    seq_dim=16,
    tcn_dilations=(1, 2, 4, 8),
    dropout=0.0,
)


def _podcastish(seconds: float, seed: int) -> np.ndarray:
    """Noise 'speech' with syllable-rate loudness changes, a tonal 'jingle' and pauses."""
    rng = np.random.default_rng(seed)
    n = int(seconds * SAMPLE_RATE)
    t = np.arange(n) / SAMPLE_RATE
    speech = rng.standard_normal(n) * (0.05 + 0.1 * (np.sin(2 * np.pi * 4 * t) > 0))
    out = speech * np.repeat(rng.uniform(0.3, 1.0, n // 8000 + 1), 8000)[:n]
    a, b = int(0.4 * n), int(0.55 * n)  # music-like section
    tt = t[a:b]
    out[a:b] = 0.2 * (np.sin(2 * np.pi * 440 * tt) + 0.5 * np.sin(2 * np.pi * 660 * tt))
    for c in (0.2, 0.39, 0.56, 0.8):  # short pauses
        i = int(c * n)
        out[i : i + 6000] *= 0.01
    return out.astype(np.float32)


def _write_wav16(path: Path, pcm: np.ndarray, rate: int = SAMPLE_RATE, channels: int = 1) -> None:
    pcm16 = np.clip(np.round(pcm * 32767), -32768, 32767).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(channels)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(pcm16.tobytes())


def _postprocess_cases() -> list[dict]:
    step, frame = 0.5, 0.02
    fps = round(step / frame)
    rng = np.random.default_rng(3)

    def probs(n: int, ads: list[tuple[int, int, float, int]]) -> np.ndarray:
        p = np.zeros((n, 3), np.float32)
        p_ad = rng.uniform(0.0, 0.2, n).astype(np.float32)
        cls = np.ones(n, int)
        for a, b, level, c in ads:
            p_ad[a:b] = level + rng.uniform(-0.05, 0.05, b - a)
            cls[a:b] = c
        p[:, 0] = 1 - p_ad
        for i in range(n):
            p[i, cls[i]] = p_ad[i] * 0.8
            p[i, 3 - cls[i]] = p_ad[i] * 0.2
        return p

    def energy(n: int, dips: list[float]) -> np.ndarray:
        e = rng.uniform(-1.0, 1.0, n * fps) + 5.0
        for t in dips:
            i = round(t / frame)
            e[i - 2 : i + 3] = -3.0
        return e

    cases = [
        ("clear_sponsor", probs(400, [(100, 160, 0.95, 1)]), None),
        ("selfpromo_majority", probs(400, [(50, 90, 0.9, 2)]), None),
        ("too_short_dropped", probs(200, [(40, 52, 0.95, 1)]), None),
        ("hysteresis_never_hi", probs(200, [(40, 120, 0.55, 1)]), None),
        ("merge_close_gap", probs(400, [(100, 140, 0.9, 1), (144, 190, 0.9, 1)]), None),
        ("no_merge_wide_gap", probs(400, [(100, 140, 0.9, 1), (148, 190, 0.9, 1)]), None),
        ("hysteresis_tail", probs(400, [(100, 130, 0.9, 1), (130, 170, 0.5, 1)]), None),
        ("at_edges", probs(300, [(0, 40, 0.9, 1), (260, 300, 0.9, 2)]), None),
        ("snap_into_pauses", probs(400, [(100, 160, 0.9, 1)]), energy(400, [49.3, 80.9])),
        ("snap_out_of_range", probs(400, [(100, 160, 0.9, 1)]), energy(400, [45.0, 86.0])),
        ("snap_at_edges", probs(300, [(0, 40, 0.9, 1), (260, 300, 0.9, 1)]), energy(300, [0.5])),
        # last, so the cases above keep their random draws. At the default weight
        # (0.5) selfpromo_majority is not skipped; at weight 1 it is.
        ("selfpromo_weight_1", probs(400, [(50, 90, 0.9, 2)]), None, {"promo_weight": 1.0}),
        # P(skip) is 0.9 x level here. One break skipped, one only asked about, and a
        # question run touching the skip (dropped: it overlaps).
        (
            "questions_below_hi",
            probs(600, [(100, 160, 0.98, 1), (300, 360, 0.82, 1), (160, 175, 0.75, 1)]),
            None,
            {"hi": 0.85, "lo": 0.4},
        ),
    ]
    out = []
    for name, p, e, *over in cases:
        # Few decimals keep the file small; both sides parse the same float32 values.
        p = np.round(p.astype(np.float64), 4).astype(np.float32)
        e = None if e is None else np.round(e, 2).astype(np.float32)
        cfg = pp.PostConfig(**{**pp.PostConfig().to_dict(), **(over[0] if over else {})})
        segs = pp.segments(p, step, cfg, energy=e, frame=frame)
        asks = pp.questions(p, step, cfg, energy=e, frame=frame)
        out.append(
            {
                "name": name,
                "config": over[0] if over else None,
                "probs": [[round(float(v), 4) for v in row] for row in p],
                "energy": None if e is None else [round(float(v), 2) for v in e],
                "expected": [
                    {"cls": s.cls, "start": s.start, "end": s.end, "score": s.score} for s in segs
                ],
                "questions": [
                    {"cls": s.cls, "start": s.start, "end": s.end, "score": s.score} for s in asks
                ],
            }
        )
    return out


def write_postprocess(out: Path = FIXTURES) -> None:
    """Only ``postprocess.json`` (no model needed)."""
    (out / "postprocess.json").write_text(
        json.dumps(
            {
                "step": 0.5,
                "frame": 0.02,
                "config": pp.PostConfig().to_dict(),
                "cases": _postprocess_cases(),
            }
        )
    )


def run(out: Path = FIXTURES) -> None:
    out.mkdir(parents=True, exist_ok=True)
    torch.manual_seed(0)
    model = AdDetector(TINY).eval()
    with torch.no_grad():  # non-trivial norm stats, as a trained model has
        model.encoder.norm.mean.uniform_(-12, -4)
        model.encoder.norm.std.uniform_(1.5, 3.0)
    meta = export(model, out / "model")
    meta["chunk_steps"] = 24  # 12 s chunks: the 29.5 s clip spans 24 + 24 + 11 steps
    (out / "model" / "model.json").write_text(json.dumps(meta, indent=2))

    pcm = _podcastish(29.5, seed=1)
    _write_wav16(out / "clip.wav", pcm)
    pcm = load(out / "clip.wav")  # exactly what a decoder returns from the file
    sps = meta["samples_per_step"]
    pcm = pcm[: len(pcm) // sps * sps]
    probs, energy = reference(model, pcm)
    (out / "clip.json").write_text(json.dumps({"probs": probs.tolist(), "energy": energy.tolist()}))

    # The same clip through a tiny student: 24 + 24 + 11 steps, the last chunk padded
    # to 16; every chunk reads one step of lookahead.
    torch.manual_seed(0)
    student = AdDetector(TINY_STUDENT).eval()
    with torch.no_grad():
        student.encoder.student.mel_mean.uniform_(-12, -4)
        student.encoder.student.mel_std.uniform_(1.5, 3.0)
    smeta = export(student, out / "model_student")
    smeta["chunk_steps"] = 24
    (out / "model_student" / "model.json").write_text(json.dumps(smeta, indent=2))
    probs, energy = reference(student, pcm)
    (out / "clip_student.json").write_text(
        json.dumps({"probs": probs.tolist(), "energy": energy.tolist()})
    )

    # Decoding/resampling: 10 s of 44.1 kHz stereo, as MP3, AAC and Opus.
    src = _podcastish(10.0, seed=2)
    up = np.interp(np.arange(10 * 44100) / 44100, np.arange(len(src)) / SAMPLE_RATE, src)
    stereo = np.stack([up, 0.8 * up], 1).astype(np.float32).ravel()
    raw = out / "_tone.wav"
    _write_wav16(raw, stereo, rate=44100, channels=2)
    for name, args in (
        ("tone_44k.mp3", ["-c:a", "libmp3lame", "-b:a", "64k"]),
        ("tone_44k.m4a", ["-c:a", "aac", "-b:a", "64k"]),
        ("tone.opus", ["-c:a", "libopus", "-b:a", "48k"]),
    ):
        subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-i", str(raw), *args, str(out / name)], check=True
        )
    raw.unlink()
    ref = load(out / "tone_44k.mp3")  # ffmpeg decode + resample to 16 kHz mono
    # Opus at this bitrate changes the level of the quiet stretches, so it is
    # checked against ffmpeg's decode of the Opus file itself.
    opus = load(out / "tone.opus")
    (out / "tone.json").write_text(
        json.dumps(
            {
                "seconds": 10.0,
                "rms_10ms": _rms_steps(ref, 160).round(6).tolist(),
                "opus_rms_10ms": _rms_steps(opus, 160).round(6).tolist(),
            }
        )
    )

    write_postprocess(out)
    total = sum(p.stat().st_size for p in out.rglob("*") if p.is_file())
    print(f"golden fixtures written to {out} ({total / 1024:.0f} KiB)")


def _rms_steps(pcm: np.ndarray, step: int = 8000) -> np.ndarray:
    n = len(pcm) // step
    return np.sqrt((pcm[: n * step].reshape(n, step) ** 2).mean(1))
