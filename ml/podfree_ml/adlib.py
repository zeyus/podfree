"""Ad fingerprint library: find inserted ads again wherever they recur.

Multinational campaigns run the same spot across regions and shows. Every ad
the DAI diff found (``dai_labels.parquet``, origin ``dai``) is fingerprinted, and
every download is searched for it (``adlib-search``). A hit is an inserted ad, so:

* a DAI candidate can be labelled without a second download that differs
  (``adlib-label``). This covers pairs rejected as ``no_variation`` because both
  downloads carried the same ads, and candidates with only one download. If
  removing the hits leaves exactly the labelled duration (``dai.DURATION_TOL``),
  the rest is the episode and SponsorBlock's labels map onto it, as in the diff.
  If an inserted ad isn't in the library, the check fails and nothing is labelled;
* the hand-labelled test set gets candidate ads in shows outside the training data.

Fingerprints are the time differences of the log-mel spectrum, pooled to 10 fps.
A fixed EQ, gain or a show's long-term spectrum cancels out, so one spot matches
across shows and encoders, while unrelated audio scores near zero. The library
is cut into overlapping windows (``WIN_S``, hop ``HOP_S``). Window hits at the same
offset chain into a match, so one ad inside a multi-ad break is found on its own.

Shows reuse their own intro and outro music, and networks insert their own
promos. A hit only counts as an ad (``trusted``) when it is in a different show,
or more than ``EDGE_S`` from both ends of the episode.
"""

from __future__ import annotations

import time
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import polars as pl
import torch
import torch.nn.functional as F
from tqdm import tqdm

from . import audio, paths
from .dai import (
    DAI_DIR,
    DAI_EPISODES_PQ,
    DAI_LABELS_PQ,
    DURATION_TOL,
    FUZZ,
    Alignment,
    Run,
    _write_merged,
    labels_for,
)
from .features import FrontendConfig, LogMel, feature_path, logmel_long

ADLIB_MATCHES_PQ = paths.DATA / "adlib_matches.parquet"
ADLIB_LOG = DAI_DIR / "adlib_label.jsonl"

FPS = 50  # log-mel frames per second
POOL = 5  # -> 10 fps fingerprints
WIN_S = 6.0  # library window length
HOP_S = 2.0  # library window hop
MIN_SIM = 0.55  # mean per-frame cosine of a window hit (unrelated audio: about 0)
MIN_WINDOWS = 3  # chained window hits for a match (about 10 s of identical audio)
OFFSET_TOL = 0.3  # s; window hits within this offset belong to the same match
EXTEND_SIM = 0.4  # per-frame similarity (smoothed) while a match's edges are extended
EXTEND_GAP = 5  # frames (0.5 s) of low similarity an edge may cross: a pause inside the ad
EDGE_S = 60.0  # same-show hits this close to either end may be the show's own music


# ---------------------------------------------------------------------------
# fingerprints
# ---------------------------------------------------------------------------


def fingerprint(mel: torch.Tensor, phase: int = 0) -> torch.Tensor:
    """``(T, F)`` log-mel at 50 fps -> ``(T / POOL - 1, F)`` unit delta frames.

    Frame ``j`` describes the change from pooled frame ``j`` to ``j + 1``, that is
    fine frames ``[phase + POOL * j, phase + POOL * (j + 2))``."""
    m = mel[phase:].float()
    n = len(m) // POOL * POOL
    c = m[:n].reshape(-1, POOL, m.shape[1]).mean(dim=1)
    d = c[1:] - c[:-1]
    d = d - d.mean(dim=1, keepdim=True)
    return d / d.norm(dim=1, keepdim=True).clamp_min(1e-6)


def fingerprint_phases(mel: torch.Tensor) -> list[torch.Tensor]:
    """Fingerprints at every fine-frame phase of a pooled frame. Splices and
    encoder delays shift audio by fractions of 100 ms; one phase lines up within
    10 ms."""
    return [fingerprint(mel, p) for p in range(POOL)]


@dataclass
class Library:
    """Windows of known inserted ads. ``kernels``: ``(K, F, W)`` unit delta frames.
    Per window: source episode, its videoID and channel, and its start in the
    source file (``t0``), plus the bounds of the ad segment it was cut from."""

    kernels: torch.Tensor
    src_eid: list[str]
    src_vid: list[str]
    src_channel: list[str]
    t0: np.ndarray
    seg_start: np.ndarray
    seg_end: np.ndarray

    def __len__(self) -> int:
        return len(self.src_eid)


