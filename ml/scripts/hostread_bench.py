"""Host-read ad bench: frozen encoder features -> per-step heads, scored like ``evaluate``.

Run from ml/ (``uv run python scripts/hostread_bench.py <cmd> ...``):

* ``extract <ckpt> <tag>``: the checkpoint's frozen encoder output (student features +
  step statistics, raw: not centred) for every split episode ->
  ``data/bench/<tag>/<episode>.npy`` (T, D) float16. Also writes, once, the per-episode
  labels, label origin, intro/preview mask and frame energy -> ``data/bench/meta/`` and
  the episode index -> ``data/bench/index.parquet`` (split, show, language, published).
* ``score <name> [lang]``: any head's per-step probabilities, cached in
  ``data/preds/<name>/{val,test}.npz`` (``postproc_hgf.dump``'s layout), through the
  same post-processing and counts as ``evaluate``: recall at <= 10 and <= 30 false s/h,
  host-read / inserted recall, false s/h at a reference's recall. ``lang`` (default
  ``en``; ``all`` for every language) picks the episodes.

Heads write their predictions with ``write_preds``.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
import polars as pl

sys.path.insert(0, str(Path(__file__).parent))
import postproc_hgf as P

BENCH = Path("data/bench")
META = BENCH / "meta"
INDEX = BENCH / "index.parquet"
SPLITS = ("train", "val", "test")
HI = [
    0.3,
    0.4,
    0.5,
    0.6,
    0.7,
    0.8,
    0.85,
    0.9,
    0.93,
    0.95,
    0.97,
    0.98,
    0.99,
    0.995,
    0.998,
    0.999,
    0.9995,
    0.9999,
]
REFERENCE = "conf1-r2"  # student-conf1 on the current splits


# ---------------------------------------------------------------------------- extract


def _index(eps_by_split) -> pl.DataFrame:
    import duckdb

    from podfree_ml import paths
    from podfree_ml.labelling import _languages

    lang = _languages()
    rows = [
        {
            "episode_id": e.episode_id,
            "video_id": e.video_id,
            "channel_id": e.channel_id,
            "split": split,
            "lang": lang.get(e.video_id, "?"),
            "n_steps": e.n_steps,
        }
        for split, eps in eps_by_split.items()
        for e in eps
    ]
    df = pl.DataFrame(rows)
    feed_pub = _feed_published()
    vids = df.select("video_id").unique()  # noqa: F841  (duckdb reads it by name)
    pub = duckdb.sql(
        f"""SELECT v.video_id, i.published FROM vids v
            JOIN '{paths.VIDEO_INFO_PQ}' i ON i.videoID = v.video_id"""
    ).pl()
    df = df.join(pub, on="video_id", how="left").with_columns(
        pl.col("video_id")
        .replace_strict(feed_pub, default=None, return_dtype=pl.Float64)
        .alias("feed_published")
    )
    # the feed's pubDate; SponsorBlock's date only where it is set (it is
    # mostly 0)
    return df.with_columns(
        pl.coalesce("feed_published", pl.when(pl.col("published") > 0).then("published")).alias(
            "published"
        )
    ).drop("feed_published")


def _feed_published() -> dict[str, float]:
    """videoID -> the matched feed item's pubDate, from the cached feeds (no fetch)."""
    import hashlib

    from podfree_ml.rss import FEED_CACHE, RSS_MANIFEST_PQ, parse_feed

    m = pl.read_parquet(RSS_MANIFEST_PQ, columns=["videoID", "feed", "item_guid"])
    out = {}
    for feed, g in m.group_by("feed"):
        path = FEED_CACHE / (hashlib.sha256(feed[0].encode()).hexdigest()[:24] + ".xml")
        if not path.exists():
            continue
        pub = {it.guid: it.published for it in parse_feed(path.read_bytes())}
        for vid, guid in g.select("videoID", "item_guid").iter_rows():
            if pub.get(guid):
                out[vid] = pub[guid]
    return out


def extract(ckpt: str, tag: str) -> None:
    import torch

    from podfree_ml import dataset as D
    from podfree_ml import evaluate as E
    from podfree_ml import postprocess as pp
    from podfree_ml.model import load_checkpoint

    device = "cuda" if torch.cuda.is_available() else "cpu"
    model, _ = load_checkpoint(ckpt, map_location=device)
    model.to(device).eval()
    fps = model.cfg.frontend.frames_per_step
    out = BENCH / tag
    out.mkdir(parents=True, exist_ok=True)
    META.mkdir(parents=True, exist_ok=True)
    eps_by_split = {s: D.load_episodes(s, model.cfg.frontend, confusers=True) for s in SPLITS}
    if not INDEX.exists():
        _index(eps_by_split).write_parquet(INDEX)
    n_steps = {}
    for split, eps in eps_by_split.items():
        for j, ep in enumerate(eps):
            i = ep.episode_id
            dst = out / f"{i}.npy"
            meta = META / f"{i}.npz"
            if dst.exists() and meta.exists():
                continue
            mel, lab = D.align(np.asarray(ep.mel()), ep.labels, fps)
            with torch.no_grad():
                e = E.embed_episode(model, mel, device).float().cpu().numpy().T  # (T, D)
            n = min(len(lab), len(e))
            n_steps[i] = n
            np.save(dst, e[:n].astype(np.float16))
            if not meta.exists():
                origin = ep.origin[:n] if ep.origin is not None else (lab[:n] > 0).astype(np.int8)
                np.savez(
                    meta,
                    labels=lab[:n],
                    origin=origin,
                    confuser=ep.confuser_mask()[:n],
                    energy=pp.frame_energy(mel).astype(np.float16),
                )
            if j % 50 == 0:
                print(f"{split} {j}/{len(eps)}", flush=True)
        print(split, len(eps), "episodes", flush=True)


