"""HGF surprise features as sequence-model input.

Two steps, in two environments:

1. ``project <ckpt> [k]`` (ml env: ``uv run python scripts/hgf_seq.py project ...``):
   embeds every split episode with the checkpoint's frozen encoder, centres each
   episode on its own mean (as ``episode_contrast`` does for the statistics), fits PCA
   on train for the learned embedding and the step statistics separately, and writes
   the top ``k`` PCs of each at unit scale -> ``data/hgf_seq/u/<episode>.npy``
   (T, 2k) float32, plus ``data/hgf_seq/pca.npz``.
2. ``filter`` (pyhgf env: ``../../pyhgf/.venv/bin/python -I scripts/hgf_seq.py filter``):
   one 3-level continuous HGF per component (input <- value parent <- volatility
   parent, pyhgf defaults) -> ``data/hgf_seq/feat/<episode>.npy`` (T, 4 * 2k) float16:
   per component the surprise (-log p of the observation), |value prediction error|,
   the level-2 volatility prediction error and the level-3 mean.

Every episode is padded to one length so jax compiles the scan once; the filter is
causal, so the padding can't change the real steps.

``train --stage seq --extra-dir data/hgf_seq/feat`` then feeds the features to the TCN.
That option was taken out of the package again after `runs/student-hgf1` (no gain); apply
``runs/student-hgf1/extra-input.patch`` to bring it back.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

OUT = Path("data/hgf_seq")
SPLITS = ("train", "val", "test")


def project(ckpt: str, k: int = 8) -> None:
    import torch

    from podfree_ml import dataset as D
    from podfree_ml import evaluate as E
    from podfree_ml.model import load_checkpoint

    device = "cuda" if torch.cuda.is_available() else "cpu"
    model, _ = load_checkpoint(ckpt, map_location=device)
    model.to(device).eval()
    fps = model.cfg.frontend.frames_per_step
    n_stats = model.cfg.n_stats
    (OUT / "u").mkdir(parents=True, exist_ok=True)
    emb: dict[str, np.ndarray] = {}
    split_of: dict[str, str] = {}
    for split in SPLITS:
        for ep in D.load_episodes(split, model.cfg.frontend):
            mel, _ = D.align(np.asarray(ep.mel()), ep.labels, fps)
            e = E.embed_episode(model, mel, device).float().cpu().numpy().T  # (T, D)
            emb[ep.episode_id] = (e - e.mean(0)).astype(np.float16)
            split_of[ep.episode_id] = split
        print(split, sum(s == split for s in split_of.values()), "episodes", flush=True)

    rng = np.random.default_rng(0)
    train = np.concatenate([e for i, e in emb.items() if split_of[i] == "train"])
    train = train[rng.permutation(len(train))[:300_000]].astype(np.float32)
    d_emb = train.shape[1] - n_stats
    blocks = {"emb": slice(0, d_emb), "stats": slice(d_emb, None)}
    pca = {}
    for name, sl in blocks.items():
        X = train[:, sl]
        mu = X.mean(0)
        _, S, Vt = np.linalg.svd(X - mu, full_matrices=False)
        P = Vt[:k].T
        sd = ((X - mu) @ P).std(0)
        pca[f"{name}_P"], pca[f"{name}_mu"], pca[f"{name}_sd"] = P, mu, sd
        print(f"{name}: top {k} PCs explain {(S[:k] ** 2).sum() / (S**2).sum():.1%}")
    np.savez(OUT / "pca.npz", ckpt=ckpt, k=k, **pca)
    for i, e in emb.items():
        e = e.astype(np.float32)
        u = [
            ((e[:, sl] - pca[f"{n}_mu"]) @ pca[f"{n}_P"]) / pca[f"{n}_sd"]
            for n, sl in blocks.items()
        ]
        np.save(OUT / "u" / f"{i}.npy", np.concatenate(u, 1).astype(np.float32))
    print(f"wrote {len(emb)} episodes -> {OUT / 'u'}")


def build_network(n: int):
    from pyhgf.model import Network

    net = Network()
    net.add_nodes(n_nodes=n)  # 0..n-1: observed components
    for i in range(n):
        net.add_nodes(value_children=i)  # n+i: level 2 (value)
    for i in range(n):
        net.add_nodes(volatility_children=n + i)  # 2n+i: level 3 (volatility)
    return net


def hgf_features(net, u: np.ndarray, pad_to: int) -> np.ndarray:
    """``(T, n)`` unit-scale inputs -> ``(T, 4n)`` features (see module docstring)."""
    T, n = u.shape
    x = np.zeros((pad_to, n), np.float32)
    x[:T] = u
    net.input_data(input_data=x)
    tr = net.node_trajectories
    cols = []
    for i in range(n):
        mu = np.asarray(tr[i]["expected_mean"])[:T]
        pi = np.asarray(tr[i]["expected_precision"])[:T]
        surprise = 0.5 * (np.log(2 * np.pi) - np.log(pi) + pi * (u[:, i] - mu) ** 2)
        vpe = np.abs(np.asarray(tr[i]["temp"]["value_prediction_error"])[:T])
        volpe = np.asarray(tr[n + i]["temp"]["volatility_prediction_error"])[:T]
        lvl3 = np.asarray(tr[2 * n + i]["mean"])[:T]
        cols += [surprise, vpe, volpe, lvl3]
    f = np.nan_to_num(np.stack(cols, 1), nan=0.0, posinf=50.0, neginf=-50.0)
    return np.clip(f, -50, 50)


def filter_all() -> None:
    import time

    src = sorted((OUT / "u").glob("*.npy"))
    dst = OUT / "feat"
    dst.mkdir(parents=True, exist_ok=True)
    lengths = [np.load(p, mmap_mode="r").shape for p in src]
    n = lengths[0][1]
    pad_to = -(-max(t for t, _ in lengths) // 1000) * 1000
    net = build_network(n)
    print(f"{len(src)} episodes, {n} components, padded to {pad_to} steps", flush=True)
    t0 = time.time()
    for j, p in enumerate(src):
        out = dst / p.name
        if out.exists():
            continue
        f = hgf_features(net, np.load(p), pad_to)
        np.save(out, f.astype(np.float16))
        if j % 50 == 0:
            print(f"{j}/{len(src)} {time.time() - t0:.0f} s", flush=True)
    print("done", time.time() - t0)


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "project":
        project(sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 8)
    elif cmd == "filter":
        filter_all()
    else:
        raise SystemExit(__doc__)
