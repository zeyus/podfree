"""Verified eval labels: listen where the labels and the detectors disagree.

SponsorBlock misses ads (about half the student's false skips were unlabelled ads in
``model-student1``) and has loose edges, so small model gains drown in label noise.
Listening to all of val/test is too long; this audits only where it matters:

* ``content``: spans a detector skips (any prediction set in ``PRED_SETS``, at a
  permissive threshold) or the transcript classifier flags, that the labels call
  content. Unlabelled ads or real false skips.
* ``missed``: labelled ads the reference model covers less than half of. SponsorBlock
  errors (wrong edges, no ad at all) or real misses.
* ``spot``: random 40 s windows of content that nothing flags. Estimates the ads that
  every source misses (they lower true recall without anyone noticing).

Usage (from ``ml/``):
  uv run python scripts/audit_labels.py candidates <split> [lang]
      -> data/audit/<split>.parquet and a listening-time estimate
  uv run python scripts/audit_labels.py add <split> <pred set> [hi] [lang]
      -> appends to data/audit/<split>.parquet a new model's false skips at its
         operating point (verified labels) that no earlier verdict covers; then
         ``prepare`` adds them to ``audit-<split>``
  uv run python scripts/audit_labels.py prepare <split> [lang]
      -> listening set ``audit-<split>`` (``podfree-ml label-serve --set audit-<split>``)
  uv run python scripts/audit_labels.py apply <split>
      -> data/audit/<split>_overrides.parquet from the answers (and earlier rounds)
  uv run python scripts/audit_labels.py status <split>
  uv run python scripts/audit_labels.py promo-backfill [--write]
      -> *ad* / *partly* verdicts whose note names self-promo become *selfpromo*
         (appended to each set's answers.jsonl with ``src: note-backfill``; the page
         had no self-promo button before 2026-12-15)

Self-promo (the creator's own plugs: Patreon, tours, merch, "like and subscribe") is
label 2, as SponsorBlock's ``selfpromo`` + ``interaction`` are in ``labels.py``. The
headline score counts sponsor reads and inserted ads only (``hostread_bench.py``).
"""

from __future__ import annotations

import json
import random
import re
import sys
import time
from pathlib import Path

import numpy as np
import polars as pl

sys.path.insert(0, str(Path(__file__).parent))

import hostread_bench as H

from podfree_ml import labelling as L
from podfree_ml import postprocess as pp

AUDIT = Path("data/audit")
STEP = 0.5
# prediction sets whose skips are checked: the reference, the retrains, the HGF head
PRED_SETS = ("conf1-r2", "student-conf1-ctl", "student-textgap1", "hgf-x_hb-g16-e2")
SKIP_HI = 0.5  # permissive: what a generous operating point would skip
TEXT_THR = 0.9  # transcript classifier, per whisper segment
MIN_S = 6.0  # shorter disagreements are boundary jitter
MERGE_S = 10.0
MISSED_COVER = 0.5
SPOT_S = 40.0
SPOT_PER_H = 0.4  # random content windows per hour of audio
EARLIER_SETS = ("model-student1", "model-e2e1")  # verdicts from earlier rounds
# promo-backfill: notes that name self-promo, and notes that also name a sponsor read or
# an inserted ad (mixed clips: left as they are, for the listener to split)
PROMO_NOTE = re.compile(
    r"self[- ]?promo|patreon|like button|subscribe|comment (down )?below|tour dates"
    r"|guest promo|promo (section|stuff|content)",
    re.IGNORECASE,
)
MIXED_NOTE = re.compile(r"sponsor|\bDAI\b|advertising|crypto", re.IGNORECASE)


def _spans(mask: np.ndarray) -> list[tuple[int, int]]:
    e = np.flatnonzero(np.diff(np.r_[0, mask.astype(np.int8), 0]))
    return list(zip(e[::2].tolist(), e[1::2].tolist(), strict=True))


