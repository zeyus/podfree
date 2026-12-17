"""Distillation targets: whisper-tiny's final encoder features,
mean-pooled to 0.5 s steps, for every episode in the splits that has features.
Writes data/teacher/<episode>.npy, (n_steps, 384) float16, where n_steps matches
dataset.align(mel, labels). Whisper sees fixed 30 s chunks starting at 0 s (60 steps),
so a student trained on the same 60-step grid gets the same context as the teacher.
Episodes already in data/probe are copied from there (same computation).

Usage (from ml/): uv run --group speech --inexact python scripts/teacher_extract.py [device]
"""

import sys
from pathlib import Path

import numpy as np
import torch
from tqdm import tqdm
from transformers import WhisperFeatureExtractor, WhisperModel

from podfree_ml import audio, paths
from podfree_ml.dataset import load_episodes

OUT = Path("data/teacher")
OUT.mkdir(parents=True, exist_ok=True)
dev = sys.argv[1] if len(sys.argv) > 1 else "cuda"
torch.set_num_threads(4)
DT = torch.float16 if dev == "cuda" else torch.float32
W = "data/models/whisper-tiny"
fe = WhisperFeatureExtractor.from_pretrained(W)
filters = torch.tensor(fe.mel_filters, dtype=torch.float32, device=dev)  # (201, 80)
window = torch.hann_window(400, device=dev)
wenc = WhisperModel.from_pretrained(W).encoder.to(dev).eval().to(DT)
CH = 480_000  # 30 s at 16 kHz


def whisper_logmel(x: torch.Tensor) -> torch.Tensor:  # same as probe_extract.py
    st = torch.stft(x, 400, 160, window=window, return_complex=True)
    mag = st[..., :-1].abs() ** 2
    mel = (filters.T @ mag).clamp(min=1e-10).log10()
    mel = torch.maximum(mel, mel.amax(dim=(1, 2), keepdim=True) - 8.0)
    return (mel + 4.0) / 4.0


@torch.no_grad()
def whisper_steps(wav: np.ndarray, n_steps: int) -> np.ndarray:
    n_ch = -(-len(wav) // CH)
    pad = np.zeros(n_ch * CH, dtype=np.float32)
    pad[: len(wav)] = wav
    chunks = torch.from_numpy(pad).view(n_ch, CH)
    out = []
    for i in range(0, n_ch, 16):
        x = whisper_logmel(chunks[i : i + 16].to(dev)).to(DT)
        h = wenc(x).last_hidden_state  # (B, 1500, 384) at 50 fps
        out.append(h.view(h.shape[0], 60, 25, 384).mean(2).reshape(-1, 384).float().cpu())
    return torch.cat(out)[:n_steps].numpy().astype(np.float16)


eps = load_episodes(None)
for ep in tqdm(eps):
    dst = OUT / f"{ep.episode_id}.npy"
    if dst.exists():
        continue
    n = min(ep.n_steps, len(ep.mel()) // 25)
    probe = Path("data/probe") / f"{ep.episode_id}.npz"
    if probe.exists():
        w = np.load(probe)["whisper"]
    else:
        w = whisper_steps(audio.load(paths.AUDIO_DIR / f"{ep.episode_id}.opus"), n)
    np.save(dst, w[:n])