def extract_hidden(ckpt: str, tag: str) -> None:
    """The TCN's last hidden state (input to its 1x1 output layer) and the base p(ad)
    for every episode, from the cached encoder output ``<tag>`` -> ``<tag>_h/<ep>.npz``
    (``h`` (T, seq_dim) float16, ``p`` (T,) float32)."""
    import torch
    import torch.nn.functional as F

    from podfree_ml.model import episode_contrast, load_checkpoint

    device = "cuda" if torch.cuda.is_available() else "cpu"
    model, _ = load_checkpoint(ckpt, map_location=device)
    model.to(device).eval()
    seq = model.seq
    out = BENCH / f"{tag}_h"
    out.mkdir(parents=True, exist_ok=True)
    for i in index(None)["episode_id"].to_list():
        dst = out / f"{i}.npz"
        if dst.exists():
            continue
        e = torch.from_numpy(load_emb(tag, i).astype(np.float32)).to(device).T[None]
        with torch.no_grad():
            x = seq.lower(seq.inp(episode_contrast(e, seq.n_stats, None)))
            g = x.mean(dim=2, keepdim=True)
            x = seq.fuse(torch.cat([x, g.expand_as(x)], dim=1))
            h = F.relu(seq.upper(x))
            p = torch.softmax(seq.head(h).float(), dim=1)[0, 0]
        np.savez(dst, h=h[0].T.cpu().numpy().astype(np.float16), p=1 - p.cpu().numpy())
    print("done", flush=True)


def load_hidden(tag: str, i: str) -> dict[str, np.ndarray]:
    with np.load(BENCH / f"{tag}_h" / f"{i}.npz") as f:
        return {"h": f["h"], "p": f["p"]}


# ---------------------------------------------------------------------------- loading


# Shows scored in their own row, outside the headline numbers (channel_id -> label).
# One show with editorial product enthusiasm that the
# listener could not tell from advertising in the test audit (2026-12-15); 7 of the 28
# English test episodes, in neither train nor val.
SEPARATE_SHOWS = {"UCMFmrcGuFNu_59L0pHcR0OA": "separate"}


def index(lang: str | None = "en", splits=SPLITS) -> pl.DataFrame:
    df = pl.read_parquet(INDEX).filter(pl.col("split").is_in(list(splits)))
    if lang not in (None, "all"):
        df = df.filter(pl.col("lang").str.starts_with(lang))
    return df


def load_meta(i: str) -> dict[str, np.ndarray]:
    with np.load(META / f"{i}.npz") as f:
        return {k: f[k] for k in f.files}


def load_emb(tag: str, i: str) -> np.ndarray:
    return np.load(BENCH / tag / f"{i}.npy")


def write_preds(name: str, split: str, p_ad: dict[str, np.ndarray]) -> None:
    """Per-step p(ad) per episode -> ``data/preds/<name>/<split>.npz`` as 2-class
    probabilities (content, ad): the post-processing reads ``1 - probs[:, 0]``."""
    out = P.PREDS / name
    out.mkdir(parents=True, exist_ok=True)
    rec = {}
    for i, p in p_ad.items():
        m = load_meta(i)
        n = min(len(p), len(m["labels"]))
        p = np.clip(p[:n].astype(np.float32), 0.0, 1.0)
        rec[f"probs/{i}"] = np.stack([1.0 - p, p], 1)
        rec[f"labels/{i}"] = m["labels"][:n]
        rec[f"origin/{i}"] = m["origin"][:n]
        rec[f"energy/{i}"] = m["energy"]
    np.savez(out / f"{split}.npz", **rec)


# ---------------------------------------------------------------------------- scoring


GAPS = Path("data/text_ads/gaps.parquet")  # scripts/text_ads.py spans: likely unlabelled ads


def gap_spans() -> dict[str, list[tuple[int, int]]]:
    out: dict[str, list[tuple[int, int]]] = {}
    for i, a, b in pl.read_parquet(GAPS).select("episode_id", "start", "end").iter_rows():
        out.setdefault(i, []).append((a, b))
    return out


def clean_labels(lab: np.ndarray, spans: list[tuple[int, int]]) -> np.ndarray:
    """Content steps inside the text-found gap spans -> IGNORE (counted as neither)."""
    from podfree_ml.dataset import IGNORE

    lab = lab.copy()
    for a, b in spans:
        seg = lab[a:b]
        seg[seg == 0] = IGNORE
    return lab


AUDIT = Path("data/audit")  # scripts/audit_labels.py: listened label overrides
STEP = 0.5