def _skips(name: str, split: str, hi: float = SKIP_HI) -> dict[str, np.ndarray]:
    """Per episode: the steps the prediction set skips at start threshold ``hi``."""
    path = L.paths.DATA / "preds" / name / f"{split}.npz"
    if not path.exists():
        print(f"  (no {path})")
        return {}
    f = np.load(path)
    cfg = pp.PostConfig(hi=hi, lo=min(pp.PostConfig().lo, hi - 0.1))
    out = {}
    for k in f.files:
        if not k.startswith("probs/"):
            continue
        i = k[6:]
        probs = f[k]
        m = np.zeros(len(probs), bool)
        for s in pp.segments(probs, STEP, cfg, f[f"energy/{i}"].astype(np.float32)):
            m[round(s.start / STEP) : round(s.end / STEP)] = True
        out[i] = m
    return out


def candidates(split: str, lang: str = "en") -> pl.DataFrame:
    ids = H.index(lang, (split,))["episode_id"].to_list()
    skips = {n: _skips(n, split) for n in PRED_SETS}
    seg = pl.read_parquet("data/text_ads/segments.parquet").filter(pl.col("split") == split)
    rng = random.Random(0)
    rows = []
    for i in ids:
        m = H.load_meta(i)
        lab, n = m["labels"], len(m["labels"])
        content = lab == 0
        src = np.zeros(n, np.int32)  # bit per source
        for k, name in enumerate(PRED_SETS):
            s = skips[name].get(i)
            if s is not None:
                src[: min(n, len(s))] |= s[:n].astype(np.int32) << k
        text = np.zeros(n, bool)
        for a, b, sc in seg.filter(pl.col("episode_id") == i).select("a", "b", "score").iter_rows():
            if sc > TEXT_THR:
                text[a : min(b, n)] = True
        src |= text.astype(np.int32) << len(PRED_SETS)
        flagged = (src > 0) & content
        # merge nearby flags, then keep spans long enough to judge
        gap = int(MERGE_S / STEP)
        spans = []
        for a, b in _spans(flagged):
            if spans and a - spans[-1][1] <= gap:
                spans[-1] = (spans[-1][0], b)
            else:
                spans.append((a, b))
        for a, b in spans:
            if (b - a) * STEP < MIN_S:
                continue
            bits = int(np.bitwise_or.reduce(src[a:b]))
            who = [nm for k, nm in enumerate((*PRED_SETS, "text")) if bits >> k & 1]
            rows.append((i, "content", a, b, ",".join(who)))
        # labelled ads the reference misses
        ref = skips[PRED_SETS[0]].get(i, np.zeros(n, bool))[:n]
        ref = np.pad(ref, (0, n - len(ref)))
        for a, b in _spans(lab > 0):
            if ref[a:b].mean() < MISSED_COVER:
                o = int(np.bincount(m["origin"][a:b]).argmax())
                rows.append((i, "missed", a, b, {1: "sponsorblock", 2: "dai"}.get(o, "?")))
        # random spot checks in content nothing flags (away from labelled ads)
        quiet = content & (src == 0)
        w = int(SPOT_S / STEP)
        ok = np.convolve(quiet, np.ones(w), "valid") == w  # window fully quiet
        starts = np.flatnonzero(ok)
        k = rng.random() < (n * STEP / 3600 * SPOT_PER_H) % 1
        k += int(n * STEP / 3600 * SPOT_PER_H)
        for a in sorted(rng.sample(starts.tolist(), min(k, len(starts)))):
            rows.append((i, "spot", a, a + w, "random"))
    df = pl.DataFrame(
        rows, schema=["episode_id", "kind", "start", "end", "sources"], orient="row"
    ).with_columns(pl.lit(split).alias("split"))
    AUDIT.mkdir(parents=True, exist_ok=True)
    df.write_parquet(AUDIT / f"{split}.parquet")
    _estimate(df, ids)
    return df


