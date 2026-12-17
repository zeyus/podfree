"""Episodes, random crops and mel-domain augmentation for training."""

from __future__ import annotations

import random
from dataclasses import dataclass, field, replace
from pathlib import Path

import numpy as np
import polars as pl
import torch
from torch.utils.data import Dataset

from . import labels as L
from . import paths
from .features import FrontendConfig, feature_path

# A checkpoint's confident false skips on train (``mine-negatives``), for hard-negative crops.
HARD_NEGATIVES_PQ = paths.DATA / "hard_negatives.parquet"

IGNORE = -100

# Where an ad step's label came from, for recall per label source.
ORIGIN_NONE, ORIGIN_SB, ORIGIN_DAI = 0, 1, 2


@dataclass
class Episode:
    """One audio file with labels. ``episode_id`` is the videoID for clean audio
    (the labelled edit), or ``<videoID>~a`` / ``~b`` for
    the two DAI-diffed variants of a feed episode."""

    episode_id: str
    video_id: str
    channel_id: str
    duration: float
    labels: np.ndarray  # (N,) int64 class per 0.5 s step
    ad_spans: list[tuple[int, int]]  # step ranges of ad segments, for ad-biased cropping
    # (N,) int8 per step: ORIGIN_SB (SponsorBlock, host-read), ORIGIN_DAI (inserted,
    # from the two-download diff) or ORIGIN_NONE (content). None = all SponsorBlock.
    origin: np.ndarray | None = None
    # step ranges of content a model wrongly skipped (hard negatives), for cropping
    hard_spans: list[tuple[int, int]] = field(default_factory=list)
    # step ranges SponsorBlock marks as intro or preview: content that sounds like an ad
    confuser_spans: list[tuple[int, int]] = field(default_factory=list)
    # features stored elsewhere than ``feature_path(episode_id)`` (``load_extra``)
    mel_file: Path | None = None

    def confuser_mask(self) -> np.ndarray:
        """(N,) bool: content steps inside a confuser span."""
        m = np.zeros(self.n_steps, dtype=bool)
        for a, b in self.confuser_spans:
            m[a:b] = True
        return m & (self.labels == 0)

    @property
    def n_steps(self) -> int:
        return len(self.labels)

    def mel(self, mmap: bool = True) -> np.ndarray:
        path = self.mel_file or feature_path(self.episode_id)
        return np.load(path, mmap_mode="r" if mmap else None)


def ignore_boundaries(lab: np.ndarray, radius: int) -> np.ndarray:
    """Mask steps within ``radius`` of a class change. SponsorBlock boundaries are
    only accurate to about a second, so penalising those steps teaches noise."""
    out = lab.copy()
    if radius <= 0 or len(lab) < 2:
        return out
    change = np.flatnonzero(lab[1:] != lab[:-1]) + 1
    for c in change:
        out[max(0, c - radius) : c + radius] = IGNORE
    return out