def verified_labels(lab: np.ndarray, origin: np.ndarray, rows) -> np.ndarray:
    """Apply override rows (start s, end s, label) in order to one episode's step labels
    (later rows win). Steps labelled as inserted ads (origin 2) keep their label: the
    two-download diff is exact."""
    lab = lab.copy()
    keep = origin == 2
    for a, b, v in rows:
        sl = slice(max(0, round(a / STEP)), max(0, round(b / STEP)))
        lab[sl][~keep[sl]] = v
    return lab


def label_fix(mode: str | bool, split: str):
    """``mode``: "" raw labels; "clean" (or True): the text-found gaps are IGNORE;
    "verified": the listening audit's overrides. -> f(episode_id, labels, origin)."""
    if mode is True or mode == "clean":
        gaps = gap_spans()
        return lambda i, lab, origin: clean_labels(lab, gaps.get(i, []))
    if mode == "verified":
        rows: dict[str, list] = {}
        df = pl.read_parquet(AUDIT / f"{split}_overrides.parquet")
        for i, a, b, v in df.select("episode_id", "start_s", "end_s", "label").iter_rows():
            rows.setdefault(i, []).append((a, b, v))
        return lambda i, lab, origin: verified_labels(lab, origin, rows.get(i, []))
    return lambda i, lab, origin: lab


def curve(name: str, split: str, ids: list[str], clean: str | bool = ""):
    """(hi, ad recall, sb recall, dai recall, false s/h, self-promo recall, self-promo
    min) per start threshold. ``clean``: the label mode of ``label_fix``.

    Ads are sponsor reads and inserted ads (label 1). Self-promo (label 2: SponsorBlock's
    ``selfpromo`` + ``interaction``, and listened *selfpromo* verdicts) counts as neither
    an ad nor content: the listener decides whether to skip it (2026-12-15). Its own
    recall is reported alongside."""
    from podfree_ml import evaluate as E
    from podfree_ml import postprocess as pp
    from podfree_ml.dataset import IGNORE

    f = np.load(P.PREDS / name / f"{split}.npz")
    have = set(P._episodes(f))
    fix = label_fix(clean, split)
    data = []
    for i in ids:
        if i not in have:
            continue
        lab = f[f"labels/{i}"]
        origin = f[f"origin/{i}"] if f"origin/{i}" in f.files else np.ones(len(lab), np.int8)
        lab = fix(i, lab, origin)
        promo = lab == 2
        lab = np.where(promo, IGNORE, lab)
        # ads found by listening are host-read (inserted ads are all labelled already)
        origin = np.where((lab > 0) & (origin == 0), 1, origin).astype(np.int8)
        data.append((f[f"probs/{i}"], lab, origin, f[f"energy/{i}"], promo))
    n_promo = sum(int(d[4].sum()) for d in data)
    out = []
    for hi in HI:
        cfg = pp.PostConfig(hi=hi, lo=min(pp.PostConfig().lo, hi - 0.1))
        c = E.Counts()
        promo_hit = 0
        for probs, lab, origin, energy, promo in data:
            segs = pp.segments(probs, 0.5, cfg, energy.astype(np.float32))
            c += E.score(lab, probs, segs, 0.5, origin)
            pred = np.zeros(len(promo), dtype=bool)
            for sg in segs:
                pred[round(sg.start / STEP) : round(sg.end / STEP)] = True
            promo_hit += int((promo & pred).sum())
        s = c.summary()
        out.append(
            (
                hi,
                s["ad_recall"],
                s["sb_recall"],
                s["dai_recall"],
                s["false_skip_s_per_h"],
                promo_hit / max(n_promo, 1),
                n_promo * STEP / 60,
            )
        )
    return out, len(data)


def at_budget(c, budget: float):
    """The curve point with the highest recall at <= ``budget`` false s/h."""
    ok = [p for p in c if p[4] <= budget]
    return max(ok, key=lambda p: p[1]) if ok else None


def false_at(c, recall: float) -> float:
    pts = sorted((p[1], p[4]) for p in c)
    rs, fs = zip(*pts, strict=True)
    if not rs[0] <= recall <= rs[-1]:
        return float("nan")
    return float(np.interp(recall, rs, fs))


def summary_rows(
    name: str, lang: str = "en", ref: str | None = REFERENCE, clean: str | bool = ""
) -> list[str]:
    """Headline rows per split leave out ``SEPARATE_SHOWS``; each of those that the split
    holds gets its own row."""
    lines = []
    groups = []
    for split in ("val", "test"):
        df = index(lang, (split,))
        sep = pl.col("channel_id").is_in(list(SEPARATE_SHOWS))
        groups.append((split, split, df.filter(~sep)["episode_id"].to_list()))
        for ch, tag in SEPARATE_SHOWS.items():
            ids = df.filter(pl.col("channel_id") == ch)["episode_id"].to_list()
            if ids:
                groups.append((f"{split} {tag}", split, ids))
    for label, split, ids in groups:
        c, n = curve(name, split, ids, clean)
        cells = [f"{label:8s} {n:3d} eps, self-promo {c[0][6]:4.1f} min"]
        for b in (10.0, 30.0):
            p = at_budget(c, b)
            cells.append(
                f"@{b:.0f}s/h: recall {p[1]:.3f} (host {p[2]:.3f}, dai {p[3]:.3f}) "
                f"false {p[4]:5.1f} hi {p[0]}" + (f" promo {p[5]:.2f}" if p[6] else "")
                if p
                else f"@{b:.0f}s/h: -"
            )
        if ref and ref != name:
            rc, _ = curve(ref, split, ids, clean)
            p = at_budget(rc, 10.0)
            if p:
                cells.append(
                    f"false@ref-recall {p[1]:.3f}: {false_at(c, p[1]):.1f} (ref {p[4]:.1f})"
                )
        lines.append(" | ".join(cells))
    return lines