def add(split: str, name: str, hi: str = "0.95", lang: str = "en") -> None:
    """A new prediction set's false skips at start threshold ``hi``, against the verified
    labels, outside every stretch judged so far (audit candidates and override spans) ->
    appended to ``<split>.parquet`` as content rows with ``sources`` = ``name``. The
    separate shows (``SEPARATE_SHOWS``) are left out, as in the headline score."""
    df = H.index(lang, (split,))
    ids = df.filter(~pl.col("channel_id").is_in(list(H.SEPARATE_SHOWS)))["episode_id"]
    skips = _skips(name, split, float(hi))
    fix = H.label_fix("verified", split)
    path = AUDIT / f"{split}.parquet"
    old = pl.read_parquet(path)
    judged: dict[str, list[tuple[int, int]]] = {}
    for i, a, b in old.select("episode_id", "start", "end").iter_rows():
        judged.setdefault(i, []).append((a, b))
    ov = pl.read_parquet(AUDIT / f"{split}_overrides.parquet")
    for i, a, b in ov.select("episode_id", "start_s", "end_s").iter_rows():
        judged.setdefault(i, []).append((round(a / STEP), round(b / STEP)))
    have = set(old.filter(pl.col("kind") == "content").select("episode_id", "start").iter_rows())
    rows, short, total = [], 0.0, 0.0
    for i in ids.to_list():
        s = skips.get(i)
        if s is None:
            continue
        m = H.load_meta(i)
        lab = fix(i, m["labels"], m["origin"])
        n = min(len(lab), len(s))
        false = s[:n] & (lab[:n] == 0)
        total += false.sum() * STEP
        for a, b in judged.get(i, []):
            false[max(0, a) : max(0, b)] = False
        gap = int(MERGE_S / STEP)
        spans: list[tuple[int, int]] = []
        for a, b in _spans(false):
            if spans and a - spans[-1][1] <= gap:
                spans[-1] = (spans[-1][0], b)
            else:
                spans.append((a, b))
        for a, b in spans:
            if (b - a) * STEP < MIN_S:
                short += false[a:b].sum() * STEP
            elif (i, a) not in have:
                rows.append((i, "content", a, b, name, split))
    new = pl.DataFrame(rows, schema=old.schema, orient="row")
    pl.concat([old, new]).write_parquet(path)
    flagged = ((new["end"] - new["start"]) * STEP).sum()
    clip = sum(_clip_seconds(a, b) for a, b in new.select("start", "end").iter_rows())
    print(
        f"{name} at hi {hi} ({split}, {lang}): false skips {total / 60:.1f} min; "
        f"{new.height} new spans ({flagged / 60:.1f} min, ~{clip / 60:.1f} min of clips); "
        f"{short / 60:.1f} min in spans under {MIN_S:.0f} s left out"
    )


def _clip_seconds(a: int, b: int) -> float:
    d = (b - a) * STEP
    ctx = 2 * L.CONTEXT_S
    return d + ctx if d <= L.LONG_S else 2 * (L.EDGE_CLIP_S + L.CONTEXT_S)


def _estimate(df: pl.DataFrame, ids: list[str]) -> None:
    hours = sum(len(H.load_meta(i)["labels"]) for i in ids) * STEP / 3600
    print(f"{len(ids)} episodes, {hours:.1f} h")
    for (kind,), g in df.group_by("kind", maintain_order=True):
        span = ((g["end"] - g["start"]) * STEP).sum() / 60
        clip = sum(_clip_seconds(a, b) for a, b in g.select("start", "end").iter_rows()) / 60
        print(
            f"  {kind:8s} {g.height:4d} items, {span:6.1f} min flagged, ~{clip:5.1f} min of clips"
        )
    c = df.filter(pl.col("kind") == "content")
    for s in (*PRED_SETS, "text"):
        print(f"    content flagged by {s}: {c.filter(pl.col('sources').str.contains(s)).height}")


def _dai_inserts() -> dict[str, list[tuple[float, float]]]:
    """DAI copy -> its inserted ads (s), from the two-download diff."""
    from podfree_ml.dai import DAI_LABELS_PQ

    out: dict[str, list[tuple[float, float]]] = {}
    df = pl.read_parquet(DAI_LABELS_PQ).filter(pl.col("origin") == "dai")
    for i, a, b in df.select("episode_id", "seg_start", "seg_end").sort("seg_start").iter_rows():
        out.setdefault(i, []).append((a, b))
    return out


