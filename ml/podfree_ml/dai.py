"""Label dynamically inserted ads (DAI) by diffing two downloads of one episode.

Podcast hosts stitch ads into the audio at request time, often targeted by
region and time, so two downloads of the same enclosure (hours apart)
usually carry different ads in the same slots. Aligning
the two files gives:

* **shared runs**: audio present in both, the episode itself;
* **gaps**: audio present in only one file, the inserted ads. These labels are
  exact and need no annotation.

Joining the shared runs reconstructs the episode without inserted ads. If its
length matches SponsorBlock's ``videoDuration``, the episode is the same
edit, and SponsorBlock's host-read labels are mapped through the alignment onto
both files. Each file then carries complete labels: inserted ads from the diff,
host-read ads from SponsorBlock. If the two downloads carried the *same* ads, the
joined runs come out too long, the check fails, and nothing is mislabelled.

Steps (see ``run_fetch`` and ``run_align``):
* ``dai-fetch``: download variant ``b`` for every DAI candidate that has only ``a``.
  ``download`` keeps ``a`` when an enclosure is longer than the
  labelled edit. Running this later gives more varied ads;
* ``dai-align``: align ``a`` and ``b`` and write labelled episodes.
"""

from __future__ import annotations

import json
import shutil
import time
from dataclasses import dataclass
from itertools import pairwise
from pathlib import Path

import numpy as np
import polars as pl
import torch
import torch.nn.functional as F
from tqdm import tqdm

from . import audio, paths
from .features import FrontendConfig, LogMel, logmel_long
from .labels import SPONSOR

DAI_DIR = paths.DATA / "dai"
DAI_LOG = DAI_DIR / "align.jsonl"
DAI_LABELS_PQ = paths.DATA / "dai_labels.parquet"  # episode_id, videoID, cls, start, end, origin
# episode_id, videoID, duration, method ("diff", or "adlib": see adlib.py)
DAI_EPISODES_PQ = paths.DATA / "dai_episodes.parquet"

FINE_FPS = 50  # log-mel frame rate
POOL = 5  # coarse fingerprint: 10 fps
WIN = 30  # coarse frames per anchor window (3 s)
HOP = 10  # coarse frames between anchor windows (1 s)
MIN_SCORE = 0.9  # mean per-frame cosine similarity for an anchor
MIN_MARGIN = 0.05  # best match must beat the runner-up (elsewhere) by this much
MIN_RUN_ANCHORS = 3
FUZZ = 2.0  # s; gaps shorter than this are alignment/codec fuzz, not inserted audio
DURATION_TOL = 2.0  # s; joined shared audio vs SponsorBlock videoDuration


@dataclass
class Run:
    """Audio shared by both files: A ``[a0, a1)`` equals B ``[a0 + off, a1 + off)`` (seconds)."""

    a0: float
    a1: float
    off: float

    @property
    def b0(self) -> float:
        return self.a0 + self.off

    @property
    def b1(self) -> float:
        return self.a1 + self.off


# ---------------------------------------------------------------------------
# alignment
# ---------------------------------------------------------------------------


def _unit_frames(x: torch.Tensor) -> torch.Tensor:
    """Per-frame mean-removed, L2-normalised features ``(T, F)``: insensitive to gain."""
    x = x - x.mean(dim=1, keepdim=True)
    return x / x.norm(dim=1, keepdim=True).clamp_min(1e-6)


def _cmn(mel: np.ndarray, device) -> torch.Tensor:
    m = torch.from_numpy(np.asarray(mel, dtype=np.float32)).to(device)
    # Remove the file's long-term average spectrum first. Otherwise the shared
    # spectral shape (voice, mic, mastering) makes unrelated frames look similar.
    return m - m.mean(dim=0, keepdim=True)


def _coarse(m: torch.Tensor, phase: int = 0) -> torch.Tensor:
    """Pool fine frames ``[phase + POOL * j, phase + POOL * (j + 1))`` into coarse frame ``j``."""
    n = (len(m) - phase) // POOL * POOL
    return _unit_frames(m[phase : phase + n].reshape(-1, POOL, m.shape[1]).mean(dim=1))


def fingerprints(mel: np.ndarray, device) -> tuple[torch.Tensor, torch.Tensor]:
    """``(T, F)`` log-mel -> (fine ``(T, F)``, coarse ``(T / POOL, F)``) unit features."""
    m = _cmn(mel, device)
    return _unit_frames(m), _coarse(m)


def coarse_phases(mel: np.ndarray, device) -> list[torch.Tensor]:
    """Coarse fingerprints starting at each fine frame of the first coarse frame.

    Ad servers splice at codec-frame boundaries (MP3: 26.1 ms), so audio shared by
    two downloads is usually shifted by a fraction of a coarse frame (100 ms). One
    of these phases always lines up within half a fine frame (10 ms)."""
    m = _cmn(mel, device)
    return [_coarse(m, p) for p in range(POOL)]