def score(name: str, lang: str = "en", labels: str = "") -> None:
    """``labels``: "" (as published), "clean" or "verified" (see ``label_fix``)."""
    print(f"== {name} [{lang}] {labels or 'raw'} labels")
    for line in summary_rows(name, lang, clean=labels):
        print("  ", line)


# ---------------------------------------------------------------------------- features

N_STUDENT = 384  # the student part of the encoder output; the rest are step statistics
BANDS = slice(N_STUDENT, N_STUDENT + 64)  # mean normalised log-mel per band
E_MEAN, E_STD = N_STUDENT + 64, N_STUDENT + 65  # step loudness, loudness dynamics


def pool(x: np.ndarray, w: int) -> np.ndarray:
    """Centred moving mean over ``w`` (odd) steps, shrinking at the edges."""
    if w == 1:
        return x
    h = w // 2
    c = np.concatenate([np.zeros((1, x.shape[1]), np.float64), np.cumsum(x, 0, np.float64)])
    t = np.arange(len(x))
    a, b = np.maximum(t - h, 0), np.minimum(t + h + 1, len(x))
    return ((c[b] - c[a]) / (b - a)[:, None]).astype(np.float32)


def side_diff(x: np.ndarray, w: int) -> np.ndarray:
    """Mean of the ``w`` steps before minus the ``w`` steps after: an edge detector."""
    c = np.concatenate([np.zeros((1, x.shape[1]), np.float64), np.cumsum(x, 0, np.float64)])
    t = np.arange(len(x))
    la, lb = np.maximum(t - w, 0), t
    ra, rb = np.minimum(t + 1, len(x)), np.minimum(t + 1 + w, len(x))
    left = (c[lb] - c[la]) / np.maximum(lb - la, 1)[:, None]
    right = (c[rb] - c[ra]) / np.maximum(rb - ra, 1)[:, None]
    return (left - right).astype(np.float32)


def pca_path(tag: str) -> Path:
    return BENCH / f"{tag}_pca.npz"


def fit_pca(tag: str, k: int = 32, ks: int = 16, n: int = 400_000) -> None:
    """PCA of the episode-centred student part and of the step statistics, on train
    (every language)."""
    ids = index(None, ("train",))["episode_id"].to_list()
    rng = np.random.default_rng(0)
    per = n // len(ids) + 1
    rows = []
    for i in ids:
        e = load_emb(tag, i).astype(np.float32)
        e -= e.mean(0)
        rows.append(e[rng.choice(len(e), min(per, len(e)), replace=False)])
    X = np.concatenate(rows)
    out = {}
    for name, sl, kk in (("s", slice(0, N_STUDENT), k), ("a", slice(N_STUDENT, None), ks)):
        Y = X[:, sl]
        mu = Y.mean(0)
        _, S, Vt = np.linalg.svd(Y - mu, full_matrices=False)
        P_ = Vt[:kk].T
        sd = ((Y - mu) @ P_).std(0)
        out[f"{name}_P"], out[f"{name}_mu"], out[f"{name}_sd"] = P_, mu, sd
        print(f"{name}: top {kk} PCs explain {(S[:kk] ** 2).sum() / (S**2).sum():.1%}")
    np.savez(pca_path(tag), **out)


def project(tag: str, i: str, pca) -> dict[str, np.ndarray]:
    e = load_emb(tag, i).astype(np.float32)
    e -= e.mean(0)  # relative to this episode (as episode_contrast)
    s = ((e[:, :N_STUDENT] - pca["s_mu"]) @ pca["s_P"]) / pca["s_sd"]
    a = ((e[:, N_STUDENT:] - pca["a_mu"]) @ pca["a_P"]) / pca["a_sd"]
    return {"s": s.astype(np.float32), "a": a.astype(np.float32), "e": e}


def position(n: int) -> np.ndarray:
    t = np.arange(n) / 120.0
    return np.stack([np.log1p(t), np.log1p(t[-1] - t), t / max(t[-1], 1e-6)], 1).astype(np.float32)


# --- within-show repetition ---------------------------------------------------------


def rep_dir(tag: str) -> Path:
    return BENCH / f"{tag}_rep"


def _unit(x: np.ndarray) -> np.ndarray:
    return x / np.maximum(np.linalg.norm(x, axis=1, keepdims=True), 1e-6)


