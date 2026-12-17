"""Log-mel front-end, shared by training and the exported on-device model.

STFT is a ``conv1d`` with a fixed windowed-DFT basis rather than ``torch.stft``.
The ONNX graph then only contains Conv/Mul/MatMul/Log, which every runtime
(including tract on Android) supports, and the device computes exactly what
training saw.

Framing: frame ``t`` covers samples ``[t*hop, t*hop + n_fft)``. The input is
right-padded by ``n_fft - hop``, so a signal of ``S`` samples (a multiple of
``hop``) gives exactly ``S / hop`` frames. Chunks can then be joined exactly.

``extract`` is pipeline step 6: decode every downloaded episode and store its
log-mel matrix as fp16 ``.npy`` (about 23 MB per hour).
"""

from __future__ import annotations

import math
from dataclasses import asdict, dataclass

import numpy as np
import polars as pl
import torch
import torch.nn.functional as F
from torch import nn
from tqdm import tqdm

from . import audio, paths

FEATURES_DIR = paths.DATA / "features"


@dataclass(frozen=True)
class FrontendConfig:
    sample_rate: int = audio.SAMPLE_RATE
    n_fft: int = 400  # 25 ms
    hop: int = 320  # 20 ms -> 50 frames/s
    n_mels: int = 64
    f_min: float = 50.0
    f_max: float = 7600.0
    step_seconds: float = 0.5  # model output resolution

    @property
    def frames_per_step(self) -> int:
        f = self.step_seconds * self.sample_rate / self.hop
        assert f == int(f), "step must be a whole number of hops"
        return int(f)

    @property
    def samples_per_step(self) -> int:
        return self.frames_per_step * self.hop


def _hz_to_mel(f):
    return 2595.0 * np.log10(1.0 + np.asarray(f) / 700.0)


def _mel_to_hz(m):
    return 700.0 * (10.0 ** (np.asarray(m) / 2595.0) - 1.0)


def mel_filterbank(cfg: FrontendConfig) -> np.ndarray:
    """HTK-style triangular filters, area-normalised (Slaney), shape ``(n_mels, n_bins)``."""
    n_bins = cfg.n_fft // 2 + 1
    freqs = np.linspace(0, cfg.sample_rate / 2, n_bins)
    mels = np.linspace(_hz_to_mel(cfg.f_min), _hz_to_mel(cfg.f_max), cfg.n_mels + 2)
    hz = _mel_to_hz(mels)
    fb = np.zeros((cfg.n_mels, n_bins), dtype=np.float64)
    for i in range(cfg.n_mels):
        lo, c, hi = hz[i], hz[i + 1], hz[i + 2]
        up = (freqs - lo) / (c - lo)
        down = (hi - freqs) / (hi - c)
        fb[i] = np.maximum(0.0, np.minimum(up, down)) * (2.0 / (hi - lo))
    return fb.astype(np.float32)


def dft_basis(cfg: FrontendConfig) -> np.ndarray:
    """Hann-windowed real/imag DFT basis, shape ``(2 * n_bins, 1, n_fft)``."""
    n = np.arange(cfg.n_fft)
    k = np.arange(cfg.n_fft // 2 + 1)[:, None]
    window = 0.5 - 0.5 * np.cos(2 * np.pi * n / cfg.n_fft)  # periodic Hann
    ang = 2 * np.pi * k * n / cfg.n_fft
    basis = np.concatenate([np.cos(ang) * window, -np.sin(ang) * window])
    return basis[:, None, :].astype(np.float32)


class LogMel(nn.Module):
    """``(B, S)`` PCM -> ``(B, n_mels, S // hop)`` natural-log mel power."""

    def __init__(self, cfg: FrontendConfig = FrontendConfig()):
        super().__init__()
        self.cfg = cfg
        self.register_buffer("basis", torch.from_numpy(dft_basis(cfg)), persistent=False)
        self.register_buffer("fb", torch.from_numpy(mel_filterbank(cfg)), persistent=False)
        self.n_bins = cfg.n_fft // 2 + 1

    def forward(self, pcm: torch.Tensor) -> torch.Tensor:
        x = F.pad(pcm.unsqueeze(1), (0, self.cfg.n_fft - self.cfg.hop))
        spec = F.conv1d(x, self.basis, stride=self.cfg.hop)  # (B, 2*bins, T)
        re, im = spec[:, : self.n_bins], spec[:, self.n_bins :]
        power = re * re + im * im
        mel = torch.matmul(self.fb, power)  # (B, n_mels, T)
        return torch.log(mel + 1e-6)


def pad_to_step(pcm: np.ndarray, cfg: FrontendConfig) -> np.ndarray:
    n = cfg.samples_per_step
    rem = (-len(pcm)) % n
    return np.pad(pcm, (0, rem)) if rem else pcm


@torch.no_grad()
def logmel_long(
    pcm: np.ndarray, frontend: LogMel, device: str, chunk_s: float = 600.0
) -> np.ndarray:
    """Log-mel of an arbitrarily long signal, computed in chunks; returns ``(T, n_mels)`` fp16."""
    cfg = frontend.cfg
    pcm = pad_to_step(pcm, cfg)
    chunk = int(chunk_s * cfg.sample_rate) // cfg.samples_per_step * cfg.samples_per_step
    extra = cfg.n_fft - cfg.hop  # lookahead the last frame of a chunk needs
    out = []
    for a in range(0, len(pcm), chunk):
        b = min(a + chunk, len(pcm))
        seg = pcm[a : b + extra]
        x = torch.from_numpy(np.ascontiguousarray(seg)).to(device)[None]
        m = frontend(x)[0, :, : (b - a) // cfg.hop]  # drop frames from the lookahead
        out.append(m.T.half().cpu().numpy())
    return np.concatenate(out)


def feature_path(episode_id: str):
    return FEATURES_DIR / f"{episode_id}.npy"


def extract(device: str | None = None, limit: int | None = None) -> None:
    """Pipeline step 6: decode downloaded audio to fp16 log-mel ``.npy`` files."""
    device = device or ("cuda" if torch.cuda.is_available() else "cpu")
    FEATURES_DIR.mkdir(parents=True, exist_ok=True)
    cfg = FrontendConfig()
    (FEATURES_DIR / "frontend.json").write_text(pl.DataFrame([asdict(cfg)]).write_json())
    frontend = LogMel(cfg).to(device)
    # Every finished audio file (clean episodes and DAI variants alike).
    ids = sorted(p.stem for p in paths.AUDIO_DIR.glob("*.opus") if not p.stem.endswith(".tmp"))
    todo = [e for e in ids if not feature_path(e).exists()][:limit]
    print(f"{len(ids) - len(todo):,} done, {len(todo):,} to extract on {device}")
    for eid in tqdm(todo, unit="ep"):
        mel = logmel_long(audio.load(paths.AUDIO_DIR / f"{eid}.opus"), frontend, device)
        tmp = feature_path(eid).with_suffix(".tmp.npy")
        np.save(tmp, mel)
        tmp.rename(feature_path(eid))


def n_steps(duration: float, cfg: FrontendConfig = FrontendConfig()) -> int:
    return math.ceil(duration / cfg.step_seconds)
