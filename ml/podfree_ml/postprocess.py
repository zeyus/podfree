"""Turn per-step class probabilities into skip segments.

This is the reference implementation; the Rust core ports it line for line, and
golden-file tests keep them in sync. The thresholds favour precision, because
skipping real content annoys listeners far more than an occasional missed ad.
"""

from __future__ import annotations

from dataclasses import asdict, dataclass, replace

import numpy as np


@dataclass(frozen=True)
class PostConfig:
    hi: float = 0.7  # a segment starts where P(ad) > hi ...
    lo: float = 0.4  # ... and extends while P(ad) > lo (hysteresis)
    merge_gap: float = 3.0  # s; join segments separated by less than this
    min_len: float = 8.0  # s; drop shorter segments (real ad reads are longer)
    snap: float = 2.0  # s; move boundaries to the quietest frame within +-snap
    # Share of P(self-promo) (class 2) that counts towards P(skip): 1 skips self-promo
    # like an ad, 0 never. Self-promo is the listener's choice, not an ad; 0.5 also keeps
    # the class from pulling plug-like content (intros, "coming up") over the threshold
    # (2026-12-15).
    promo_weight: float = 0.5
    # "Maybe an ad": stretches that would start above ask_hi (but never pass hi) are
    # offered to the listener as questions in the app, not skipped; their answers are
    # training labels. 0 (or >= hi): none. At hi 0.95 on the verified English val/test
    # (2026-12-16, `student-conf5/last.pt`), 0.7 asks ~0.6 times an hour, a third ads.
    ask_hi: float = 0.7

    def to_dict(self) -> dict:
        return asdict(self)


@dataclass
class Segment:
    cls: int
    start: float
    end: float
    score: float


def _runs(mask: np.ndarray) -> list[tuple[int, int]]:
    edges = np.flatnonzero(np.diff(np.r_[0, mask.astype(np.int8), 0]))
    return list(zip(edges[::2].tolist(), edges[1::2].tolist()))


def segments(
    probs: np.ndarray,
    step: float = 0.5,
    cfg: PostConfig = PostConfig(),
    energy: np.ndarray | None = None,
    frame: float = 0.02,
) -> list[Segment]:
    """``probs``: ``(N, C)`` softmax output with class 0 = content, 1 = sponsor
    (host-read or inserted), 2 = self-promo. P(skip) = 1 - P(content) - (1 -
    ``promo_weight``) * P(self-promo), so ``promo_weight`` = 1 is ``1 - P(content)``.

    ``energy``: optional per-frame log energy (``frame`` seconds per value) used
    to snap boundaries into pauses.
    """
    p_ad = 1.0 - probs[:, 0]
    if probs.shape[1] > 2 and cfg.promo_weight != 1.0:
        p_ad = p_ad - np.float32(1.0 - cfg.promo_weight) * probs[:, 2]
    # Hysteresis: keep runs above `lo` that contain at least one step above `hi`.
    runs = [(a, b) for a, b in _runs(p_ad > cfg.lo) if (p_ad[a:b] > cfg.hi).any()]
    # Merge close runs.
    gap = round(cfg.merge_gap / step)
    merged: list[list[int]] = []
    for a, b in runs:
        if merged and a - merged[-1][1] < gap:
            merged[-1][1] = b
        else:
            merged.append([a, b])
    out = []
    for a, b in merged:
        if (b - a) * step < cfg.min_len:
            continue
        cls = 1 + int(np.argmax(probs[a:b, 1:].mean(0)))
        start, end = a * step, b * step
        if energy is not None and cfg.snap > 0:
            start, end = _snap(start, energy, frame, cfg.snap), _snap(end, energy, frame, cfg.snap)
        out.append(Segment(cls, start, end, float(p_ad[a:b].mean())))
    return out


def questions(
    probs: np.ndarray,
    step: float = 0.5,
    cfg: PostConfig = PostConfig(),
    energy: np.ndarray | None = None,
    frame: float = 0.02,
) -> list[Segment]:
    """The "maybe an ad" stretches: ``segments`` at start threshold ``cfg.ask_hi`` (``lo``
    capped at ``ask_hi - 0.1``) that overlap none of the skip segments."""
    if not 0 < cfg.ask_hi < cfg.hi:
        return []
    skips = segments(probs, step, cfg, energy, frame)
    ask = replace(cfg, hi=cfg.ask_hi, lo=min(cfg.lo, cfg.ask_hi - 0.1))
    return [
        q
        for q in segments(probs, step, ask, energy, frame)
        if not any(q.start < s.end and s.start < q.end for s in skips)
    ]


def _snap(t: float, energy: np.ndarray, frame: float, radius: float) -> float:
    c = round(t / frame)
    r = round(radius / frame)
    lo, hi = max(0, c - r), min(len(energy), c + r + 1)
    if hi <= lo:
        return t
    # Prefer the quietest frame; among near-ties (0.5 nats), the one closest to t.
    win = energy[lo:hi]
    cand = np.flatnonzero(win <= win.min() + 0.5) + lo
    return float(cand[np.argmin(np.abs(cand - c))] * frame)


def frame_energy(mel: np.ndarray) -> np.ndarray:
    """Log energy per frame from a ``(T, n_mels)`` log-mel matrix."""
    m = np.asarray(mel, dtype=np.float32)
    mx = m.max(1, keepdims=True)
    return (mx + np.log(np.exp(m - mx).sum(1, keepdims=True)))[:, 0]