def _rep_vectors(tag: str, i: str, pca) -> dict[str, np.ndarray]:
    p = project(tag, i, pca)
    out = {f"sem{w}": _unit(pool(p["s"], w)) for w in (21, 61)}
    # acoustic: 11-step windows of band-spectrum time differences (EQ-invariant, like
    # adlib's fingerprints), on the episode's own grid
    bands = p["e"][:, BANDS]
    d = np.diff(bands, axis=0, prepend=bands[:1])
    w = 11
    T = len(d)
    idx = np.clip(np.arange(T)[:, None] + np.arange(-(w // 2), w // 2 + 1)[None], 0, T - 1)
    win = d[idx].reshape(T, -1)
    win -= win.mean(1, keepdims=True)
    out["ac"] = _unit(win)
    return out


def repetition(tag: str, sub: int = 2) -> None:
    """Per episode and per other episode of the same show (not the DAI sibling of the
    same video): each step's best cosine match. -> ``<tag>_rep/<episode>.npz`` with
    ``others`` and (T, n_others) float16 arrays ``sem21``, ``sem61``, ``ac``. The other
    episode's steps are taken every ``sub`` steps."""
    import torch

    pca = np.load(pca_path(tag))
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    out = rep_dir(tag)
    out.mkdir(parents=True, exist_ok=True)
    df = index(None)
    shows = df.group_by("channel_id").agg(pl.col("episode_id"), pl.col("video_id"))
    done = 0
    for _, eids, vids in shows.iter_rows():
        if len(set(vids)) < 2:
            continue
        if all((out / f"{i}.npz").exists() for i in eids):
            continue
        vec = {i: _rep_vectors(tag, i, pca) for i in eids}
        vt = {i: {k: torch.from_numpy(v).to(dev) for k, v in d.items()} for i, d in vec.items()}
        for i, vi in zip(eids, vids, strict=True):
            others = [j for j, vj in zip(eids, vids, strict=True) if vj != vi]
            rec: dict[str, np.ndarray] = {"others": np.array(others)}
            for key in ("sem21", "sem61", "ac"):
                cols = []
                for j in others:
                    q, r = vt[i][key], vt[j][key][::sub]
                    best = torch.full((len(q),), -1.0, device=dev)
                    for a in range(0, len(q), 4096):
                        best[a : a + 4096] = (q[a : a + 4096] @ r.T).amax(1)
                    cols.append(best.cpu().numpy())
                rec[key] = np.stack(cols, 1).astype(np.float16)
            np.savez(out / f"{i}.npz", **rec)
            done += 1
        print(f"{done} episodes", flush=True)


def rep_features(tag: str, i: str, mode: str, published: dict[str, float]) -> np.ndarray:
    """(T, 6): best match over the chosen other episodes for semantic (21, 61 steps) and
    acoustic similarity, each also relative to the episode's median. ``mode``: ``all``
    (every other episode of the show), ``past<k>`` (the k most recent earlier ones, as a
    device would have them; 0 = cold start, all features 0)."""
    path = rep_dir(tag) / f"{i}.npz"
    T = len(load_meta(i)["labels"])
    if not path.exists():
        return np.zeros((T, 6), np.float32)
    f = np.load(path)
    others = list(f["others"])
    if mode == "all":
        sel = list(range(len(others)))
    else:
        k = int(mode.removeprefix("past"))
        me = published.get(i)
        earlier = sorted(
            (
                j
                for j, o in enumerate(others)
                if me is not None and published.get(o) is not None and published[o] < me
            ),
            key=lambda j: -published[others[j]],
        )
        sel = earlier[:k]
    if not sel:
        return np.zeros((T, 6), np.float32)
    cols = []
    for key in ("sem21", "sem61", "ac"):
        m = f[key][:T, sel].astype(np.float32).max(1)
        cols += [m, m - np.median(m)]
    x = np.stack(cols, 1)
    return np.pad(x, ((0, T - len(x)), (0, 0)))


GROUPS = ("sem", "ac", "pos", "rep", "h", "base")
HIDDEN_TAG = {"conf1": "conf1"}  # encoder cache -> TCN hidden cache


def build(tag: str, i: str, groups: set[str], pca, rep_mode="all", published=None):
    """The chosen feature groups for one episode -> (T, F) float32.

    * ``sem``: student PCs pooled over 1, 11, 61 and 241 steps, plus before-minus-after
      differences over 11 and 61 steps;
    * ``ac``: step-statistic PCs pooled over 1, 11 and 61 steps, plus the local spread
      of loudness over 11 and 61 steps;
    * ``pos``: log minutes from the start and to the end, relative position;
    * ``rep``: within-show repetition (``rep_features``);
    * ``h``: the base TCN's last hidden state (``extract_hidden``);
    * ``base``: the base model's logit p(ad).
    """
    p = project(tag, i, pca) if groups & {"sem", "ac", "pos"} else None
    parts = []
    if groups & {"h", "base"}:
        hd = load_hidden(HIDDEN_TAG[tag], i)
        if "h" in groups:
            parts.append(hd["h"].astype(np.float32))
        if "base" in groups:
            q = np.clip(hd["p"], 1e-6, 1 - 1e-6)
            parts.append(np.log(q / (1 - q))[:, None].astype(np.float32))
    if "sem" in groups:
        s = p["s"]
        parts += [pool(s, w) for w in (1, 11, 61, 241)] + [side_diff(s, w) for w in (11, 61)]
    if "ac" in groups:
        a = p["a"]
        parts += [pool(a, w) for w in (1, 11, 61)]
        le = p["e"][:, E_MEAN : E_MEAN + 1]
        for w in (11, 61):
            m = pool(le, w)
            parts.append(np.sqrt(np.maximum(pool(le * le, w) - m * m, 0)))
    if "pos" in groups:
        parts.append(position(len(load_meta(i)["labels"])))
    if "rep" in groups:
        parts.append(rep_features(tag, i, rep_mode, published))
    n = min(len(x) for x in parts)
    return np.concatenate([x[:n] for x in parts], 1)


# ---------------------------------------------------------------------------- heads


def auc(pos: np.ndarray, neg: np.ndarray) -> float:
    """As ``probe_fit.auc`` (rank sum; that script runs on import)."""
    s = np.r_[pos, neg]
    r = s.argsort().argsort() + 1.0
    return float((r[: len(pos)].sum() - len(pos) * (len(pos) + 1) / 2) / (len(pos) * len(neg)))


def recall_at(pos: np.ndarray, neg: np.ndarray, fpr: float) -> float:
    return float((pos > np.quantile(neg, 1 - fpr)).mean())


def step_metrics(score: np.ndarray, lab: np.ndarray, origin: np.ndarray, conf: np.ndarray):
    """Step-level host-read / inserted AUC and recall at 1% content FPR, and where the
    intro/preview steps fall among content scores (mean percentile)."""
    content = lab == 0
    neg = score[content]
    out = {}
    for nm, m in (("host", (lab > 0) & (origin == 1)), ("dai", (lab > 0) & (origin == 2))):
        if m.sum():
            out[f"{nm}_auc"] = auc(score[m], neg)
            out[f"{nm}_r1"] = recall_at(score[m], neg, 0.01)
    if conf.sum():
        srt = np.sort(neg)
        out["conf_pct"] = float(np.searchsorted(srt, score[conf & content]).mean() / len(srt))
    return out


def dataset(tag, ids, groups, pca, stride=1, rep_mode="all", published=None, ignore=2):
    X, Y, keep = [], [], []
    for i in ids:
        m = load_meta(i)
        x = build(tag, i, groups, pca, rep_mode, published)
        lab = m["labels"][: len(x)]
        ad = (lab > 0).astype(np.int8)
        ok = np.ones(len(lab), bool)
        edges = np.flatnonzero(np.diff(ad))
        for e in edges:  # as train's boundary_ignore
            ok[max(e - ignore + 1, 0) : e + ignore + 1] = False
        sel = np.flatnonzero(ok)[::stride]
        X.append(x[sel])
        Y.append(ad[sel])
        keep.append(len(sel))
    return np.concatenate(X), np.concatenate(Y)


def train_head(X, Y, hidden: int = 0, epochs: int = 4, lr: float = 3e-3, seed: int = 0):
    """Logistic regression (``hidden`` 0) or a one-hidden-layer tanh MLP, class-balanced
    BCE, Adam. Returns (model, mean, sd)."""
    import torch

    torch.manual_seed(seed)
    mu, sd = X.mean(0), X.std(0) + 1e-6
    Xt = torch.from_numpy(np.clip((X - mu) / sd, -5, 5).astype(np.float32))
    Yt = torch.from_numpy(Y.astype(np.float32))
    d = X.shape[1]
    if hidden:
        net = torch.nn.Sequential(
            torch.nn.Linear(d, hidden), torch.nn.Tanh(), torch.nn.Linear(hidden, 1)
        )
    else:
        net = torch.nn.Linear(d, 1)
    pos_w = torch.tensor((1 - Y.mean()) / max(Y.mean(), 1e-6))
    opt = torch.optim.Adam(net.parameters(), lr=lr, weight_decay=1e-5)
    g = torch.Generator().manual_seed(seed)
    for _ in range(epochs):
        perm = torch.randperm(len(Xt), generator=g)
        for a in range(0, len(Xt), 4096):
            b = perm[a : a + 4096]
            loss = torch.nn.functional.binary_cross_entropy_with_logits(
                net(Xt[b])[:, 0], Yt[b], pos_weight=pos_w
            )
            opt.zero_grad()
            loss.backward()
            opt.step()
    return net, mu, sd


def predict_head(model, X) -> np.ndarray:
    import torch

    net, mu, sd = model
    with torch.no_grad():
        x = torch.from_numpy(np.clip((X - mu) / sd, -5, 5).astype(np.float32))
        return torch.sigmoid(net(x)[:, 0]).numpy()


def probe(tag: str, spec: str, hidden: int = 0, train_lang: str = "en", rep_mode="all"):
    """Train a head on ``spec`` (groups joined by '+') and report step metrics and the
    post-processed operating points (English val/test)."""
    import torch

    torch.set_num_threads(8)
    groups = set(spec.split("+"))
    pca = np.load(pca_path(tag))
    published = dict(pl.read_parquet(INDEX).select("episode_id", "published").iter_rows())
    tr = index(train_lang, ("train",))["episode_id"].to_list()
    X, Y = dataset(tag, tr, groups, pca, 3, rep_mode, published)
    model = train_head(X, Y, hidden)
    name = f"bench-{spec}-{'mlp' + str(hidden) if hidden else 'lin'}-{rep_mode}"
    print(f"== {name}: {X.shape[1]} features, {len(X):,} train steps")
    for split in ("val", "test"):
        ids = index("all", (split,))["episode_id"].to_list()
        preds = {}
        for i in ids:
            preds[i] = predict_head(model, build(tag, i, groups, pca, rep_mode, published))
        write_preds(name, split, preds)
        en = set(index("en", (split,))["episode_id"])
        sc, lb, og, cf = [], [], [], []
        for i in en:
            m = load_meta(i)
            n = len(preds[i])
            sc.append(preds[i])
            lb.append(m["labels"][:n])
            og.append(m["origin"][:n])
            cf.append(m["confuser"][:n])
        sm = step_metrics(*(np.concatenate(v) for v in (sc, lb, og, cf)))
        print(f"   {split} steps (en): " + " ".join(f"{k} {v:.3f}" for k, v in sm.items()))
    for line in summary_rows(name, "en"):
        print("  ", line)
    return name


# ---------------------------------------------------------------------------- hgf_deep


def hgf_export(tag: str, spec: str, out: str, train_lang="en", rep_mode="all") -> None:
    """Exchange files for ``ml/tools/hgf_bench``: ``train_x.f32`` / ``train_y.u8`` (the
    same stride-3 rows as ``probe``), ``mon_x`` / ``mon_y`` (every 10th English val
    step, for the per-epoch log), ``eval_x.f32`` (every val and test step, all
    languages) and ``eval.json`` (which rows belong to which episode). Features are
    standardised with the train statistics and clipped to +-5, as ``train_head``."""
    groups = set(spec.split("+"))
    pca = np.load(pca_path(tag))
    published = dict(pl.read_parquet(INDEX).select("episode_id", "published").iter_rows())
    d = Path(out)
    d.mkdir(parents=True, exist_ok=True)
    tr = index(train_lang, ("train",))["episode_id"].to_list()
    X, Y = dataset(tag, tr, groups, pca, 3, rep_mode, published)
    mu, sd = X.mean(0), X.std(0) + 1e-6

    def z(x):
        return np.clip((x - mu) / sd, -5, 5).astype(np.float32)

    z(X).tofile(d / "train_x.f32")
    Y.astype(np.uint8).tofile(d / "train_y.u8")
    mon = index("en", ("val",))["episode_id"].to_list()
    Xm, Ym = dataset(tag, mon, groups, pca, 10, rep_mode, published)
    z(Xm).tofile(d / "mon_x.f32")
    Ym.astype(np.uint8).tofile(d / "mon_y.u8")
    rows = []
    with (d / "eval_x.f32").open("wb") as f:
        for split in ("val", "test"):
            for i in index("all", (split,))["episode_id"].to_list():
                x = z(build(tag, i, groups, pca, rep_mode, published))
                x.tofile(f)
                rows.append([split, i, len(x)])
    (d / "eval.json").write_text(json.dumps(rows))
    with (d / "eval_y.u8").open("wb") as f:
        for _, i, n in rows:
            (load_meta(i)["labels"][:n] > 0).astype(np.uint8).tofile(f)
    write_clean_y(d)
    # English val/test shows in publication order, one copy per video (the ~a/~b DAI
    # downloads are the same episode): the order a device would see them in
    en = index("en", ("val", "test")).sort("published", "episode_id")
    shows = []
    for _, g in en.group_by("channel_id", maintain_order=True):
        seq = g.unique("video_id", keep="first", maintain_order=True)["episode_id"].to_list()
        if len(seq) >= 2:
            shows.append(seq)
    (d / "shows.json").write_text(json.dumps(shows))
    (d / "meta.json").write_text(
        json.dumps({"cols": X.shape[1], "train_rows": len(X), "spec": spec, "rep": rep_mode})
    )
    print(f"{d}: {X.shape[1]} features, {len(X):,} train rows ({Y.mean():.3f} ads)")


def write_clean_y(d: Path) -> None:
    """``eval_y_clean.u8``: ``eval_y`` with the text-found gap spans marked as ads, as a
    listener who recognises them would mark them (for ``hgf_bench adapt --labels``)."""
    if not GAPS.exists():
        return
    gaps = gap_spans()
    rows = json.loads((d / "eval.json").read_text())
    y = np.fromfile(d / "eval_y.u8", np.uint8)
    o = 0
    for _, i, n in rows:
        for a, b in gaps.get(i, []):
            y[o + min(a, n) : o + min(b, n)] = 1
        o += n
    y.tofile(d / "eval_y_clean.u8")


def temper(p: np.ndarray, t: float) -> np.ndarray:
    """sigma(logit(p) / t): the same ranking, spread out for the hysteresis
    thresholds (a balanced-trained head saturates near 0 and 1)."""
    if t == 1.0:
        return p
    q = np.clip(p.astype(np.float64), 1e-12, 1 - 1e-12)
    return (1 / (1 + np.exp(-np.log(q / (1 - q)) / t))).astype(np.float32)


def hgf_import(out: str, run: str, epoch: int, t: float = 1.0) -> str:
    d = Path(out)
    p = temper(np.fromfile(d / f"{run}_e{epoch}.f32", np.float32), t)
    rows = json.loads((d / "eval.json").read_text())
    name = f"hgf-{d.name}-{run}-e{epoch}" + (f"-t{t:g}" if t != 1.0 else "")
    by_split: dict[str, dict[str, np.ndarray]] = {"val": {}, "test": {}}
    a = 0
    for split, i, n in rows:
        by_split[split][i] = p[a : a + n]
        a += n
    assert a == len(p), (a, len(p))
    for split, preds in by_split.items():
        write_preds(name, split, preds)
    return name


def hgf_report(out: str, run: str, t: float = 1.0) -> None:
    """Every saved epoch of a run: step metrics and operating points (English)."""
    d = Path(out)
    for f in sorted(d.glob(f"{run}_e*.f32"), key=lambda f: int(f.stem.rsplit("_e", 1)[1])):
        k = int(f.stem.rsplit("_e", 1)[1])
        name = hgf_import(out, run, k, t)
        print(f"== {name}")
        for split in ("val", "test"):
            print(f"   {split} steps (en): {_step_report(name, split)}")
        for line in summary_rows(name, "en"):
            print("  ", line)


def adapt_report(out: str, names: list[str], t: float = 1.0, clean: bool = False) -> None:
    """Compare prediction sets (``data/preds`` names, or ``<run>`` files in ``out`` to
    import at temperature ``t``) on the show episodes a device would have adapted on:
    every episode after a show's first in ``shows.json``. ``clean``: as ``curve``."""
    d = Path(out)
    shows = json.loads((d / "shows.json").read_text())
    later = {i for s in shows for i in s[1:]}
    split_of = dict(index("en", ("val", "test")).select("episode_id", "split").iter_rows())
    ids = {sp: [i for i in later if split_of[i] == sp] for sp in ("val", "test")}
    print(f"adapted episodes: val {len(ids['val'])}, test {len(ids['test'])}")
    for nm in names:
        name = hgf_import(out, nm, 0, t) if (d / f"{nm}_e0.f32").exists() else nm
        cells = []
        for sp in ("val", "test"):
            c, _ = curve(name, sp, ids[sp], clean)
            pts = []
            for b in (10.0, 30.0):
                p = at_budget(c, b)
                pts.append(f"@{b:.0f}: {p[1]:.3f}/{p[4]:4.1f}" if p else f"@{b:.0f}: -")
            best = max(c, key=lambda p: p[1] - p[4] / 100)
            cells.append(f"{sp} " + " ".join(pts) + f" hi{best[0]}: {best[1]:.3f}/{best[4]:.1f}")
        print(f"   {name[:44]:44s} " + " | ".join(cells))


def _step_report(name: str, split: str) -> str:
    f = np.load(P.PREDS / name / f"{split}.npz")
    sc, lb, og, cf = [], [], [], []
    for i in index("en", (split,))["episode_id"].to_list():
        if f"probs/{i}" not in f.files:
            continue
        pr = f[f"probs/{i}"]
        m = load_meta(i)
        n = len(pr)
        sc.append(1 - pr[:, 0])
        lb.append(m["labels"][:n])
        og.append(m["origin"][:n])
        cf.append(m["confuser"][:n])
    sm = step_metrics(*(np.concatenate(v) for v in (sc, lb, og, cf)))
    return " ".join(f"{k} {v:.3f}" for k, v in sm.items())


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "hgf-export":
        # hgf-export <tag> <groups> <dir> [train_lang] [rep_mode]
        hgf_export(*sys.argv[2:])
    elif cmd == "hgf-report":
        hgf_report(sys.argv[2], sys.argv[3], *(float(x) for x in sys.argv[4:5]))
    elif cmd == "adapt-report":
        # adapt-report <dir> <t> [--clean] <name> ...
        names = [n for n in sys.argv[4:] if n != "--clean"]
        adapt_report(sys.argv[2], names, float(sys.argv[3]), "--clean" in sys.argv[4:])
    elif cmd == "clean-y":
        write_clean_y(Path(sys.argv[2]))
    elif cmd == "steps":
        for split in ("val", "test"):
            print(split, _step_report(sys.argv[2], split))
    elif cmd == "reindex":
        from podfree_ml import dataset as D

        _index({sp: D.load_episodes(sp, require_features=False) for sp in SPLITS}).write_parquet(
            INDEX
        )
    elif cmd == "extract-hidden":
        extract_hidden(sys.argv[2], sys.argv[3])
    elif cmd == "base":
        # the base model's p(ad) from the hidden cache -> data/preds/bench-base
        for split in ("val", "test"):
            ids = index("all", (split,))["episode_id"].to_list()
            write_preds("bench-base", split, {i: load_hidden(sys.argv[2], i)["p"] for i in ids})
        score("bench-base")
    elif cmd == "extract":
        extract(sys.argv[2], sys.argv[3])
    elif cmd == "score":
        score(sys.argv[2], *sys.argv[3:5])
    elif cmd == "pca":
        fit_pca(sys.argv[2])
    elif cmd == "repetition":
        repetition(sys.argv[2])
    elif cmd == "probe":
        # probe <tag> <groups> [hidden] [train_lang] [rep_mode]
        a = sys.argv[2:]
        probe(a[0], a[1], int(a[2]) if len(a) > 2 else 0, *a[3:5])
    else:
        raise SystemExit(__doc__)
