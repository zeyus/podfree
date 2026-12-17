"""Audio helpers built on ffmpeg/ffprobe (torchaudio has no ROCm 10 build, and ffmpeg
decodes every podcast codec)."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import numpy as np

SAMPLE_RATE = 16_000


def probe_duration(path: Path) -> float:
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "json", str(path)],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    return float(json.loads(out)["format"]["duration"])


def transcode(src: Path, dst: Path, bitrate: str = "24k") -> None:
    """Re-encode to 16 kHz mono Opus, the storage format for training audio."""
    dst.parent.mkdir(parents=True, exist_ok=True)
    tmp = dst.with_suffix(".tmp.opus")
    subprocess.run(
        [
            "ffmpeg",
            "-nostdin",
            "-v",
            "error",
            "-y",
            "-i",
            str(src),
            "-vn",
            "-ac",
            "1",
            "-ar",
            str(SAMPLE_RATE),
            "-c:a",
            "libopus",
            "-b:a",
            bitrate,
            "-application",
            "audio",
            # Lower complexity encodes ~3x faster, with no audible loss at 16 kHz for training.
            "-compression_level",
            "3",
            str(tmp),
        ],
        check=True,
    )
    tmp.rename(dst)


def load(path: Path, start: float = 0.0, duration: float | None = None) -> np.ndarray:
    """Decode (a slice of) a file to float32 mono PCM at 16 kHz."""
    cmd = ["ffmpeg", "-nostdin", "-v", "error"]
    if start > 0:
        cmd += ["-ss", f"{start:.3f}"]
    cmd += ["-i", str(path)]
    if duration is not None:
        cmd += ["-t", f"{duration:.3f}"]
    cmd += ["-ac", "1", "-ar", str(SAMPLE_RATE), "-f", "f32le", "-"]
    raw = subprocess.run(cmd, check=True, capture_output=True).stdout
    return np.frombuffer(raw, dtype=np.float32).copy()


def duration_ok(actual: float, expected: float, tol: float = 1.5) -> bool:
    """SponsorBlock timestamps are only valid for the exact upload they were made on."""
    return abs(actual - expected) <= tol
