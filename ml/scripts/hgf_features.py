"""HGF surprise features: 3-level continuous HGFs over the top
principal components of a per-step embedding from data/probe, one HGF per component.
Writes data/probe_hgf/<episode>.npz with key `hgf_<source>`, per step and component:
surprise (-log p of the observation), |value prediction error|, the level-2 volatility
prediction error and the level-3 mean (log-volatility belief).

Needs pyhgf (jax), which is not in the ml env. Run from ml/ with pyhgf's own venv:
  ../../pyhgf/.venv/bin/python -I scripts/hgf_features.py [source] [n_components]
source: ours (default) or whisper.
"""

import glob
import sys
from pathlib import Path

import numpy as np
from pyhgf.model import Network

SRC = sys.argv[1] if len(sys.argv) > 1 else "ours"
K = int(sys.argv[2]) if len(sys.argv) > 2 else 8
OUT = Path("data/probe_hgf")
OUT.mkdir(parents=True, exist_ok=True)
files = sorted(glob.glob("data/probe/*.npz"))

# PCA on train episodes, each episode centred on its own mean (as the probes see them).
train = [np.load(p) for p in files if str(np.load(p)["split"]) == "train"]
X = np.concatenate([(x := f[SRC].astype(np.float32)) - x.mean(0) for f in train])
X = X[np.random.default_rng(0).permutation(len(X))[:200_000]]
_, S, Vt = np.linalg.svd(X - X.mean(0), full_matrices=False)
P = Vt[:K].T  # (D, K)
sd = (X @ P).std(0)
print(f"{SRC}: top {K} PCs explain {(S[:K] ** 2).sum() / (S**2).sum():.1%} of variance")

net = Network()
net.add_nodes(n_nodes=K)  # 0..K-1: observed components
for i in range(K):
    net.add_nodes(value_children=i)  # K+i: level 2 (value)
for i in range(K):
    net.add_nodes(volatility_children=K + i)  # 2K+i: level 3 (volatility)

for p in files:
    ep = Path(p).stem
    dst = OUT / f"{ep}.npz"
    old = dict(np.load(dst)) if dst.exists() else {}
    if f"hgf_{SRC}" in old:
        continue
    x = np.load(p)[SRC].astype(np.float32)
    u = ((x - x.mean(0)) @ P) / sd  # (T, K), unit scale
    net.input_data(input_data=u)
    tr = net.node_trajectories
    cols = []
    for i in range(K):
        mu = np.asarray(tr[i]["expected_mean"])
        pi = np.asarray(tr[i]["expected_precision"])
        surprise = 0.5 * (np.log(2 * np.pi) - np.log(pi) + pi * (u[:, i] - mu) ** 2)
        vpe = np.abs(np.asarray(tr[i]["temp"]["value_prediction_error"]))
        volpe = np.asarray(tr[K + i]["temp"]["volatility_prediction_error"])
        lvl3 = np.asarray(tr[2 * K + i]["mean"])
        cols += [surprise, vpe, volpe, lvl3]
    f = np.nan_to_num(np.stack(cols, 1), nan=0.0, posinf=50.0, neginf=-50.0)
    old[f"hgf_{SRC}"] = np.clip(f, -50, 50).astype(np.float16)
    np.savez(dst, **old)
    print(ep, len(u), flush=True)
