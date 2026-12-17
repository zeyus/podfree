"""Distil whisper-tiny's encoder into a small student on our 64-band log-mel.

The student sees the same fixed 30 s windows as the teacher (60 steps, starting at 0 s):
  conv stem 50 -> 10 frames/s, a small pre-norm transformer over the window's 300 tokens,
  mean-pool to 0.5 s steps, linear to the teacher's 384 dims.
Loss: MSE against the standardised teacher features (data/teacher, teacher_extract.py).

Usage (from ml/):
  uv run python scripts/distill.py train <run-name> [--dim 160 --layers 5 --epochs 12]
  uv run python scripts/distill.py embed <run-name>   # -> data/probe_student/<ep>.npz
  uv run python scripts/distill.py speed <run-name>   # params, 1-thread CPU speed
Then: uv run python scripts/probe_fit.py student_<run-name>
"""

import argparse
import glob
import json
import math
import os
import random
import time
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F
from torch import nn
from torch.utils.data import DataLoader, Dataset

os.environ.setdefault("MIOPEN_FIND_MODE", "FAST")

from podfree_ml.dataset import load_episodes, norm_stats
from podfree_ml.model import Student

WIN = 60  # steps per window (30 s), the teacher's chunk
FPS = 25  # mel frames per step
TEACHER = Path("data/teacher")
RUNS = Path("runs")