class Timeline:
    """Maps a DAI copy's time to show time (the time with its inserted ads cut out) and
    back, so a verdict heard in ``~a`` also labels the same stretch of ``~b``."""

    def __init__(self) -> None:
        self.ins = _dai_inserts()

    def to_show(self, i: str, t: float) -> float:
        cut = 0.0
        for a, b in self.ins.get(i, []):
            if t <= a:
                break
            cut += min(t, b) - a
        return t - cut

    def from_show(self, i: str, u: float) -> float:
        t = u
        for a, b in self.ins.get(i, []):
            if t < a:
                break
            t += b - a
        return t

    def siblings(self, i: str, ids: set[str]) -> list[str]:
        if "~" not in i:
            return []
        vid = i.split("~")[0]
        return [j for j in ids if j != i and j.split("~")[0] == vid and "~" in j]


def _judged(name: str) -> list[dict]:
    d = L.LABEL_DIR / name
    if not (d / "items.jsonl").exists():
        return []
    ans = L.answers(name)
    out = []
    for line in (d / "items.jsonl").read_text().splitlines():
        it = json.loads(line)
        a = ans.get(it["id"])
        if a and a.get("verdict"):
            out.append(
                {
                    **it,
                    "kind": it.get("kind", "content"),
                    "verdict": a["verdict"],
                    "mark_start": a.get("start"),
                    "mark_end": a.get("end"),
                    "promo_start": a.get("promo_start"),
                    "promo_end": a.get("promo_end"),
                    "set": name,
                }
            )
    return out


def _overlap(a0: float, a1: float, b0: float, b1: float) -> float:
    return max(0.0, min(a1, b1) - max(a0, b0))


def prepare(split: str, lang: str = "en") -> None:
    """Cut the clips into listening set ``audit-<split>``. Tier 1 (spans the models skip,
    labelled ads they miss) comes before tier 2 (text-only flags, random spot checks);
    within a tier, episode by episode in time order. Skipped: stretches already judged
    in an earlier round, and the second DAI copy of a stretch (same show time)."""
    df = pl.read_parquet(AUDIT / f"{split}.parquet")
    tl = Timeline()
    earlier = [v for n in EARLIER_SETS for v in _judged(n)]
    name = f"audit-{split}"
    d = L.LABEL_DIR / name
    (d / "clips").mkdir(parents=True, exist_ok=True)
    items_path = d / "items.jsonl"
    existing = (
        [json.loads(x) for x in items_path.read_text().splitlines()] if items_path.exists() else []
    )
    have = {(it["episode_id"], it["kind"], it["c0"]) for it in existing}
    # show-time spans already taken, per video: (kind, u0, u1)
    taken: dict[str, list[tuple[str, float, float]]] = {}
    for it in existing:
        if "~" in it["episode_id"]:
            i = it["episode_id"]
            taken.setdefault(i.split("~")[0], []).append(
                (it["kind"], tl.to_show(i, it["start"]), tl.to_show(i, it["end"]))
            )
    df = df.with_columns(
        pl.when(
            (pl.col("kind") == "content") & ~pl.col("sources").str.contains("conf1|textgap|hgf")
        )
        .then(2)
        .when(pl.col("kind") == "spot")
        .then(2)
        .otherwise(1)
        .alias("tier")
    )
    titles = L._titles()
    new, n_earlier, n_copy = [], 0, 0
    for i, kind, a, b, sources, _, tier in df.sort("tier", "episode_id", "start").iter_rows():
        if (i, kind, a) in have:
            continue
        s, e = a * STEP, b * STEP
        if kind == "content" and any(
            x["episode_id"] == i and _overlap(s, e, x["start"], x["end"]) > 0.5 * (e - s)
            for x in earlier
        ):
            n_earlier += 1
            continue
        # the other DAI copy carries the same host-read stretch (inserted ads differ)
        if "~" in i and not (kind == "missed" and sources == "dai"):
            vid, u0, u1 = i.split("~")[0], tl.to_show(i, s), tl.to_show(i, e)
            if any(
                k == kind and _overlap(u0, u1, v0, v1) > 0.5 * (u1 - u0)
                for k, v0, v1 in taken.get(vid, [])
            ):
                n_copy += 1
                continue
            taken.setdefault(vid, []).append((kind, u0, u1))
        src = L._audio_path(i)
        if src is None:
            continue
        show, title = titles.get(i.split("~")[0], ("", ""))
        iid = f"{len(existing) + len(new):04d}"
        spans = (
            [(s - L.CONTEXT_S, e + L.CONTEXT_S)]
            if e - s <= L.LONG_S
            else [(s - L.CONTEXT_S, s + L.EDGE_CLIP_S), (e - L.EDGE_CLIP_S, e + L.CONTEXT_S)]
        )
        clips = []
        for k, (x0, x1) in enumerate(spans):
            x0 = max(0.0, x0)
            fname = f"{iid}_{k}.ogg"
            L._cut(src, x0, x1, d / "clips" / fname)
            clips.append({"file": fname, "t0": x0, "t1": x1})
        info = {
            "content": f"tier {tier}: labelled content, flagged by {sources}",
            "missed": f"tier {tier}: labelled ad ({sources}) that the model misses",
            "spot": f"tier {tier}: random check of labelled content nothing flags",
        }[kind]
        new.append(
            {
                "id": iid,
                "source": kind,
                "kind": kind,
                "tier": tier,
                "c0": a,
                "episode_id": i,
                "show": show,
                "title": title,
                "start": s,
                "end": e,
                "info": info,
                "clips": clips,
            }
        )
        print(f"{iid} t{tier} {kind:7s} {i:16s} {s:7.1f}-{e:7.1f} {show[:36]}", flush=True)
    with items_path.open("a") as f:
        for it in new:
            f.write(json.dumps(it) + "\n")
    mins = sum(c["t1"] - c["t0"] for it in new for c in it["clips"]) / 60
    print(
        f"{len(new)} new items, {mins:.0f} min of clips ({len(existing) + len(new)} in "
        f"{name!r}); skipped {n_earlier} judged in earlier rounds, {n_copy} DAI-copy repeats"
    )