@torch.no_grad()
def find_anchors(
    ca: torch.Tensor, cb: torch.Tensor | list[torch.Tensor], batch: int = 256
) -> np.ndarray:
    """Match each window of A against all of B. Returns ``(k, 3)`` rows of
    ``(a_frame, b_frame, score)`` (coarse frames) for confident, unique matches.

    ``cb`` may be the list from :func:`coarse_phases`; each window then uses the
    phase that matches best, and ``b_frame`` is fractional (in steps of 1 / POOL)."""
    phases = cb if isinstance(cb, list) else [cb]
    if len(ca) < WIN or min(len(c) for c in phases) < WIN:
        return np.zeros((0, 3))
    starts = torch.arange(0, len(ca) - WIN + 1, HOP, device=ca.device)
    idx = starts[:, None] + torch.arange(WIN, device=ca.device)[None]
    kernels = ca[idx].transpose(1, 2)  # (K, F, WIN)
    rows = []
    for i in range(0, len(kernels), batch):
        k = kernels[i : i + batch]
        per_phase = []  # (best, pos, second) per phase
        for target in phases:
            sim = F.conv1d(target.T[None], k)[0] / WIN  # (k, Nb - WIN + 1)
            best, pos = sim.max(dim=1)
            # runner-up outside +-WIN of the best (repeated jingles, intro music)
            cols = torch.arange(sim.shape[1], device=sim.device)[None]
            far = (cols - pos[:, None]).abs() > WIN
            second = torch.where(far, sim, torch.full_like(sim, -1.0)).max(dim=1).values
            per_phase.append((best, pos, second))
        best = torch.stack([b for b, _, _ in per_phase])  # (P, k)
        phase = best.argmax(dim=0)
        cols = torch.arange(best.shape[1], device=best.device)
        top = best[phase, cols]
        pos = torch.stack([p for _, p, _ in per_phase])[phase, cols]
        second = torch.stack([s for _, _, s in per_phase])[phase, cols]
        ok = (top >= MIN_SCORE) & (top - second >= MIN_MARGIN)
        for j in torch.nonzero(ok).flatten().tolist():
            b = int(pos[j]) + int(phase[j]) / POOL
            rows.append((int(starts[i + j]), b, float(top[j])))
    return np.array(rows, dtype=np.float64).reshape(-1, 3)


def runs_from_anchors(anchors: np.ndarray) -> list[Run]:
    """Group anchors into runs of constant offset, keeping A and B in order."""
    runs: list[list[float]] = []  # [first_a, last_a, off, count] in coarse frames
    for a, b, _ in sorted(anchors.tolist()):
        off = b - a
        if runs and abs(off - runs[-1][2]) <= 1 and a - runs[-1][1] <= 2 * HOP:
            runs[-1][1] = a
            runs[-1][3] += 1
        else:
            runs.append([a, a, off, 1])
    kept = [r for r in runs if r[3] >= MIN_RUN_ANCHORS]
    # Both files keep the episode in order: drop runs whose B position goes backwards.
    out: list[Run] = []
    for a0, a_last, off, _ in kept:
        r = Run(a0 / 10, (a_last + WIN) / 10, off / 10)
        if out and r.b0 < out[-1].b1 - FUZZ:
            continue
        out.append(r)
    return out


MAX_DIP = 25  # fine frames (0.5 s): shorter disagreements inside shared audio are bridged


def _close_gaps(good: np.ndarray, max_gap: int) -> np.ndarray:
    """Set runs of False no longer than ``max_gap`` that lie between True values to True."""
    good = good.copy()
    idx = np.flatnonzero(good)
    for x, y in pairwise(idx):
        if 1 < y - x <= max_gap + 1:
            good[x + 1 : y] = True
    return good