def load_episodes(
    split: str | None,
    cfg: FrontendConfig = FrontendConfig(),
    require_features: bool = True,
    hard_negatives: Path | None = None,
    confusers: bool = False,
) -> list[Episode]:
    """``hard_negatives``: a ``mine-negatives`` parquet; its spans go to ``hard_spans``.
    ``confusers``: SponsorBlock intro/preview spans go to ``confuser_spans`` (clean
    episodes only: DAI variants have their own timeline)."""
    from .dai import DAI_LABELS_PQ

    sp = pl.read_parquet(paths.SPLITS_PQ)
    if "episode_id" not in sp.columns:  # splits written before DAI support
        sp = sp.with_columns(pl.col("videoID").alias("episode_id"))
    if split is not None:
        sp = sp.filter(pl.col("split") == split)
    # SponsorBlock segments (labelled timeline) for clean episodes, keyed by videoID ...
    segs = pl.read_parquet(paths.LABELS_PQ).filter(pl.col("videoID").is_in(sp["videoID"]))
    by_vid: dict[str, list[tuple[int, float, float]]] = {}
    for r in segs.iter_rows(named=True):
        by_vid.setdefault(r["videoID"], []).append((r["cls"], r["seg_start"], r["seg_end"]))
    # ... and per-file labels (DAI diff + mapped SponsorBlock) for DAI variants.
    by_eid: dict[str, list[tuple[int, float, float]]] = {}
    dai_eid: dict[str, list[tuple[int, float, float]]] = {}
    if DAI_LABELS_PQ.exists():
        for r in pl.read_parquet(DAI_LABELS_PQ).iter_rows(named=True):
            seg = (r["cls"], r["seg_start"], r["seg_end"])
            by_eid.setdefault(r["episode_id"], []).append(seg)
            if r.get("origin") == "dai":
                dai_eid.setdefault(r["episode_id"], []).append(seg)
    hard: dict[str, list[tuple[int, int]]] = {}
    if hard_negatives is not None:
        for eid, a, b in pl.read_parquet(
            hard_negatives, columns=["episode_id", "start", "end"]
        ).iter_rows():
            hard.setdefault(eid, []).append((a, b))
    conf: dict[str, list[tuple[float, float]]] = {}
    if confusers:
        clean = sp.filter(pl.col("episode_id") == pl.col("videoID"))
        conf = L.confuser_segments(dict(zip(clean["videoID"], clean["duration"])))
    eps = []
    for r in sp.iter_rows(named=True):
        eid, vid = r["episode_id"], r["videoID"]
        if require_features and not feature_path(eid).exists():
            continue
        segments = by_eid[eid] if eid != vid else by_vid.get(vid, [])
        lab = L.rasterize(segments, r["duration"], cfg.step_seconds)
        ad = lab > 0
        dai = L.rasterize(dai_eid.get(eid, []), r["duration"], cfg.step_seconds) > 0
        origin = np.where(ad, np.where(dai, ORIGIN_DAI, ORIGIN_SB), ORIGIN_NONE).astype(np.int8)
        edges = np.flatnonzero(np.diff(np.r_[0, ad.astype(np.int8), 0]))
        spans = list(zip(edges[::2].tolist(), edges[1::2].tolist()))
        step = cfg.step_seconds
        cspans = [(int(a / step), int(np.ceil(b / step))) for a, b in conf.get(eid, [])]
        eps.append(
            Episode(
                eid,
                vid,
                r["channelID"],
                r["duration"],
                lab,
                spans,
                origin,
                hard.get(eid, []),
                cspans,
            )
        )
    return eps


EXTRA_DIR = paths.DATA / "extra"


def load_extra(split: str) -> list[Episode]:
    """Shows outside the SponsorBlock pool (Danish, Spanish; ``scripts/extra_feeds.py
    build``): per-step labels from inserted ads, listening and the copies' diff, IGNORE
    where unknown."""
    pq = EXTRA_DIR / "episodes.parquet"
    if not pq.exists():
        raise SystemExit("no extra episodes: run scripts/extra_feeds.py build first")
    eps = []
    for r in pl.read_parquet(pq).filter(pl.col("split") == split).iter_rows(named=True):
        z = np.load(EXTRA_DIR / "steps" / f"{r['id']}.npz")
        lab, origin = z["labels"], z["origin"]
        ad = lab == 1
        edges = np.flatnonzero(np.diff(np.r_[0, ad.astype(np.int8), 0]))
        eps.append(
            Episode(
                f"x:{r['id']}",
                f"x:{r['id']}",
                f"x:{r['show']}",
                r["duration"],
                lab,
                list(zip(edges[::2].tolist(), edges[1::2].tolist())),
                origin,
                mel_file=EXTRA_DIR / "features" / f"{r['id']}.npy",
            )
        )
    return eps


