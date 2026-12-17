"""Per-0.5 s features for a linear-probe comparison: whisper-tiny encoder (mean over
each step's 25 frames) vs the e2e-1 encoder, plus e2e-1's own probabilities."""

import random
import sys
from pathlib import Path

import numpy as np
import torch
from tqdm import tqdm
from transformers import WhisperFeatureExtractor, WhisperModel

from podfree_ml import audio, paths
from podfree_ml.dataset import align, load_episodes
from podfree_ml.evaluate import embed_mel_chunked
from podfree_ml.model import load_checkpoint

OUT = Path("data/probe")
OUT.mkdir(parents=True, exist_ok=True)
dev = sys.argv[2] if len(sys.argv) > 2 else "cuda"
torch.set_num_threads(4)
DT = torch.float16 if dev == "cuda" else torch.float32
W = "data/models/whisper-tiny"
fe = WhisperFeatureExtractor.from_pretrained(W)
filters = torch.tensor(fe.mel_filters, dtype=torch.float32, device=dev)  # (201, 80)
window = torch.hann_window(400, device=dev)
wenc = WhisperModel.from_pretrained(W).encoder.to(dev).eval().to(DT)
model, _ = load_checkpoint("runs/e2e-1/last.pt", map_location=dev)
model.to(dev).eval()
CH = 480_000  # 30 s at 16 kHz


def whisper_logmel(x: torch.Tensor) -> torch.Tensor:  # (B, 480000) -> (B, 80, 3000)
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


eps = []
for split, k in (("train", int(sys.argv[1])), ("val", None)):
    e = load_episodes(split)
    random.Random(0).shuffle(e)
    eps += [(split, x) for x in (e[:k] if k else e)]
for split, ep in tqdm(eps):
    dst = OUT / f"{ep.episode_id}.npz"
    if dst.exists():
        continue
    mel, lab = align(np.asarray(ep.mel()), ep.labels, 25)
    with torch.no_grad():
        emb = embed_mel_chunked(model.encoder, mel, dev)  # (E, N)
        probs = torch.softmax(model.seq(emb[None])[0].float(), 0).T.cpu().numpy()
    n = len(lab)
    wav = audio.load(paths.AUDIO_DIR / f"{ep.episode_id}.opus")
    w = whisper_steps(wav, n)
    n = min(n, len(w))
    origin = ep.origin if ep.origin is not None else np.where(ep.labels > 0, 1, 0)
    np.savez(
        dst,
        split=split,
        channel=ep.channel_id,
        lab=lab[:n],
        origin=origin[:n],
        ours=emb.T[:n].cpu().numpy().astype(np.float16),
        whisper=w[:n],
        probs=probs[:n].astype(np.float16),
    )
