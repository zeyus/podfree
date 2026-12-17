"""Linear probes on per-step features: whisper-tiny vs e2e-1 encoder (vs both).

Usage: probe_fit.py [kind ...]   default: ours whisper ours+whisper
A kind joins feature keys with '+'. Keys: ours, whisper (data/probe), and stem, b1, b2,
b3 (data/probe_layers, from probe_layers.py); pos (position in the episode);
hgf_ours, hgf_whisper (data/probe_hgf, from hgf_features.py); student_<run>
(data/probe_student, from distill.py embed).
"""

import glob
import sys
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F

torch.set_num_threads(4)
SCALES = (1, 11, 61)  # steps: 0.5 s, 5.5 s, 30.5 s
LAYER_KEYS = ("stem", "b1", "b2", "b3")


def feats(x: np.ndarray) -> torch.Tensor:
    x = torch.from_numpy(x.astype(np.float32))
    x = x - x.mean(0, keepdim=True)  # relative to this episode
    t = x.T[None]
    out = [F.avg_pool1d(t, k, 1, k // 2, count_include_pad=False)[0].T for k in SCALES]
    return torch.cat(out, 1)


def position(n: int) -> torch.Tensor:
    """One-hot bins of minutes from the start, minutes to the end and relative position."""
    t = np.arange(n) / 120.0  # minutes
    edges = np.array([1.0, 3.0, 10.0])
    cols = [np.eye(4)[np.searchsorted(edges, t, "right")]]
    cols.append(np.eye(4)[np.searchsorted(edges, t[::-1].copy(), "right")])
    cols.append(np.eye(10)[np.minimum((10 * np.arange(n)) // n, 9)])
    return torch.from_numpy(np.concatenate(cols, 1).astype(np.float32))


def extra_dir(key: str) -> str | None:
    if key in LAYER_KEYS:
        return "data/probe_layers"
    if key.startswith("hgf_"):
        return "data/probe_hgf"
    if key.startswith("student_"):
        return "data/probe_student"
    return None


def load(kind: str):
    data = {"train": [], "val": []}
    for p in sorted(glob.glob("data/probe/*.npz")):
        f = np.load(p)
        keys = kind.split("+")
        src = {}
        for k in keys:
            d = extra_dir(k)
            if d is not None:
                lp = Path(d) / Path(p).name
                src[k] = np.load(lp) if lp.exists() else None
        if any(v is None for v in src.values()):
            continue
        parts = [position(len(f["lab"])) if k == "pos" else feats(src.get(k, f)[k]) for k in keys]
        data[str(f["split"])].append(
            (
                torch.cat(parts, 1),
                torch.from_numpy(f["lab"]),
                torch.from_numpy(f["origin"]),
                torch.from_numpy(f["probs"].astype(np.float32)),
            )
        )
    return data


def auc(pos: np.ndarray, neg: np.ndarray) -> float:
    s = np.r_[pos, neg]
    r = s.argsort().argsort() + 1.0
    return float((r[: len(pos)].sum() - len(pos) * (len(pos) + 1) / 2) / (len(pos) * len(neg)))


def recall_at(pos, neg, fpr):
    thr = np.quantile(neg, 1 - fpr)
    return float((pos > thr).mean())


def report(name, score, lab, origin):
    ad, content = lab > 0, lab == 0
    sb, dai = ad & (origin == 1), ad & (origin == 2)
    neg = score[content]
    out = f"{name:22s}"
    for nm, m in (("host-read", sb), ("inserted", dai)):
        out += (
            f" | {nm}: AUC {auc(score[m], neg):.3f} "
            f"rec@1% {recall_at(score[m], neg, 0.01):.3f} "
            f"rec@3% {recall_at(score[m], neg, 0.03):.3f}"
        )
    print(out)


def fit(data, seed=0):
    X = torch.cat([d[0] for d in data["train"]])
    y = torch.cat([d[1] for d in data["train"]]) > 0
    g = torch.Generator().manual_seed(seed)
    neg = torch.nonzero(~y)[:, 0]
    neg = neg[torch.randperm(len(neg), generator=g)[:300_000]]
    idx = torch.cat([torch.nonzero(y)[:, 0], neg])
    X, y = X[idx], y[idx].float()
    mu, sd = X.mean(0), X.std(0) + 1e-5
    X = (X - mu) / sd
    w_pos = (y == 0).sum() / (y == 1).sum()
    lin = torch.nn.Linear(X.shape[1], 1)
    opt = torch.optim.LBFGS(
        lin.parameters(), max_iter=100, history_size=20, line_search_fn="strong_wolfe"
    )

    def closure():
        opt.zero_grad()
        loss = F.binary_cross_entropy_with_logits(lin(X)[:, 0], y, pos_weight=w_pos)
        loss = loss + 1e-3 * lin.weight.pow(2).sum()
        loss.backward()
        return loss

    opt.step(closure)
    return lambda Z: lin((Z - mu) / sd)[:, 0].detach().numpy()


ref = None
for kind in sys.argv[1:] or ("ours", "whisper", "ours+whisper"):
    data = load(kind)
    ntr = sum(len(d[1]) for d in data["train"]) / 7200
    nva = sum(len(d[1]) for d in data["val"]) / 7200
    # Recomputed per kind: a kind with layer keys covers only episodes in probe_layers.
    lab = torch.cat([d[1] for d in data["val"]]).numpy()
    origin = torch.cat([d[2] for d in data["val"]]).numpy()
    if ref is None:
        p = torch.cat([d[3] for d in data["val"]]).numpy()
        print(
            f"train {len(data['train'])} eps {ntr:.0f} h, val {len(data['val'])} eps "
            f"{nva:.0f} h; val host-read {((lab > 0) & (origin == 1)).sum() / 7200:.2f} h, "
            f"inserted {((lab > 0) & (origin == 2)).sum() / 7200:.2f} h"
        )
        report("e2e-1 model (ref)", 1 - p[:, 0], lab, origin)
        ref = True
    f = fit(data)
    score = np.concatenate([f(d[0]) for d in data["val"]])
    report(f"probe: {kind}", score, lab, origin)