def dai_only(episodes: list[Episode]) -> list[Episode]:
    """Inserted ads only: SponsorBlock (host-read) steps become ``IGNORE``, so they count
    as neither ad nor content, in training and in ``evaluate.score``."""
    out = []
    for e in episodes:
        lab = e.labels.copy()
        sb = (lab > 0) if e.origin is None else (e.origin == ORIGIN_SB)
        lab[sb] = IGNORE
        edges = np.flatnonzero(np.diff(np.r_[0, (lab > 0).astype(np.int8), 0]))
        spans = list(zip(edges[::2].tolist(), edges[1::2].tolist()))
        out.append(replace(e, labels=lab, ad_spans=spans))
    return out


def ignore_spans(episodes: list[Episode], path: Path) -> tuple[list[Episode], int]:
    """Content steps inside the parquet's ``(episode_id, start, end)`` step spans become
    ``IGNORE``: stretches a second source (e.g. the transcripts' text) calls ads but
    SponsorBlock left unlabelled, so they teach neither class. Ad steps stay ads.
    Returns the episodes and the number of steps changed."""
    by_eid: dict[str, list[tuple[int, int]]] = {}
    for eid, a, b in pl.read_parquet(path, columns=["episode_id", "start", "end"]).iter_rows():
        by_eid.setdefault(eid, []).append((a, b))
    out, n = [], 0
    for e in episodes:
        if e.episode_id not in by_eid:
            out.append(e)
            continue
        lab = e.labels.copy()
        for a, b in by_eid[e.episode_id]:
            seg = lab[a:b]
            n += int((seg == 0).sum())
            seg[seg == 0] = IGNORE
        out.append(replace(e, labels=lab))
    return out, n