class MelSource:
    """Log-mel for any audio file: the saved feature if there is one, else computed."""

    def __init__(self, device: str):
        self.device = device
        self.frontend = LogMel(FrontendConfig()).to(device)

    def __call__(self, eid: str, path: Path) -> torch.Tensor:
        fp = feature_path(eid)
        if fp.exists() and path.parent == paths.AUDIO_DIR:
            mel = np.load(fp)
        else:
            mel = logmel_long(audio.load(path), self.frontend, self.device)
        return torch.from_numpy(np.asarray(mel, dtype=np.float32)).to(self.device)


def build_library(
    segments: pl.DataFrame, mels: MelSource, channels: dict[str, str], device: str
) -> Library:
    """``segments``: rows of ``episode_id, videoID, seg_start, seg_end`` (inserted ads)."""
    win = round(WIN_S * FPS / POOL)
    hop = round(HOP_S * FPS / POOL)
    kernels, meta = [], []
    for eid, rows in segments.group_by("episode_id", maintain_order=True):
        eid = eid[0]
        path = paths.AUDIO_DIR / f"{eid}.opus"
        if not path.exists():
            continue
        fp = fingerprint(mels(eid, path))
        for r in rows.iter_rows(named=True):
            a = round(r["seg_start"] * FPS / POOL)
            b = min(len(fp), round(r["seg_end"] * FPS / POOL) - 1)
            for s in range(a, b - win + 1, hop):
                kernels.append(fp[s : s + win].T)
                vid = r["videoID"]
                meta.append(
                    (eid, vid, channels.get(vid, ""), s * POOL / FPS, r["seg_start"], r["seg_end"])
                )
    if not kernels:
        raise SystemExit("no DAI ad segments with audio; run dai-align first")
    cols = list(zip(*meta))
    return Library(
        torch.stack(kernels).to(device),
        list(cols[0]),
        list(cols[1]),
        list(cols[2]),
        np.array(cols[3]),
        np.array(cols[4]),
        np.array(cols[5]),
    )


# ---------------------------------------------------------------------------
# search
# ---------------------------------------------------------------------------


#: GPU memory for one batch of similarity curves (bytes): long episodes get
#: smaller batches instead of running out of memory.
SIM_BUDGET = 1 << 30