def overrides(v: dict) -> list[tuple[float, float, int]]:
    """(start s, end s, label) for one verdict, applied in order (later wins).
    ``label``: 1 ad, 2 self-promo, 0 content.

    * *not ad*: the candidate is content (a labelled ad becomes content).
    * *ad* without marks: the candidate is an ad.
    * *ad* or *partly* with marks: content over the candidate, ad between the marks (a
      missing mark falls back to the candidate's edge). The marks may lie outside the
      candidate, in the clip's context.
    * *self-promo*: as *ad*, with label 2.
    * self-promo marks (any verdict but *not ad*): self-promo between them, after the
      rules above. A clip can hold an ad and self-promo (a Patreon plug next to a
      sponsor read).
    * A missing mark falls back to the candidate's edge, or to the clip's edge when
      the other mark lies outside the candidate on that side.
    * *partly* without marks: the label stays. The clips were chosen because a model
      disagrees with the label, so ignoring them would drop exactly the model's errors
      (a false skip or a miss) from the score and flatter it."""
    s, e = v["start"], v["end"]
    ms, me = v.get("mark_start"), v.get("mark_end")
    verdict = v["verdict"]
    if verdict == "not_ad":
        return [(s, e, 0)]
    clips = v.get("clips") or [{"t0": s, "t1": e}]
    c0, c1 = clips[0]["t0"], clips[-1]["t1"]

    def span(a: float | None, b: float | None) -> tuple[float, float]:
        # A missing mark falls back to the candidate's edge, or to the clip's when the
        # other mark lies outside the candidate on that side (an ad that ends before
        # the candidate starts began earlier still).
        if a is None:
            a = s if b > s else c0
        if b is None:
            b = e if a < e else c1
        return min(a, b), max(a, b)

    lab = 2 if verdict == "selfpromo" else 1
    if ms is None and me is None:
        out = [(s, e, lab)] if verdict in ("ad", "selfpromo") else []
    else:
        out = [(s, e, 0), (*span(ms, me), lab)]
    ps, pe = v.get("promo_start"), v.get("promo_end")
    if ps is not None or pe is not None:
        out.append((*span(ps, pe), 2))
    return out


def _all_verdicts(split: str) -> list[dict]:
    ids = set(H.index("all", (split,))["episode_id"].to_list())
    out = [v for n in (*EARLIER_SETS, f"audit-{split}") for v in _judged(n)]
    return [v for v in out if v["episode_id"] in ids]