def align(mel: np.ndarray, lab: np.ndarray, fps: int) -> tuple[np.ndarray, np.ndarray]:
    """Trim/pad so ``len(mel) == len(lab) * fps``. The audio is within 1.5 s of the
    labelled duration, so this only touches the last few steps."""
    n = min(len(lab), len(mel) // fps)
    return mel[: n * fps], lab[:n]


class CropDataset(Dataset):
    """Random crops of ``max_steps`` steps; ``collate`` then trims each batch to a
    random length in ``[min_steps, max_steps]``.

    With probability ``hard_bias`` a crop is placed around a random hard negative
    (content a model wrongly skipped, e.g. talk over a music bed), drawn uniformly over
    all of them. Otherwise, with probability ``ad_bias`` it is placed around a random ad
    segment, so batches aren't dominated by content (ads are about 5% of the audio).
    """

    def __init__(
        self,
        episodes: list[Episode],
        min_steps: int,
        max_steps: int,
        length: int,
        ad_bias: float = 0.6,
        boundary_ignore: int = 2,
        hard_bias: float = 0.0,
        cfg: FrontendConfig = FrontendConfig(),
    ):
        self.eps = episodes
        # Sample episodes proportionally to length (i.e. uniformly over audio time).
        self.cum_weights = np.cumsum([e.n_steps for e in episodes]).tolist()
        self.min_steps, self.max_steps = min_steps, max_steps
        self.length = length
        self.ad_bias = ad_bias
        self.hard = [(i, a, b) for i, e in enumerate(episodes) for a, b in e.hard_spans]
        self.hard_bias = hard_bias if self.hard else 0.0
        self.boundary_ignore = boundary_ignore
        self.fps = cfg.frames_per_step
        self.step_seconds = cfg.step_seconds

    def __len__(self) -> int:
        return self.length

    def __getitem__(self, _i: int):
        # A fresh OS-seeded RNG per item: forked DataLoader workers would otherwise
        # share numpy's global seed and return identical crops.
        rng = random.Random()
        hard = rng.random() < self.hard_bias
        if hard:
            i, ha, hb = rng.choice(self.hard)
            ep = self.eps[i]
        else:
            ep = rng.choices(self.eps, cum_weights=self.cum_weights)[0]
        n, L_ = ep.n_steps, self.max_steps
        if n <= L_:
            start = 0
        elif hard:
            # any window that holds the whole span (or, if longer, starts inside it)
            lo, hi = max(0, hb - L_), min(ha, n - L_)
            start = rng.randint(lo, max(lo, hi))
        elif ep.ad_spans and rng.random() < self.ad_bias:
            a, _ = rng.choice(ep.ad_spans)
            # any window that contains the ad's start (some contexts include the whole ad)
            lo, hi = max(0, a - L_ + 1), min(a, n - L_)
            start = rng.randint(lo, max(lo, hi))
        else:
            start = rng.randint(0, n - L_)
        end = min(n, start + L_)
        mel = np.asarray(ep.mel()[start * self.fps : end * self.fps], dtype=np.float32)
        lab = ignore_boundaries(ep.labels, self.boundary_ignore)[start:end]
        mel, lab = align(mel, lab, self.fps)
        return torch.from_numpy(mel.T.copy()), torch.from_numpy(lab)

    def collate(self, batch):
        # Whole-minute lengths only: a few distinct tensor shapes keep GPU kernel
        # selection (MIOpen/cuDNN) and the caching allocator effective.
        per_min = round(60 / self.step_seconds)
        lo, hi = -(-self.min_steps // per_min), self.max_steps // per_min
        steps = random.randint(lo, hi) * per_min if hi >= lo else self.max_steps
        steps = min(steps, max(len(lab) for _, lab in batch))
        fps = self.fps
        n_mels = batch[0][0].shape[0]
        mels = torch.zeros(len(batch), n_mels, steps * fps)
        labs = torch.full((len(batch), steps), IGNORE, dtype=torch.long)
        mask = torch.zeros(len(batch), steps, dtype=torch.bool)
        for i, (m, lab) in enumerate(batch):
            k = min(steps, len(lab))
            # random offset when the crop is longer than this batch's length
            off = random.randint(0, len(lab) - k) if len(lab) > k else 0
            mels[i, :, : k * fps] = m[:, off * fps : (off + k) * fps]
            labs[i, :k] = lab[off : off + k]
            mask[i, :k] = True
        return mels, labs, mask


@torch.no_grad()
def augment(mel: torch.Tensor, mask: torch.Tensor, p: float = 0.8) -> torch.Tensor:
    """Augment log-mel ``(B, F, T)`` in place: gain, spectral tilt/EQ, SpecAugment.

    Gain and EQ are additive in the log domain. Each is constant per example, like
    a different mic or mastering chain, so the model can't use loudness alone.
    """
    B, F, T = mel.shape
    dev = mel.device
    on = (torch.rand(B, 1, 1, device=dev) < p).float()
    gain = torch.empty(B, 1, 1, device=dev).uniform_(-1.5, 1.5)  # about +-6.5 dB
    x = torch.linspace(-1, 1, F, device=dev)[None, :, None]
    tilt = torch.empty(B, 1, 1, device=dev).uniform_(-0.6, 0.6) * x
    bump = torch.empty(B, 1, 1, device=dev).uniform_(-0.4, 0.4) * torch.cos(torch.pi * x)
    mel += on * (gain + tilt + bump)
    floor = mel.amin(dim=(1, 2), keepdim=True)
    for b in range(B):
        if random.random() < p:
            for _ in range(2):  # frequency masks
                w = random.randint(0, 8)
                f0 = random.randint(0, F - w)
                mel[b, f0 : f0 + w] = floor[b]
            for _ in range(max(1, T // 3000)):  # about 1 time mask per minute
                w = random.randint(0, 50)  # up to 1 s
                t0 = random.randint(0, max(0, T - w))
                mel[b, :, t0 : t0 + w] = floor[b]
    return mel


def norm_stats(episodes: list[Episode], n_frames: int = 400_000) -> tuple[np.ndarray, np.ndarray]:
    """Per-bin mean/std from random frames of the training episodes."""
    per = max(1, n_frames // max(1, len(episodes)))
    chunks = []
    for ep in episodes:
        m = ep.mel()
        idx = np.sort(np.random.choice(len(m), size=min(per, len(m)), replace=False))
        chunks.append(np.asarray(m[idx], dtype=np.float32))
    allf = np.concatenate(chunks)
    return allf.mean(0), allf.std(0) + 1e-5