@torch.no_grad()
def window_hits(
    lib: Library, phases: list[torch.Tensor], exclude: np.ndarray, batch: int = 512
) -> np.ndarray:
    """``(h, 3)`` rows of ``(window, target time s, score)``: every local maximum
    of a window's similarity above ``MIN_SIM``. ``exclude``: ``(K,)`` bool, windows
    not to search (cut from the same video as the target)."""
    win = lib.kernels.shape[2]
    n = min(len(t) for t in phases) - win + 1
    rows = []
    if n <= 0:
        return np.zeros((0, 3))
    # About three (k, n) float tensors live at once (curve, best, best phase).
    batch = max(8, min(batch, SIM_BUDGET // (3 * 4 * n)))
    for i in range(0, len(lib), batch):
        k = lib.kernels[i : i + batch]
        # Best phase per window and position, a phase at a time (stacking all
        # phases first needs P times the memory).
        best = best_phase = None
        for p, t in enumerate(phases):
            sim = F.conv1d(t.T[None], k)[0, :, :n] / win  # (k, n)
            if best is None:
                best, best_phase = sim, torch.zeros_like(sim, dtype=torch.int8)
            else:
                better = sim > best
                best = torch.where(better, sim, best)
                best_phase[better] = p
            del sim
        # local maxima within +-half a window, above the threshold
        peak = F.max_pool1d(best[None], win + 1, 1, win // 2)[0][:, :n]
        ok = (best >= MIN_SIM) & (best >= peak)
        for w, pos in torch.nonzero(ok).tolist():
            if exclude[i + w]:
                continue
            t = (pos * POOL + int(best_phase[w, pos])) / FPS  # type: ignore[index]
            rows.append((i + w, t, float(best[w, pos])))
    return np.array(rows, dtype=np.float64).reshape(-1, 3)


@dataclass
class Match:
    start: float  # target file, s
    end: float
    src_eid: str
    src_start: float  # source file, s
    score: float
    n_windows: int
    seg: tuple[float, float]  # the source ad segment (source file, s)


def chain(lib: Library, hits: np.ndarray) -> list[Match]:
    """Group window hits by source segment and offset; keep chains of at least
    ``MIN_WINDOWS`` windows."""
    win_s = lib.kernels.shape[2] * POOL / FPS
    groups: list[list] = []  # [src_eid, segment, offset, [(t, t0, score)]]
    for w, t, s in sorted(hits.tolist(), key=lambda h: (lib.src_eid[int(h[0])], h[1])):
        w = int(w)
        off = t - lib.t0[w]
        seg = (float(lib.seg_start[w]), float(lib.seg_end[w]))
        for g in groups:
            if g[0] == lib.src_eid[w] and g[1] == seg and abs(g[2] - off) < OFFSET_TOL:
                g[3].append((t, lib.t0[w], s))
                break
        else:
            groups.append([lib.src_eid[w], seg, off, [(t, lib.t0[w], s)]])
    out = []
    for src, seg, off, hs in groups:
        # count distinct windows (a window can peak twice within its own length)
        n = len({round(t0, 1) for _, t0, _ in hs})
        if n < MIN_WINDOWS:
            continue
        start = min(t for t, _, _ in hs)
        end = max(t for t, _, _ in hs) + win_s
        score = float(np.mean([s for *_, s in hs]))
        out.append(Match(start, end, src, start - off, score, n, seg))
    return sorted(out, key=lambda m: m.start)


def _grow(good: np.ndarray, i: int, step: int) -> int:
    """Walk from ``i`` in direction ``step`` over good frames, bridging gaps of up to
    ``EXTEND_GAP`` frames that good frames follow; return the last good frame."""
    last, gap = i, 0
    j = i + step
    while 0 <= j < len(good):
        if good[j]:
            last, gap = j, 0
        else:
            gap += 1
            if gap > EXTEND_GAP:
                break
        j += step
    return last


@torch.no_grad()
def extend(m: Match, fp_t: torch.Tensor, fp_s: torch.Tensor) -> Match:
    """Move a match's edges to where the target and source fingerprints stop
    agreeing (at 0.1 s), within the source ad segment."""
    seg = m.seg
    rate = FPS / POOL
    off = round((m.start - m.src_start) * rate)  # target frame = source frame + off
    lo = max(round(seg[0] * rate), -off, 0)
    hi = min(round(seg[1] * rate) - 1, len(fp_t) - off, len(fp_s))
    if hi - lo < 3:
        return m
    t = torch.arange(lo, hi, device=fp_s.device)
    sim = (fp_s[t] * fp_t[t + off]).sum(1)
    sim = F.avg_pool1d(sim[None, None], 9, 1, 4, count_include_pad=False)[0, 0]
    good = (sim > EXTEND_SIM).cpu().numpy()
    # Only the chain's core is taken as matched: from the first window's centre to the
    # last one's. An edge window can match with part of it past the spot (a library
    # segment is often a whole break: this spot, then another), so the per-frame
    # similarity decides the edges, across dips up to EXTEND_GAP (a pause in the ad).
    half = round(WIN_S * rate / 2)
    a = round(m.src_start * rate) - lo + half
    b = round((m.src_start + m.end - m.start) * rate) - lo - half - 1
    a, b = min(max(a, 0), len(good) - 1), min(max(b, 0), len(good) - 1)
    if a <= b:
        good[a : b + 1] = True
    else:
        a = b = (a + b) // 2
        good[a] = True
    a, b = _grow(good, a, -1), _grow(good, b, 1)
    src_start = (lo + a) / rate
    # +1 frame: delta frame j spans pooled frames j and j + 1
    src_end = min(seg[1], (lo + b + 2) / rate)
    shift = off / rate
    return Match(
        src_start + shift, src_end + shift, m.src_eid, src_start, m.score, m.n_windows, seg
    )


def _targets() -> list[tuple[str, str, Path]]:
    """``(target id, videoID, path)`` for every download: episodes in ``audio/``, and
    DAI candidate variants not yet labelled (``dai/<vid>/a.opus`` -> ``<vid>~a``)."""
    out = []
    have = set()
    for p in sorted(paths.AUDIO_DIR.glob("*.opus")):
        if p.stem.endswith(".tmp"):
            continue
        out.append((p.stem, p.stem.split("~")[0], p))
        have.add(p.stem)
    for p in sorted(DAI_DIR.glob("*/[ab].opus")):
        eid = f"{p.parent.name}~{p.stem}"
        if eid not in have:
            out.append((eid, p.parent.name, p))
    return out


def run_search(device: str | None = None, limit: int | None = None) -> None:
    """Search every download for the library's ads -> ``adlib_matches.parquet``."""
    import duckdb

    device = device or ("cuda" if torch.cuda.is_available() else "cpu")
    if not DAI_LABELS_PQ.exists():
        raise SystemExit("no dai_labels.parquet; run dai-align first")
    con = duckdb.connect()
    targets = _targets()[:limit]
    vids = {v for _, v, _ in targets}
    channels = {
        k: v
        for k, v in con.execute(
            f"SELECT videoID, channelID FROM '{paths.VIDEO_INFO_PQ}' WHERE videoID IN "
            f"(SELECT unnest(?::VARCHAR[]))",
            [sorted(vids | set(pl.read_parquet(DAI_LABELS_PQ)["videoID"]))],
        ).fetchall()
    }
    mels = MelSource(device)
    segs = pl.read_parquet(DAI_LABELS_PQ).filter(pl.col("origin") == "dai")
    lib = build_library(segs, mels, channels, device)
    src_vid = np.array(lib.src_vid)
    n_ads = segs.height
    print(f"library: {n_ads} ads, {len(lib):,} windows; searching {len(targets):,} files")
    src_cache: dict[str, torch.Tensor] = {}
    # Progress survives a crash: matches so far, and the files searched.
    partial = ADLIB_MATCHES_PQ.with_suffix(".partial.parquet")
    done_log = ADLIB_MATCHES_PQ.with_suffix(".done.txt")
    rows: list[dict] = pl.read_parquet(partial).to_dicts() if partial.exists() else []
    done = set(done_log.read_text().split()) if done_log.exists() else set()
    if done:
        print(f"resuming: {len(done):,} files already searched, {len(rows):,} matches")
    todo = [t for t in targets if t[0] not in done]
    since_save = 0

    def checkpoint() -> None:
        if rows:
            pl.DataFrame(rows).write_parquet(partial)
        done_log.write_text("\n".join(sorted(done)))

    for eid, vid, path in tqdm(todo, unit="file"):
        since_save += 1
        if since_save >= 50:
            checkpoint()
            since_save = 0
        done.add(eid)
        try:
            mel = mels(eid, path)
        except Exception as e:  # noqa: BLE001  unreadable download: skip it
            tqdm.write(f"{eid}: {type(e).__name__}: {e}")
            continue
        duration = len(mel) / FPS
        phases = fingerprint_phases(mel)
        try:
            hits = window_hits(lib, phases, src_vid == vid)
        except torch.OutOfMemoryError:
            torch.cuda.empty_cache()
            try:
                hits = window_hits(lib, phases, src_vid == vid, batch=8)
            except torch.OutOfMemoryError:
                torch.cuda.empty_cache()
                tqdm.write(f"{eid}: out of GPU memory ({duration / 3600:.1f} h); skipped")
                continue
        if len(hits) == 0:
            continue
        for m in chain(lib, hits):
            if m.src_eid not in src_cache:
                src_cache[m.src_eid] = fingerprint(
                    mels(m.src_eid, paths.AUDIO_DIR / f"{m.src_eid}.opus")
                )
            m = extend(m, phases[0], src_cache[m.src_eid])
            src_ch = lib.src_channel[lib.src_eid.index(m.src_eid)]
            same_show = src_ch == channels.get(vid, "?")
            away = m.start > EDGE_S and m.end < duration - EDGE_S
            rows.append(
                {
                    "target": eid,
                    "videoID": vid,
                    "channelID": channels.get(vid, ""),
                    "start": m.start,
                    "end": m.end,
                    "src_eid": m.src_eid,
                    "src_channelID": src_ch,
                    "src_start": m.src_start,
                    "src_seg_start": m.seg[0],
                    "src_seg_end": m.seg[1],
                    "score": m.score,
                    "n_windows": m.n_windows,
                    "trusted": (not same_show) or away,
                    "duration": duration,
                }
            )
    df = pl.DataFrame(rows) if rows else pl.DataFrame(schema={"target": pl.String})
    df.write_parquet(ADLIB_MATCHES_PQ)
    partial.unlink(missing_ok=True)
    done_log.unlink(missing_ok=True)
    if rows:
        print(
            f"{len(df):,} matches in {df['target'].n_unique():,} files "
            f"({df['trusted'].sum():,} trusted, "
            f"{df.filter(pl.col('channelID') != pl.col('src_channelID')).height:,} cross-show)"
            f" -> {ADLIB_MATCHES_PQ.name}"
        )
    else:
        print("no matches")


# ---------------------------------------------------------------------------
# labelling DAI candidates from library hits
# ---------------------------------------------------------------------------


def merge_spans(spans: list[tuple[float, float]], gap: float = FUZZ) -> list[tuple[float, float]]:
    """Union of spans, joining those less than ``gap`` apart (back-to-back ads)."""
    out: list[list[float]] = []
    for s, e in sorted(spans):
        if out and s - out[-1][1] < gap:
            out[-1][1] = max(out[-1][1], e)
        else:
            out.append([s, e])
    return [(s, e) for s, e in out]


def alignment_from_ads(ads: list[tuple[float, float]], duration: float) -> Alignment:
    """The episode is everything that isn't an ad: an alignment of the file with
    itself whose shared runs are the gaps between ``ads``."""
    runs, t = [], 0.0
    for s, e in merge_spans(ads) + [(duration, duration)]:
        if s - t > 0:
            runs.append(Run(t, s, 0.0))
        t = max(t, e)
    return Alignment(runs, duration, duration)


def run_label() -> None:
    """Label DAI candidates whose inserted audio is fully explained by library hits."""
    import json
    import shutil

    import duckdb

    from .dai import _candidates

    if not ADLIB_MATCHES_PQ.exists():
        raise SystemExit("run adlib-search first")
    # All hits, not only `trusted` ones: the library holds only audio the diff
    # proved inserted, and the duration check below rejects a file if a hit
    # covers any of the episode (e.g. the show's own music).
    matches = pl.read_parquet(ADLIB_MATCHES_PQ)
    done = (
        set(pl.read_parquet(DAI_EPISODES_PQ)["episode_id"]) if DAI_EPISODES_PQ.exists() else set()
    )
    con = duckdb.connect()
    label_rows, episode_rows = [], []
    stats: dict[str, int] = {}
    for vid, rec in sorted(_candidates().items()):
        for which in ("a", "b"):
            eid = f"{vid}~{which}"
            src = DAI_DIR / vid / f"{which}.opus"
            if eid in done or not src.exists():
                continue
            hits = matches.filter(pl.col("target") == eid)
            if hits.is_empty():
                continue
            duration = float(hits["duration"][0])
            ads = list(zip(hits["start"].to_list(), hits["end"].to_list(), strict=True))
            al = alignment_from_ads(ads, duration)
            status = "ok" if abs(al.shared - rec["expected"]) <= DURATION_TOL else "unexplained"
            stats[status] = stats.get(status, 0) + 1
            with ADLIB_LOG.open("a") as f:
                f.write(
                    json.dumps(
                        {
                            "episode_id": eid,
                            "status": status,
                            "shared": al.shared,
                            "expected": rec["expected"],
                            "ads": merge_spans(ads),
                            "t": time.time(),
                        }
                    )
                    + "\n"
                )
            if status != "ok":
                continue
            sb = con.execute(
                f"SELECT cls, seg_start, seg_end FROM '{paths.LABELS_PQ}' WHERE videoID = ?", [vid]
            ).fetchall()
            shutil.copy2(src, paths.AUDIO_DIR / f"{eid}.opus")
            episode_rows.append(
                {"episode_id": eid, "videoID": vid, "duration": duration, "method": "adlib"}
            )
            for cls, s, e, origin in labels_for(al, "a", sb):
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
            done.add(eid)
    _write_merged(DAI_EPISODES_PQ, episode_rows, "episode_id")
    _write_merged(DAI_LABELS_PQ, label_rows, "episode_id")
    print("adlib-label:", stats)