@torch.no_grad()
def refine(runs: list[Run], fa: torch.Tensor, fb: torch.Tensor, thr: float = 0.8) -> list[Run]:
    """Move each run's edges to 20 ms precision. Within one window of the coarse
    edge, keep the frames where A and B (at the run's exact offset) agree."""
    out = []
    pad = WIN * POOL  # fine frames of slack around the coarse edges
    for r in runs:
        # exact offset in fine frames: best of +-POOL around the coarse offset
        a0, a1 = round(r.a0 * FINE_FPS), round(r.a1 * FINE_FPS)
        core = slice(a0 + pad, max(a0 + pad + 1, a1 - pad))
        best_off, best = round(r.off * FINE_FPS), -1.0
        for d in range(-POOL, POOL + 1):
            off = round(r.off * FINE_FPS) + d
            a_idx = torch.arange(core.start, core.stop, device=fa.device)
            a_idx = a_idx[(a_idx + off >= 0) & (a_idx + off < len(fb)) & (a_idx < len(fa))]
            if len(a_idx) == 0:
                continue
            s = (fa[a_idx] * fb[a_idx + off]).sum(1).mean().item()
            if s > best:
                best, best_off = s, off
        lo, hi = max(0, a0 - pad, -best_off), min(len(fa), a1 + pad, len(fb) - best_off)
        if hi <= lo:
            continue
        t = torch.arange(lo, hi, device=fa.device)
        sim = (fa[t] * fb[t + best_off]).sum(1)
        sim = F.avg_pool1d(sim[None, None], 5, 1, 2)[0, 0]  # smooth over 0.1 s
        good = (sim > thr).cpu().numpy()
        # Real downloads are re-encoded: quiet passages dip below `thr` for a moment.
        # Bridge short dips, and trust the run's interior (covered by anchors); only
        # the edges are refined.
        good = _close_gaps(good, MAX_DIP)
        core_lo, core_hi = max(0, a0 + pad - lo), min(len(good), a1 - pad - lo)
        good[core_lo:core_hi] = True
        mid = min(len(good) - 1, max(0, (a0 + a1) // 2 - lo))
        if not good[mid]:
            out.append(r)
            continue
        s = e = mid
        while s > 0 and good[s - 1]:
            s -= 1
        while e < len(good) - 1 and good[e + 1]:
            e += 1
        out.append(Run((lo + s) / FINE_FPS, (lo + e + 1) / FINE_FPS, best_off / FINE_FPS))
    return out


@torch.no_grad()
def bridge_gaps(runs: list[Run], fa: torch.Tensor, fb: torch.Tensor, thr: float = 0.8) -> list[Run]:
    """Join neighbouring runs with the same offset when the audio between them also
    matches at that offset. Repeated jingles and intro music have no *unique*
    anchor, so they leave holes that are shared content, not inserted ads."""
    out: list[Run] = []
    for r in runs:
        if out and abs(r.off - out[-1].off) < 0.1 and r.a0 > out[-1].a1:
            p = out[-1]
            off = round(p.off * FINE_FPS)
            t = torch.arange(round(p.a1 * FINE_FPS), round(r.a0 * FINE_FPS), device=fa.device)
            t = t[(t < len(fa)) & (t + off >= 0) & (t + off < len(fb))]
            if len(t) and (fa[t] * fb[t + off]).sum(1).mean().item() > thr:
                out[-1] = Run(p.a0, r.a1, p.off)
                continue
        out.append(r)
    return out


def merge_fuzz(runs: list[Run]) -> list[Run]:
    """Join neighbouring runs separated by less than ``FUZZ`` in both files."""
    out: list[Run] = []
    for r in runs:
        if out:
            p = out[-1]
            ga, gb = r.a0 - p.a1, r.b0 - p.b1
            if ga < FUZZ and gb < FUZZ and abs(r.off - p.off) < FUZZ:
                out[-1] = Run(p.a0, max(p.a1, r.a1), p.off)
                continue
        out.append(r)
    return out


@dataclass
class Alignment:
    runs: list[Run]
    dur_a: float
    dur_b: float

    @property
    def shared(self) -> float:
        return sum(r.a1 - r.a0 for r in self.runs)

    def inserted(self, which: str) -> list[tuple[float, float]]:
        """Intervals of file ``which`` ('a' or 'b') not shared with the other file."""
        dur = self.dur_a if which == "a" else self.dur_b
        spans = [(r.a0, r.a1) if which == "a" else (r.b0, r.b1) for r in self.runs]
        out, t = [], 0.0
        for s, e in spans + [(dur, dur)]:
            if s - t >= FUZZ:
                out.append((t, s))
            t = max(t, e)
        return out

    def to_file_time(self, which: str, tau: float) -> float:
        """Map a time on the joined shared timeline to the same moment in file a or b."""
        c = 0.0
        for r in self.runs:
            n = r.a1 - r.a0
            if tau <= c + n:
                return (r.a0 if which == "a" else r.b0) + (tau - c)
            c += n
        last = self.runs[-1]
        return last.a1 if which == "a" else last.b1


def align_mels(mel_a: np.ndarray, mel_b: np.ndarray, device="cpu") -> Alignment:
    fa, ca = fingerprints(mel_a, device)
    fb, _ = fingerprints(mel_b, device)
    runs = runs_from_anchors(find_anchors(ca, coarse_phases(mel_b, device)))
    runs = merge_fuzz(bridge_gaps(refine(runs, fa, fb), fa, fb))
    return Alignment(runs, len(mel_a) / FINE_FPS, len(mel_b) / FINE_FPS)


def labels_for(
    al: Alignment, which: str, sb_segments: list[tuple[int, float, float]]
) -> list[tuple[int, float, float, str]]:
    """``(cls, start, end, origin)`` for file ``which``: inserted ads from the diff
    plus SponsorBlock segments mapped from the shared (labelled) timeline."""
    out = [(SPONSOR, s, e, "dai") for s, e in al.inserted(which)]
    for cls, s, e in sb_segments:
        out.append((cls, al.to_file_time(which, s), al.to_file_time(which, e), "sb"))
    return sorted(out, key=lambda x: x[1])


# ---------------------------------------------------------------------------
# pipeline steps
# ---------------------------------------------------------------------------


def _candidates() -> dict[str, dict]:
    """DAI candidates from the download log: videoID -> latest record."""
    from .download import load_log

    return {k: v for k, v in load_log().items() if v["status"] == "dai_candidate"}


def run_fetch(limit: int | None = None) -> None:
    """Download variant ``b`` for candidates that only have ``a``."""
    from .rss import download_enclosure

    todo = [(k, v) for k, v in _candidates().items() if not (DAI_DIR / k / "b.opus").exists()]
    todo = todo[:limit]
    print(f"{len(todo):,} candidates need a second download")
    for vid, rec in tqdm(todo, unit="ep"):
        tmp = DAI_DIR / vid / "b.download"
        try:
            download_enclosure(rec["url"], tmp)
            audio.transcode(tmp, DAI_DIR / vid / "b.opus")
        except Exception as e:  # noqa: BLE001  retry on the next run
            tqdm.write(f"{vid}: {type(e).__name__}: {e}")
        finally:
            tmp.unlink(missing_ok=True)


def _log(rec: dict) -> None:
    DAI_DIR.mkdir(parents=True, exist_ok=True)
    with DAI_LOG.open("a") as f:
        f.write(json.dumps({**rec, "t": time.time()}) + "\n")


def run_align(device: str | None = None) -> None:
    """Align every candidate with two variants and write labelled episodes."""
    import duckdb

    device = device or ("cuda" if torch.cuda.is_available() else "cpu")
    frontend = LogMel(FrontendConfig()).to(device)
    con = duckdb.connect()
    label_rows, episode_rows = [], []
    stats: dict[str, int] = {}
    for vid, rec in tqdm(sorted(_candidates().items()), unit="ep"):
        pa, pb = DAI_DIR / vid / "a.opus", DAI_DIR / vid / "b.opus"
        if not (pa.exists() and pb.exists()):
            continue
        mel_a = logmel_long(audio.load(pa), frontend, device)
        mel_b = logmel_long(audio.load(pb), frontend, device)
        al = align_mels(mel_a, mel_b, device)
        expected = rec["expected"]
        status = "ok"
        if not al.runs:
            status = "no_alignment"
        elif abs(al.shared - expected) > DURATION_TOL:
            # same ads in both downloads (no diff), or a different edit than the labelled one
            status = "no_variation" if al.shared > expected else "shared_too_short"
        stats[status] = stats.get(status, 0) + 1
        _log(
            {
                "videoID": vid,
                "status": status,
                "shared": al.shared,
                "expected": expected,
                "dur_a": al.dur_a,
                "dur_b": al.dur_b,
                "inserted_a": al.inserted("a"),
                "inserted_b": al.inserted("b"),
            }
        )
        if status != "ok":
            if status == "no_variation":
                pb.unlink()  # identical ads: fetch b again later (other time/region)
            continue
        sb = con.execute(
            f"SELECT cls, seg_start, seg_end FROM '{paths.LABELS_PQ}' WHERE videoID = ?", [vid]
        ).fetchall()
        for which, src in (("a", pa), ("b", pb)):
            eid = f"{vid}~{which}"
            shutil.copy2(src, paths.AUDIO_DIR / f"{eid}.opus")
            dur = al.dur_a if which == "a" else al.dur_b
            episode_rows.append(
                {"episode_id": eid, "videoID": vid, "duration": dur, "method": "diff"}
            )
            for cls, s, e, origin in labels_for(al, which, sb):
                label_rows.append(
                    {
                        "episode_id": eid,
                        "videoID": vid,
                        "cls": cls,
                        "seg_start": s,
                        "seg_end": e,
                        "origin": origin,
                    }
                )
    _write_merged(DAI_EPISODES_PQ, episode_rows, "episode_id")
    _write_merged(DAI_LABELS_PQ, label_rows, "episode_id")
    print("dai-align:", stats)


def _write_merged(path: Path, rows: list[dict], key: str) -> None:
    """Replace the rows for these keys in ``path`` (or create it)."""
    if not rows:
        return
    new = pl.DataFrame(rows)
    if path.exists():
        old = pl.read_parquet(path)
        new = pl.concat([old.filter(~pl.col(key).is_in(new[key].unique())), new], how="diagonal")
    new.write_parquet(path)
