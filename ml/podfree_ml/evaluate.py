"""Full-episode inference and the metrics that decide whether the model is good enough.

Product metrics, after post-processing:
* ``ad_recall``: share of labelled ad time that would be skipped;
* ``sponsor_recall``: the same for paid sponsor reads only;
* ``sb_recall`` / ``dai_recall``: ad recall split by where the label came from:
  SponsorBlock (mostly host-read) or the DAI diff (inserted, produced spots).
  These are different problems, so a single number hides which one fails;
* ``false_skip_s_per_h``: seconds of real content wrongly skipped per hour of
  audio. Target is under 10 s/h; this matters more than recall;
* ``boundary_mae``: mean start/end error (s) of detected segments matched to labels.
Plus the raw per-step F1 for ads (argmax, no post-processing).

Ads are sponsor reads and inserted ads (label 1). Self-promo (label 2: Patreon, tours,
"like and subscribe") is the listener's choice, not an ad (2026-12-15): its steps count
as neither ad nor content, and ``promo_recall`` reports how much of it is skipped.

Labels are imperfect. SponsorBlock users don't always mark every ad, so some
"false skips" are really unlabelled ads. Treat ``false_skip_s_per_h`` as an upper bound.
"""

from __future__ import annotations

import json
import math
from dataclasses import dataclass, fields
from pathlib import Path
from typing import Self

import numpy as np
import torch

from . import postprocess as pp
from .dataset import IGNORE, ORIGIN_DAI, ORIGIN_SB, Episode, align, dai_only, load_episodes
from .labels import SELFPROMO
from .model import AdDetector, Encoder, load_checkpoint, pad_to_window

SWEEP_HI = (0.5, 0.6, 0.7, 0.8, 0.9, 0.95)
FALSE_SKIP_TARGET = 10.0  # s/h


@torch.no_grad()
def embed_mel_chunked(
    encoder: Encoder,
    mel: np.ndarray,
    device,
    fps: int = 25,
    chunk_steps: int = 1200,
    ctx: int = 4,
    window: int = 1,
) -> torch.Tensor:
    """Encode a ``(T, F)`` log-mel matrix in chunks -> ``(emb, N)``.

    This is the reference for on-device streaming: chunks are aligned to steps,
    with ``ctx`` steps of context on each side that are discarded afterwards. The
    CNN encoder's receptive field is under 2 steps, so the result matches a single
    full pass (tested). A windowed encoder (the student, ``window`` > 1) uses no
    context: chunks start at multiples of ``window`` and the last one is padded
    with silence to a whole window.
    """
    if window > 1:
        assert ctx == 0 and chunk_steps % window == 0, "windowed encoders need aligned chunks"
    n = len(mel) // fps
    out = []
    for a in range(0, n, chunk_steps):
        b = min(n, a + chunk_steps)
        lo, hi = max(0, a - ctx), min(n, b + ctx)
        x = torch.from_numpy(np.asarray(mel[lo * fps : hi * fps], dtype=np.float32).T.copy())
        x = x[None].to(device)
        if window > 1:
            x = pad_to_window(x, window * fps)
        e = encoder(x)[0]
        out.append(e[:, a - lo : a - lo + (b - a)])
    return torch.cat(out, dim=1)


def embed_episode(model: AdDetector, mel: np.ndarray, device, chunk_steps: int = 1200):
    """``embed_mel_chunked`` with the model's own streaming contract."""
    c = model.cfg
    return embed_mel_chunked(
        model.encoder,
        mel,
        device,
        c.frontend.frames_per_step,
        chunk_steps,
        c.context_steps,
        c.window_steps,
    )


@torch.no_grad()
def predict(model: AdDetector, mel: np.ndarray, device) -> np.ndarray:
    """``(T, F)`` log-mel -> ``(N, C)`` class probabilities for a whole episode."""
    emb = embed_episode(model, mel, device)
    logits = model.seq(emb[None])[0]
    return torch.softmax(logits.float(), dim=0).T.cpu().numpy()


@dataclass
class Counts:
    seconds: float = 0.0
    ad: float = 0.0
    ad_hit: float = 0.0
    sponsor: float = 0.0
    sponsor_hit: float = 0.0
    sb: float = 0.0
    sb_hit: float = 0.0
    dai: float = 0.0
    dai_hit: float = 0.0
    content_skipped: float = 0.0
    promo: float = 0.0
    promo_hit: float = 0.0
    raw_tp: int = 0
    raw_fp: int = 0
    raw_fn: int = 0
    boundary_err: float = 0.0
    boundary_n: int = 0
    true_segments: int = 0
    pred_segments: int = 0

    def __iadd__(self, o: Counts) -> Self:
        for f in fields(self):
            setattr(self, f.name, getattr(self, f.name) + getattr(o, f.name))
        return self

    def summary(self) -> dict:
        def div(a, b):
            return float(a / b) if b else float("nan")

        p = div(self.raw_tp, self.raw_tp + self.raw_fp)
        r = div(self.raw_tp, self.raw_tp + self.raw_fn)
        return {
            "hours": self.seconds / 3600,
            "ad_recall": div(self.ad_hit, self.ad),
            "sponsor_recall": div(self.sponsor_hit, self.sponsor),
            "sb_recall": div(self.sb_hit, self.sb),
            "dai_recall": div(self.dai_hit, self.dai),
            "sb_hours": self.sb / 3600,
            "dai_hours": self.dai / 3600,
            "promo_recall": div(self.promo_hit, self.promo),
            "promo_hours": self.promo / 3600,
            "false_skip_s_per_h": div(self.content_skipped, self.seconds / 3600),
            "boundary_mae": div(self.boundary_err, self.boundary_n),
            "raw_f1": float("nan") if math.isnan(p) or math.isnan(r) else div(2 * p * r, p + r),
            "true_segments": self.true_segments,
            "pred_segments": self.pred_segments,
        }


