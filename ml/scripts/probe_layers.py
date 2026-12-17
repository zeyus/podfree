"""Per-0.5 s whisper-tiny features from every encoder depth, for the episodes already in
data/probe (run probe_extract.py first). Writes data/probe_layers/<episode>.npz with
  stem: conv stem output, positional embedding NOT added (the encoder adds it next)
  b1, b2, b3: output of transformer blocks 1-3 (no final layer norm)
Block 4 + final layer norm is the `whisper` key in data/probe.

Usage: probe_layers.py [device]   (default cuda)
"""

import glob
import sys
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F
from tqdm import tqdm
from transformers import WhisperFeatureExtractor, WhisperModel

from podfree_ml import audio, paths

OUT = Path("data/probe_layers")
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
KEYS = ("stem", "b1", "b2", "b3")


def whisper_logmel(x: torch.Tensor) -> torch.Tensor:  # same as probe_extract.py
    st = torch.stft(x, 400, 160, window=window, return_complex=True)
    mag = st[..., :-1].abs() ** 2
    mel = (filters.T @ mag).clamp(min=1e-10).log10()
    mel = torch.maximum(mel, mel.amax(dim=(1, 2), keepdim=True) - 8.0)
    return (mel + 4.0) / 4.0


def pool(h: torch.Tensor) -> torch.Tensor:  # (B, 1500, 384) -> (B*60, 384)
    return h.view(h.shape[0], 60, 25, 384).mean(2).reshape(-1, 384).float().cpu()


@torch.no_grad()
def layer_steps(wav: np.ndarray, n_steps: int) -> dict[str, np.ndarray]:
    n_ch = -(-len(wav) // CH)
    pad = np.zeros(n_ch * CH, dtype=np.float32)
    pad[: len(wav)] = wav
    chunks = torch.from_numpy(pad).view(n_ch, CH)
    out = {k: [] for k in KEYS}
    for i in range(0, n_ch, 16):
        x = whisper_logmel(chunks[i : i + 16].to(dev)).to(DT)
        h = F.gelu(wenc.conv1(x))
        h = F.gelu(wenc.conv2(h)).permute(0, 2, 1)  # (B, 1500, 384)
        out["stem"].append(pool(h))
        h = h + wenc.embed_positions.weight
        for j, layer in enumerate(wenc.layers[:3]):
            h = layer(h, None)
            h = h[0] if isinstance(h, tuple) else h
            out[f"b{j + 1}"].append(pool(h))
    return {k: torch.cat(v)[:n_steps].numpy().astype(np.float16) for k, v in out.items()}


for p in tqdm(sorted(glob.glob("data/probe/*.npz"))):
    ep = Path(p).stem
    dst = OUT / f"{ep}.npz"
    if dst.exists():
        continue
    n = len(np.load(p)["lab"])
    wav = audio.load(paths.AUDIO_DIR / f"{ep}.opus")
    feats = layer_steps(wav, n)
    assert all(len(v) == n for v in feats.values()), (ep, n, [len(v) for v in feats.values()])
    np.savez(dst, **feats)
