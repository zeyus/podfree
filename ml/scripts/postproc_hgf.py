"""Binary HGF in place of hysteresis post-processing.

Three steps, in two environments, run from ml/:

1. ``dump <ckpt> <name>`` (ml env, ``uv run python scripts/postproc_hgf.py ...``): the
   checkpoint's per-step class probabilities, labels, label origin and frame energy for
   every val and test episode -> ``data/preds/<name>/<split>.npz``.
2. ``filter <name>`` (pyhgf env, ``../../pyhgf/.venv/bin/python -I scripts/...``): a
   binary HGF (binary state <- logit belief <- volatility) over p(ad) as a soft
   observation, run forwards and backwards over each episode, for a grid of tonic
   volatilities -> ``data/preds/<name>/hgf_<split>.npz``.
3. ``score <name>`` (ml env): recall against false skips for hysteresis on the raw p(ad)
   and on each filtered version, plus a plain moving average as the control.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

PREDS = Path("data/preds")
SPLITS = ("val", "test")
# (level-2 tonic volatility, level-3 tonic volatility or None for a 2-level HGF). With
# a volatility parent the filter learns that p(ad) is volatile (level 3 climbs even under
# a constant input) and ends up tracking it within a few steps; 2 levels keep it smooth.
GRID = [(w2, None) for w2 in (-8.0, -6.0, -4.0, -2.0)] + [
    (w2, w3) for w2 in (-6.0, -4.0) for w3 in (-10.0, -6.0)
]


def dump(ckpt: str, name: str) -> None:
    import torch

    from podfree_ml import dataset as D
    from podfree_ml import evaluate as E
    from podfree_ml import postprocess as pp
    from podfree_ml.model import load_checkpoint

    device = "cuda" if torch.cuda.is_available() else "cpu"
    model, _ = load_checkpoint(ckpt, map_location=device)
    model.to(device).eval()
    fps = model.cfg.frontend.frames_per_step
    out = PREDS / name
    out.mkdir(parents=True, exist_ok=True)
    for split in SPLITS:
        rec: dict[str, np.ndarray] = {}
        eps = D.load_episodes(split, model.cfg.frontend)
        for ep in eps:
            mel, lab = D.align(np.asarray(ep.mel()), ep.labels, fps)
            probs = E.predict(model, mel, device)
            n = min(len(lab), len(probs))
            i = ep.episode_id
            rec[f"probs/{i}"] = probs[:n].astype(np.float32)
            rec[f"labels/{i}"] = lab[:n]
            if ep.origin is not None:
                rec[f"origin/{i}"] = ep.origin[:n]
            rec[f"energy/{i}"] = pp.frame_energy(mel).astype(np.float16)
        np.savez(out / f"{split}.npz", **rec)
        print(split, len(eps), "episodes", flush=True)


def _episodes(f) -> list[str]:
    return sorted(k.split("/", 1)[1] for k in f.files if k.startswith("probs/"))


def build_network(w2: float, w3: float | None):
    from pyhgf.model import Network

    net = Network()
    net.add_nodes(kind="binary-state")  # 0: ad / not ad, observed softly as p(ad)
    net.add_nodes(value_children=0, tonic_volatility=w2)  # 1: logit belief
    if w3 is not None:
        net.add_nodes(volatility_children=1, tonic_volatility=w3)  # 2: its volatility
    return net


def run_hgf(net, p: np.ndarray, pad_to: int) -> np.ndarray:
    """Posterior p(ad) after each step (causal), as sigmoid of the logit belief."""
    T = len(p)
    u = np.full(pad_to, 0.5, np.float32)
    u[:T] = p
    net.input_data(input_data=u[:, None])
    mu = np.asarray(net.node_trajectories[1]["mean"])[:T]
    return 1.0 / (1.0 + np.exp(-mu))


def filter_all(name: str) -> None:
    import time

    for split in SPLITS:
        f = np.load(PREDS / name / f"{split}.npz")
        ids = _episodes(f)
        p_ad = {i: 1.0 - f[f"probs/{i}"][:, 0] for i in ids}
        pad_to = -(-max(len(p) for p in p_ad.values()) // 1000) * 1000
        rec = {}
        t0 = time.time()
        for w2, w3 in GRID:
            net = build_network(w2, w3)
            for i in ids:
                p = np.clip(p_ad[i], 1e-4, 1 - 1e-4)
                fwd = run_hgf(net, p, pad_to)
                bwd = run_hgf(net, p[::-1].copy(), pad_to)[::-1]
                rec[f"{w2}_{w3}/{i}/fwd"] = fwd.astype(np.float32)
                rec[f"{w2}_{w3}/{i}/bwd"] = bwd.astype(np.float32)
            print(split, w2, w3, f"{time.time() - t0:.0f} s", flush=True)
        np.savez(PREDS / name / f"hgf_{split}.npz", **rec)


def _with_p_ad(probs: np.ndarray, p_ad: np.ndarray) -> np.ndarray:
    """Probabilities with p(ad) replaced; the ad classes keep their relative shares."""
    ads = probs[:, 1:]
    share = ads / np.clip(ads.sum(1, keepdims=True), 1e-8, None)
    return np.concatenate([(1 - p_ad)[:, None], p_ad[:, None] * share], 1)


def _moving_average(p: np.ndarray, k: int) -> np.ndarray:
    if k <= 1:
        return p
    pad = np.pad(p, (k // 2, k - 1 - k // 2), mode="edge")
    return np.convolve(pad, np.ones(k) / k, mode="valid")


HI = (0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.85, 0.9, 0.95, 0.98, 0.99)


def _curve(f, ids, variant) -> list[tuple[float, float, float, float]]:
    """(hi, ad recall, sb recall, false s/h) for each start threshold."""
    from podfree_ml import evaluate as E
    from podfree_ml import postprocess as pp

    out = []
    data = []
    for i in ids:
        probs = f[f"probs/{i}"]
        p = variant(i, 1.0 - probs[:, 0])
        origin = f[f"origin/{i}"] if f"origin/{i}" in f.files else None
        data.append((_with_p_ad(probs, p), f[f"labels/{i}"], origin, f[f"energy/{i}"]))
    for hi in HI:
        cfg = pp.PostConfig(hi=hi, lo=min(pp.PostConfig().lo, hi - 0.1))
        c = E.Counts()
        for probs, lab, origin, energy in data:
            segs = pp.segments(probs, 0.5, cfg, energy.astype(np.float32))
            c += E.score(lab, probs, segs, 0.5, origin)
        s = c.summary()
        out.append((hi, s["ad_recall"], s["sb_recall"], s["false_skip_s_per_h"]))
    return out


def _false_at(curve, recall: float) -> float:
    """False s/h at a given recall, interpolated along the curve (nan if out of range)."""
    pts = sorted((r, fs) for _, r, _, fs in curve)
    rs, fss = zip(*pts, strict=True)
    if not rs[0] <= recall <= rs[-1]:
        return float("nan")
    return float(np.interp(recall, rs, fss))


def _recall_at(curve, target: float = 10.0) -> float:
    return max((r for _, r, _, fs in curve if fs <= target), default=0.0)


def score(name: str) -> None:
    for split in SPLITS:
        f = np.load(PREDS / name / f"{split}.npz")
        ids = _episodes(f)
        h = (
            np.load(PREDS / name / f"hgf_{split}.npz")
            if (PREDS / name / f"hgf_{split}.npz").exists()
            else None
        )
        variants = {"raw": lambda i, p: p}
        for k in (3, 5, 9, 17):
            variants[f"mavg{k}"] = lambda i, p, k=k: _moving_average(p, k)
        if h is not None:
            for w2, w3 in GRID:
                key = f"{w2}_{w3}"
                variants[f"hgf{key} fwd"] = lambda i, p, key=key, h=h: h[f"{key}/{i}/fwd"]
                variants[f"hgf{key} f+b"] = lambda i, p, key=key, h=h: (
                    0.5 * (h[f"{key}/{i}/fwd"] + h[f"{key}/{i}/bwd"])
                )
        curves = {v: _curve(f, ids, fn) for v, fn in variants.items()}
        base = curves["raw"]
        recalls = [r for _, r, _, _ in base]
        print(f"== {split}: false s/h at raw's recall levels; recall at <= 10 s/h")
        print(f"{'':20s}" + "".join(f"{r:8.3f}" for r in recalls[::2]) + "   r@10")
        for v, c in curves.items():
            row = "".join(f"{_false_at(c, r):8.1f}" for r in recalls[::2])
            print(f"{v:20s}{row}   {_recall_at(c):.3f}")


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "dump":
        dump(sys.argv[2], sys.argv[3])
    elif cmd == "filter":
        filter_all(sys.argv[2])
    elif cmd == "score":
        score(sys.argv[2])
    else:
        raise SystemExit(__doc__)