def _spans(mask: np.ndarray) -> list[tuple[int, int]]:
    e = np.flatnonzero(np.diff(np.r_[0, mask.astype(np.int8), 0]))
    return list(zip(e[::2].tolist(), e[1::2].tolist()))


def score(
    labels: np.ndarray,
    probs: np.ndarray,
    segs: list[pp.Segment],
    step: float,
    origin: np.ndarray | None = None,
) -> Counts:
    """``origin``: per-step label source (``dataset.ORIGIN_*``); None = all SponsorBlock."""
    n = min(len(labels), len(probs))
    y, probs = labels[:n], probs[:n]
    if origin is None:
        origin = np.where(y > 0, ORIGIN_SB, 0)
    origin = origin[:n]
    pred = np.zeros(n, dtype=bool)
    for s in segs:
        pred[round(s.start / step) : round(s.end / step)] = True
    promo = y == SELFPROMO  # the listener's choice: neither ad nor content
    ad = (y > 0) & ~promo
    known = (y != IGNORE) & ~promo  # ignored steps (e.g. host-read ads under dai_only) too
    raw = probs.argmax(1) > 0
    c = Counts(
        seconds=known.sum() * step,
        ad=ad.sum() * step,
        ad_hit=(ad & pred).sum() * step,
        sponsor=(y == 1).sum() * step,
        sponsor_hit=((y == 1) & pred).sum() * step,
        sb=(ad & (origin == ORIGIN_SB)).sum() * step,
        sb_hit=(ad & (origin == ORIGIN_SB) & pred).sum() * step,
        dai=(ad & (origin == ORIGIN_DAI)).sum() * step,
        dai_hit=(ad & (origin == ORIGIN_DAI) & pred).sum() * step,
        content_skipped=(~ad & known & pred).sum() * step,
        promo=promo.sum() * step,
        promo_hit=(promo & pred).sum() * step,
        raw_tp=int((raw & ad).sum()),
        raw_fp=int((raw & ~ad & known).sum()),
        raw_fn=int((~raw & ad).sum()),
    )
    true_spans = _spans(ad)
    c.true_segments, c.pred_segments = len(true_spans), len(segs)
    for a, b in true_spans:
        ov = [s for s in segs if s.start < b * step and s.end > a * step]
        if ov:
            c.boundary_err += abs(ov[0].start - a * step) + abs(ov[-1].end - b * step)
            c.boundary_n += 2
    return c


def evaluate_episodes(
    model: AdDetector,
    episodes: list[Episode],
    device,
    post: pp.PostConfig = pp.PostConfig(),
    sweep: tuple[float, ...] = SWEEP_HI,
) -> dict:
    """Metrics at ``post`` plus a sweep over the start threshold ``hi``."""
    model.eval()
    step = model.cfg.frontend.step_seconds
    fps = model.cfg.frontend.frames_per_step
    totals = {hi: Counts() for hi in sweep}
    main = Counts()
    for ep in episodes:
        mel, lab = align(np.asarray(ep.mel()), ep.labels, fps)
        probs = predict(model, mel, device)
        energy = pp.frame_energy(mel)
        main += score(lab, probs, pp.segments(probs, step, post, energy), step, ep.origin)
        for hi in sweep:
            cfg = pp.PostConfig(**{**post.to_dict(), "hi": hi, "lo": min(post.lo, hi - 0.1)})
            totals[hi] += score(lab, probs, pp.segments(probs, step, cfg, energy), step, ep.origin)
    out = main.summary()
    out["sweep"] = {hi: c.summary() for hi, c in totals.items()}
    ok = [s for s in out["sweep"].values() if s["false_skip_s_per_h"] <= FALSE_SKIP_TARGET]
    # The model-selection objective: best recall that meets the false-skip target.
    out["recall_at_target"] = max((s["ad_recall"] for s in ok), default=0.0)
    return out