def apply(split: str) -> None:
    """Verdicts -> ``<split>_overrides.parquet`` (episode_id, start_s, end_s, label, ...).
    A verdict heard in one DAI copy also applies to the other copy at the same show time
    (``copy`` = True). Steps labelled as inserted ads are never overridden by a copy."""
    tl = Timeline()
    ids = set(H.index("all", (split,))["episode_id"].to_list())
    rows = []
    for v in _all_verdicts(split):
        i = v["episode_id"]
        own_dai = v["kind"] == "missed" and "dai" in v.get("info", "")
        for a, b, lab in overrides(v):
            rows.append((i, a, b, lab, v["set"], v["kind"], v["verdict"], False))
            if own_dai:
                continue
            for j in tl.siblings(i, ids):
                ua, ub = tl.to_show(i, a), tl.to_show(i, b)
                rows.append(
                    (
                        j,
                        tl.from_show(j, ua),
                        tl.from_show(j, ub),
                        lab,
                        v["set"],
                        v["kind"],
                        v["verdict"],
                        True,
                    )
                )
    df = pl.DataFrame(
        rows,
        schema=["episode_id", "start_s", "end_s", "label", "set", "kind", "verdict", "copy"],
        orient="row",
    )
    df.write_parquet(AUDIT / f"{split}_overrides.parquet")
    print(df.group_by("set", "kind", "verdict").len().sort("set", "kind", "verdict"))


def promo_backfill(*flags: str) -> None:
    """Before the page had a self-promo button, self-promo was answered *ad* or *partly*
    with a note saying so. Turn those into *selfpromo* (marks and note kept); mixed
    notes (self-promo plus a sponsor read or inserted ad) and *not ad* stay as they are.
    Dry run unless ``--write``; the appended answers are the latest, so they count, and
    the page shows them for review."""
    write = "--write" in flags
    for name in (*EARLIER_SETS, "audit-val", "audit-test"):
        d = L.LABEL_DIR / name
        if not (d / "answers.jsonl").exists():
            continue
        new, mixed = [], []
        for k, v in sorted(L.answers(name).items()):
            note = v.get("note") or ""
            if v.get("verdict") not in ("ad", "partly") or not PROMO_NOTE.search(note):
                continue
            (mixed if MIXED_NOTE.search(note) else new).append(v)
        print(f"== {name}: {len(new)} -> selfpromo, {len(mixed)} mixed (unchanged)")
        for v in new:
            marks = "marks" if v.get("start") is not None or v.get("end") is not None else "-"
            print(f"   {v['id']} {v['verdict']:7s} {marks:5s} {v.get('note')!r}")
        for v in mixed:
            print(f"   mixed {v['id']} {v['verdict']:7s} {v.get('note')!r}")
        if write and new:
            with (d / "answers.jsonl").open("a") as f:
                for v in new:
                    rec = {k: v.get(k) for k in ("id", "start", "end", "note")}
                    rec |= {"verdict": "selfpromo", "t": time.time(), "src": "note-backfill"}
                    rec["was"] = v["verdict"]
                    f.write(json.dumps(rec) + "\n")
    if not write:
        print("dry run: --write appends these")


def status(split: str) -> None:
    name = f"audit-{split}"
    items = [json.loads(x) for x in (L.LABEL_DIR / name / "items.jsonl").read_text().splitlines()]
    ans = L.answers(name)
    counts: dict[tuple[int, str, str], int] = {}
    for it in items:
        k = (it["tier"], it["kind"], (ans.get(it["id"]) or {}).get("verdict") or "todo")
        counts[k] = counts.get(k, 0) + 1
    for k in sorted(counts):
        print(f"  tier {k[0]} {k[1]:8s} {k[2]:8s} {counts[k]}")


if __name__ == "__main__":
    cmd, args = sys.argv[1], sys.argv[2:]
    if cmd == "candidates":
        candidates(*args)
    elif cmd == "add":
        add(*args)
    elif cmd == "prepare":
        prepare(*args)
    elif cmd == "apply":
        apply(*args)
    elif cmd == "status":
        status(*args)
    elif cmd == "promo-backfill":
        promo_backfill(*args)
    else:
        raise SystemExit(__doc__)