class Windows(Dataset):
    def __init__(self, episodes):
        self.eps = [e for e in episodes if (TEACHER / f"{e.episode_id}.npy").exists()]
        self.idx = []
        for i, e in enumerate(self.eps):
            n = len(np.load(TEACHER / f"{e.episode_id}.npy", mmap_mode="r"))
            self.idx += [(i, w) for w in range(n // WIN)]

    def __len__(self):
        return len(self.idx)

    def __getitem__(self, k):
        i, w = self.idx[k]
        e = self.eps[i]
        mel = np.asarray(e.mel()[w * WIN * FPS : (w + 1) * WIN * FPS], dtype=np.float32)
        t = np.load(TEACHER / f"{e.episode_id}.npy", mmap_mode="r")[w * WIN : (w + 1) * WIN]
        return torch.from_numpy(mel.T.copy()), torch.from_numpy(np.asarray(t, np.float32))


def augment(mel: torch.Tensor) -> torch.Tensor:
    """Gain and EQ only (additive in log-mel). No masking: the teacher heard it all."""
    B, F_, _ = mel.shape
    dev = mel.device
    on = (torch.rand(B, 1, 1, device=dev) < 0.8).float()
    x = torch.linspace(-1, 1, F_, device=dev)[None, :, None]
    gain = torch.empty(B, 1, 1, device=dev).uniform_(-1.5, 1.5)
    tilt = torch.empty(B, 1, 1, device=dev).uniform_(-0.6, 0.6) * x
    bump = torch.empty(B, 1, 1, device=dev).uniform_(-0.4, 0.4) * torch.cos(torch.pi * x)
    return mel + on * (gain + tilt + bump)


def teacher_stats(ds: Windows, n: int = 4000) -> tuple[torch.Tensor, torch.Tensor]:
    picks = random.Random(0).sample(range(len(ds)), min(n, len(ds)))
    t = torch.cat([ds[k][1] for k in picks])
    return t.mean(0), t.std(0) + 1e-4


def load_student(name: str, device="cpu") -> Student:
    ck = torch.load(RUNS / name / "student.pt", map_location=device, weights_only=False)
    m = Student(**ck["cfg"])
    m.load_state_dict(ck["state"])
    return m.to(device).eval()


def train(a):
    torch.manual_seed(0)
    random.seed(0)
    np.random.seed(0)
    dev = "cuda"
    out = RUNS / a.name
    out.mkdir(parents=True, exist_ok=True)
    tr_eps, va_eps = load_episodes("train"), load_episodes("val")
    tr, va = Windows(tr_eps), Windows(va_eps)
    print(f"windows: train {len(tr)} ({len(tr.eps)} eps), val {len(va)} ({len(va.eps)} eps)")
    cfg = {"dim": a.dim, "layers": a.layers, "heads": a.heads}
    model = Student(**cfg).to(dev)
    mm, ms = norm_stats(tr.eps)
    model.mel_mean.copy_(torch.from_numpy(mm))
    model.mel_std.copy_(torch.from_numpy(ms))
    t_mu, t_sd = (x.to(dev) for x in teacher_stats(tr))
    n_par = sum(p.numel() for p in model.parameters())
    print(f"student params {n_par / 1e6:.2f} M")
    dl = DataLoader(
        tr, a.batch, shuffle=True, num_workers=6, drop_last=True, persistent_workers=True
    )
    va_sub = torch.utils.data.Subset(
        va, random.Random(1).sample(range(len(va)), min(3000, len(va)))
    )
    dlv = DataLoader(va_sub, a.batch, num_workers=4)
    opt = torch.optim.AdamW(model.parameters(), a.lr, weight_decay=0.05)
    total, warm = a.epochs * len(dl), 1000
    sched = torch.optim.lr_scheduler.LambdaLR(
        opt,
        lambda s: (
            (s + 1) / warm
            if s < warm
            else 0.5 * (1 + math.cos(math.pi * min(1.0, (s - warm) / (total - warm))))
        ),
    )
    scaler = torch.amp.GradScaler()
    best, log = float("inf"), []
    for ep in range(a.epochs):
        model.train()
        t0, tl, nb = time.time(), 0.0, 0
        for mel, tgt in dl:
            mel, tgt = augment(mel.to(dev, non_blocking=True)), tgt.to(dev, non_blocking=True)
            with torch.autocast("cuda", dtype=torch.float16):
                pred = model(mel)
            loss = F.mse_loss(pred.float(), (tgt - t_mu) / t_sd)
            opt.zero_grad(set_to_none=True)
            scaler.scale(loss).backward()
            scaler.unscale_(opt)
            nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            scaler.step(opt)
            scaler.update()
            sched.step()
            tl, nb = tl + loss.item(), nb + 1
        model.eval()
        se = torch.zeros(384, device=dev)
        var = torch.zeros(384, device=dev)
        cos, nv = 0.0, 0
        with torch.no_grad():
            for mel, tgt in dlv:
                mel, tgt = mel.to(dev), (tgt.to(dev) - t_mu) / t_sd
                with torch.autocast("cuda", dtype=torch.float16):
                    pred = model(mel).float()
                se += (pred - tgt).pow(2).sum((0, 1))
                var += tgt.pow(2).sum((0, 1))
                cos += F.cosine_similarity(pred * t_sd + t_mu, tgt * t_sd + t_mu, -1).sum().item()
                nv += tgt.shape[0] * tgt.shape[1]
        vl = (se.sum() / (nv * 384)).item()
        r2 = (1 - se / var).mean().item()
        rec = {
            "epoch": ep,
            "train": tl / nb,
            "val": vl,
            "val_r2": r2,
            "val_cos": cos / nv,
            "s": time.time() - t0,
        }
        log.append(rec)
        print(json.dumps(rec), flush=True)
        ck = {
            "cfg": cfg,
            "state": model.state_dict(),
            "t_mu": t_mu.cpu(),
            "t_sd": t_sd.cpu(),
            "epoch": ep,
        }
        torch.save(ck, out / "last.pt")
        if vl < best:
            best = vl
            torch.save(ck, out / "student.pt")
    (out / "log.json").write_text(json.dumps(log, indent=1))


@torch.no_grad()
def embed(a):
    """Student features for every probe episode, on the teacher's 60-step grid."""
    dev = "cuda"
    model = load_student(a.name, dev)
    eps = {e.episode_id: e for e in load_episodes(None)}
    dst_dir = Path("data/probe_student")
    dst_dir.mkdir(parents=True, exist_ok=True)
    key = f"student_{a.name}"
    for p in sorted(glob.glob("data/probe/*.npz")):
        eid = Path(p).stem
        dst = dst_dir / f"{eid}.npz"
        old = dict(np.load(dst)) if dst.exists() else {}
        n = len(np.load(p)["lab"])
        mel = np.asarray(eps[eid].mel(), dtype=np.float32)
        n_win = -(-n // WIN)
        pad = np.zeros((n_win * WIN * FPS, mel.shape[1]), np.float32)
        m = mel[: n_win * WIN * FPS]
        pad[: len(m)] = m
        pad[len(m) :] = math.log(1e-6)  # digital silence, as whisper pads with zeros
        x = torch.from_numpy(pad).view(n_win, WIN * FPS, -1).transpose(1, 2)
        out = torch.cat([model(x[i : i + 64].to(dev)).float().cpu() for i in range(0, n_win, 64)])
        old[key] = out.reshape(-1, out.shape[-1])[:n].numpy().astype(np.float16)
        np.savez(dst, **old)
    print(f"wrote {key} for {len(glob.glob('data/probe/*.npz'))} episodes")


@torch.no_grad()
def speed(a):
    torch.set_num_threads(1)
    model = load_student(a.name)
    n = sum(p.numel() for p in model.parameters())
    x = torch.randn(1, 64, WIN * FPS)
    model(x)
    t = time.perf_counter()
    for _ in range(10):
        model(x)
    dt = (time.perf_counter() - t) / 10
    print(
        f"{n / 1e6:.2f} M params ({n * 2 / 2**20:.1f} MiB fp16), torch cpu 1 thread: "
        f"{dt:.4f} s per 30 s -> {30 / dt:.0f}x real time"
    )


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["train", "embed", "speed"])
    ap.add_argument("name")
    ap.add_argument("--dim", type=int, default=160)
    ap.add_argument("--layers", type=int, default=5)
    ap.add_argument("--heads", type=int, default=4)
    ap.add_argument("--epochs", type=int, default=12)
    ap.add_argument("--batch", type=int, default=64)
    ap.add_argument("--lr", type=float, default=1e-3)
    a = ap.parse_args()
    {"train": train, "embed": embed, "speed": speed}[a.cmd](a)