def format_report(name: str, m: dict) -> str:
    lines = [
        f"== {name}: {m['hours']:.1f} h, {m['true_segments']} labelled ad segments",
        (
            f"   ad recall {m['ad_recall']:.3f} | sponsor recall {m['sponsor_recall']:.3f} | "
            f"false skip {m['false_skip_s_per_h']:.1f} s/h | "
            f"boundary MAE {m['boundary_mae']:.2f} s | raw F1 {m['raw_f1']:.3f}"
        ),
        (
            f"   by label source: SponsorBlock {m['sb_recall']:.3f} ({m['sb_hours']:.2f} h) | "
            f"DAI {m['dai_recall']:.3f} ({m['dai_hours']:.2f} h) | "
            f"self-promo (not scored as ads) {m['promo_recall']:.3f} ({m['promo_hours']:.2f} h)"
        ),
        f"   recall at <= {FALSE_SKIP_TARGET:.0f} s/h false skip: {m['recall_at_target']:.3f}",
        "   sweep  hi   recall  sponsor  sb     dai    false_s/h",
    ]
    for hi, s in m["sweep"].items():
        lines.append(
            f"         {hi:.2f}  {s['ad_recall']:.3f}   {s['sponsor_recall']:.3f}    "
            f"{s['sb_recall']:.3f}  {s['dai_recall']:.3f}  {s['false_skip_s_per_h']:.1f}"
        )
    return "\n".join(lines)


def run(
    ckpt: Path,
    splits: list[str],
    device: str | None = None,
    out: Path | None = None,
    target: str = "all",
) -> None:
    """``target`` "dai": score inserted ads only (host-read ads ignored), for models
    trained with ``train --target dai``."""
    device = device or ("cuda" if torch.cuda.is_available() else "cpu")
    model, _ = load_checkpoint(ckpt, map_location=device)
    model.to(device).eval()
    results = {}
    for split in splits:
        eps = load_episodes(split, model.cfg.frontend)
        if target == "dai":
            eps = dai_only(eps)
        results[split] = evaluate_episodes(model, eps, device)
        print(format_report(split, results[split]))
    if out:
        out.write_text(json.dumps(results, indent=2, default=str))


@dataclass
class FalseSpan:
    """A span the model skips that the labels call content."""

    episode_id: str
    start: int  # steps
    end: int
    p_ad: float  # mean model probability of any ad class over the span
    overrun: bool  # touches a labelled ad (vs. standalone)


@torch.no_grad()
def false_spans(
    model: AdDetector, episodes: list[Episode], device, hi: float = 0.9, min_s: float = 5.0
) -> list[FalseSpan]:
    """Confident false skips: post-processed detections at start threshold ``hi``, at
    least ``min_s`` long, over labelled content."""
    model.eval()
    step = model.cfg.frontend.step_seconds
    fps = model.cfg.frontend.frames_per_step
    post = pp.PostConfig(hi=hi, lo=min(pp.PostConfig().lo, hi - 0.1))
    out = []
    for ep in episodes:
        mel, lab = align(np.asarray(ep.mel()), ep.labels, fps)
        probs = predict(model, mel, device)
        n = min(len(lab), len(probs))
        pred = np.zeros(n, dtype=bool)
        for seg in pp.segments(probs, step, post, pp.frame_energy(mel)):
            pred[round(seg.start / step) : round(seg.end / step)] = True
        for a, b in _spans(pred & (lab[:n] == 0)):
            if (b - a) * step < min_s:
                continue
            overrun = bool((a > 0 and lab[a - 1] > 0) or (b < n and lab[b] > 0))
            p_ad = float(probs[a:b, 1:].sum(1).mean())
            out.append(FalseSpan(ep.episode_id, a, b, p_ad, overrun))
    return out


def mine_negatives(ckpt: Path, device: str | None = None, hi: float = 0.9, min_s: float = 5.0):
    """Hard negatives for training: a checkpoint's confident false skips on the train
    split -> ``hard_negatives.parquet`` (episode_id, start, end in steps, p_ad, overrun).

    A listening check (``model-e2e1``) found 32 of 34 such spans on val/test really were
    content (music beds, media clips, level changes), so the labels can be trusted here."""
    import polars as pl

    from .dataset import HARD_NEGATIVES_PQ as out_path

    device = device or ("cuda" if torch.cuda.is_available() else "cpu")
    model, _ = load_checkpoint(ckpt, map_location=device)
    model.to(device)
    eps = load_episodes("train", model.cfg.frontend)
    spans = false_spans(model, eps, device, hi, min_s)
    df = pl.DataFrame(
        [vars(s) for s in spans],
        schema={
            "episode_id": pl.String,
            "start": pl.Int64,
            "end": pl.Int64,
            "p_ad": pl.Float64,
            "overrun": pl.Boolean,
        },
    )
    df.write_parquet(out_path)
    step = model.cfg.frontend.step_seconds
    secs = float((df["end"] - df["start"]).sum() * step) if df.height else 0.0
    hours = sum(e.n_steps for e in eps) * step / 3600
    print(
        f"{df.height} hard negatives in {df['episode_id'].n_unique()} of {len(eps)} train "
        f"episodes: {secs / 60:.1f} min ({secs / hours:.0f} s/h), "
        f"{int(df['overrun'].sum())} overruns -> {out_path}"
    )
