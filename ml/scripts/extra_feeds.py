"""Episodes of shows outside the SponsorBlock pool (Danish, Spanish), from podcast charts.

SponsorBlock has no Danish shows and few Spanish ones. These
episodes come without labels; they get them from a second download in another country
(inserted ads, `dai.py`), listening checks, and the app's ad marks.

    uv run python scripts/extra_feeds.py charts dk,es [200]
        The top podcasts per country -> data/extra/shows.parquet (with feed URLs).
    uv run python scripts/extra_feeds.py download dk:da,es:es [shows] [per_show]
        The latest `per_show` (2) episodes of 15-120 min of the first `shows` (40) charted
        shows of each country whose feed declares that language -> data/extra/audio/<lang>/
        <id>.<ext>, logged in data/extra/downloads.jsonl. Resumable: done and permanently
        failed episodes are skipped.
    uv run python scripts/extra_feeds.py status
    uv run python scripts/extra_feeds.py predict runs/student-conf5/last.pt conf5-last
        Log-mel features (data/extra/features/<id>.npy, kept for training) and the
        model's per-step probabilities -> data/extra/preds/<name>.npz.
    uv run python scripts/extra_feeds.py listen conf5-last extra-1 [per_lang] [langs]
        A listening set (data/labelling/<set>, served by `podfree-ml label-serve --set <set>`):
        per language (da,es), the model's skips at hi 0.95 and its "maybe" questions,
        a few per episode, up to `per_lang` (60) items.
    uv run python scripts/extra_feeds.py widen extra-1 extra-1-wide [60]
        The items of a judged set whose edges were off (*partly*, or a note saying the ad
        runs past the clip) again, with `context` (60) s around each edge.
    uv run python scripts/extra_feeds.py refetch us
        A second copy of every downloaded episode (run from another country) -> data/extra/audio_us/<lang>/<id>.<ext>, logged in
        data/extra/downloads_us.jsonl; compared with the first copy, it gives the
        inserted ads (`align`).
    uv run python scripts/extra_feeds.py align us
        Aligns each episode's two copies (`dai.align_mels`) -> data/extra/dai.parquet
        (id, copy "a" first / "b" = <tag>, start_s, end_s): audio found in only one copy
        is an inserted ad, an exact label. Audio found in both stays *unknown*, not
        content: with no reference length (as in `dai-align`) the same ad in
        both copies can't be told from the show. Copy b's features go to
        data/extra/features_<tag>/ (more ads for training).
    uv run python scripts/extra_feeds.py build conf5-last
        Training labels per 0.5 s step -> data/extra/steps/<id>.npz (labels, origin) and
        data/extra/episodes.parquet (split by show: val shows hold a quarter of each language's
        labelled ad time). Inserted ads (copy a) and listened *ad* are ads; listened *not ad* is
        content. In episodes whose copies differ (inserted ads found), the rest is
        content, except what the model `<preds>` skipped or asked about without
        confirmation (unknown: it may be a host-read ad). Elsewhere (identical copies,
        or no second copy) only listened stretches are labelled: identical copies may
        carry the same ads. `train --extra` adds the train split.
    uv run python scripts/extra_feeds.py score <preds>
        A model's recall / false skips on the val split's labelled steps, per language.
    uv run python scripts/extra_feeds.py apply extra-1
        The set's verdicts -> data/extra/labels.parquet (id, start_s, end_s, label: 0
        content, 1 ad, 2 self-promo; everything else in the episode is unknown).
        *ad*: the candidate (or the marked range); *not ad*: the candidate;
        *partly*: ad between the marks, the candidate's edge where unmarked; nothing
        when unmarked at both ends (only its middle is sure: the middle half);
        *selfpromo*: the candidate or the promo marks. Re-run after more answers.
"""

from __future__ import annotations

import hashlib
import json
import re
import sys
import time
import urllib.parse
from pathlib import Path

import polars as pl

from podfree_ml import paths, rss

EXTRA = paths.DATA / "extra"
SHOWS_PQ = EXTRA / "shows.parquet"
AUDIO = EXTRA / "audio"
LOG = EXTRA / "downloads.jsonl"
MIN_S, MAX_S = 15 * 60, 120 * 60


def charts(countries: str, limit: str = "200") -> None:
    rows = []
    for cc in countries.split(","):
        url = f"https://itunes.apple.com/{cc}/rss/toppodcasts/limit={int(limit)}/json"
        entries = json.loads(rss.http_get(url))["feed"].get("entry", [])
        ids = [e["id"]["attributes"]["im:id"] for e in entries]
        feeds: dict[str, dict] = {}
        for k in range(0, len(ids), 100):
            q = urllib.parse.urlencode({"id": ",".join(ids[k : k + 100]), "country": cc})
            for r in json.loads(rss.http_get(f"https://itunes.apple.com/lookup?{q}"))["results"]:
                if r.get("feedUrl"):
                    feeds[str(r["collectionId"])] = r
            time.sleep(1)
        for rank, e in enumerate(entries):
            i = e["id"]["attributes"]["im:id"]
            r = feeds.get(i)
            rows.append(
                {
                    "country": cc,
                    "rank": rank,
                    "itunes_id": i,
                    "name": e["im:name"]["label"],
                    "genre": e.get("category", {}).get("attributes", {}).get("label", ""),
                    "feed": r["feedUrl"] if r else None,
                }
            )
        print(f"{cc}: {len(entries)} charted, {len(feeds)} with a public feed")
    EXTRA.mkdir(parents=True, exist_ok=True)
    df = pl.DataFrame(rows)
    if SHOWS_PQ.exists():
        old = pl.read_parquet(SHOWS_PQ).filter(~pl.col("country").is_in(df["country"].unique()))
        df = pl.concat([old, df])
    df.write_parquet(SHOWS_PQ)


def _lang(xml: bytes) -> str | None:
    head = xml[:20000].decode("utf-8", "replace")
    x = re.search(r"<language>\s*(?:<!\[CDATA\[)?\s*([A-Za-z]{2})", head)
    return x.group(1).lower() if x else None


def _log() -> dict[str, dict]:
    out: dict[str, dict] = {}
    if LOG.exists():
        for line in LOG.read_text().splitlines():
            r = json.loads(line)
            out[r["id"]] = r
    return out


def _append(rec: dict) -> None:
    with LOG.open("a") as f:
        f.write(json.dumps(rec, ensure_ascii=False) + "\n")


PERMANENT = {"no_episodes", "http_404", "http_403", "http_410"}


def download(spec: str, shows: str = "40", per_show: str = "2") -> None:
    df = pl.read_parquet(SHOWS_PQ).filter(pl.col("feed").is_not_null()).sort("country", "rank")
    log = _log()
    for pair in spec.split(","):
        cc, lang = pair.split(":")
        taken = 0
        for row in df.filter(pl.col("country") == cc).iter_rows(named=True):
            if taken >= int(shows):
                break
            try:
                xml = rss.fetch_feed(row["feed"])
            except Exception as e:  # noqa: BLE001 - a dead feed: next show
                print(f"  feed failed: {row['name']}: {e}")
                continue
            if _lang(xml) != lang:
                continue
            try:
                items = rss.parse_feed(xml)
            except Exception as e:  # noqa: BLE001 - malformed feed: next show
                print(f"  bad feed: {row['name']}: {e}")
                continue
            items = [it for it in items if it.duration and MIN_S <= it.duration <= MAX_S]
            items.sort(key=lambda it: it.published or 0, reverse=True)
            if not items:
                continue
            taken += 1
            for it in items[: int(per_show)]:
                i = hashlib.sha1(f"{row['feed']}\n{it.guid}".encode()).hexdigest()[:12]
                if (
                    log.get(i, {}).get("status") == "ok"
                    or log.get(i, {}).get("status") in PERMANENT
                ):
                    continue
                ext = Path(urllib.parse.urlparse(it.url).path).suffix.lower() or ".mp3"
                if ext not in {".mp3", ".m4a", ".aac", ".ogg", ".opus", ".mp4"}:
                    ext = ".mp3"
                dest = AUDIO / lang / f"{i}{ext}"
                dest.parent.mkdir(parents=True, exist_ok=True)
                rec = {
                    "id": i,
                    "lang": lang,
                    "country": cc,
                    "show": row["name"],
                    "feed": row["feed"],
                    "guid": it.guid,
                    "title": it.title,
                    "url": it.url,
                    "published": it.published,
                    "duration": it.duration,
                    "path": str(dest.relative_to(paths.DATA)),
                    "at": time.time(),
                }
                t0 = time.time()
                try:
                    rss.download_enclosure(it.url, dest)
                    rec |= {
                        "status": "ok",
                        "bytes": dest.stat().st_size,
                        "secs": round(time.time() - t0, 1),
                    }
                except Exception as e:  # noqa: BLE001
                    code = getattr(e, "code", None)
                    rec |= {"status": f"http_{code}" if code else "error", "error": str(e)[:200]}
                    dest.unlink(missing_ok=True)
                _append(rec)
                log[i] = rec
                print(f"  [{lang}] {rec['status']:8} {row['name'][:30]:30} {it.title[:50]}")
        print(f"{cc}/{lang}: {taken} shows")


def status() -> None:
    log = _log()
    if not log:
        print("nothing downloaded")
        return
    df = pl.DataFrame(list(log.values()), infer_schema_length=None)
    print(
        df.group_by("lang", "status")
        .agg(
            pl.len().alias("episodes"),
            pl.col("show").n_unique().alias("shows"),
            (pl.col("duration").sum() / 3600).round(1).alias("hours"),
        )
        .sort("lang", "status")
    )


FEATURES = EXTRA / "features"
PREDS = EXTRA / "preds"


def _ok() -> list[dict]:
    return [r for r in _log().values() if r["status"] == "ok"]


def predict(ckpt: str, name: str) -> None:
    import numpy as np
    import torch

    from podfree_ml import audio
    from podfree_ml import evaluate as E
    from podfree_ml import postprocess as pp
    from podfree_ml.features import FrontendConfig, LogMel, logmel_long
    from podfree_ml.model import load_checkpoint

    device = "cuda" if torch.cuda.is_available() else "cpu"
    model, _ = load_checkpoint(ckpt, map_location=device)
    model.to(device).eval()
    frontend = LogMel(FrontendConfig()).to(device)
    FEATURES.mkdir(parents=True, exist_ok=True)
    PREDS.mkdir(parents=True, exist_ok=True)
    rec: dict[str, np.ndarray] = {}
    eps = _ok()
    for k, r in enumerate(eps):
        f = FEATURES / f"{r['id']}.npy"
        if f.exists():
            mel = np.load(f)
        else:
            try:
                pcm = audio.load(paths.DATA / r["path"])
            except Exception as e:  # noqa: BLE001 - undecodable file: leave it out
                print(f"  cannot decode {r['id']}: {e}")
                continue
            mel = logmel_long(pcm, frontend, device)
            np.save(f.with_suffix(".tmp.npy"), mel)
            f.with_suffix(".tmp.npy").rename(f)
        mel = mel[
            : len(mel) // model.cfg.frontend.frames_per_step * model.cfg.frontend.frames_per_step
        ]
        probs = E.predict(model, mel, device)
        rec[f"probs/{r['id']}"] = probs.astype(np.float32)
        rec[f"energy/{r['id']}"] = pp.frame_energy(mel).astype(np.float16)
        print(f"{k + 1}/{len(eps)} {r['lang']} {r['show'][:30]}", flush=True)
    np.savez(PREDS / f"{name}.npz", **rec)
    print(f"{len(rec) // 2} episodes -> {PREDS / name}.npz")


def listen(name: str, set_name: str, per_lang: str = "60", langs: str = "da,es") -> None:
    import random

    import numpy as np

    from podfree_ml import labelling
    from podfree_ml import postprocess as pp

    f = np.load(PREDS / f"{name}.npz")
    cfg = pp.PostConfig(hi=0.95)
    d = labelling.LABEL_DIR / set_name
    (d / "clips").mkdir(parents=True, exist_ok=True)
    items_path = d / "items.jsonl"
    existing = (
        [json.loads(x) for x in items_path.read_text().splitlines() if x]
        if items_path.exists()
        else []
    )
    have = {(it["episode_id"], round(it["start"], 1)) for it in existing}
    new = []
    for lang in langs.split(","):
        cands = []
        for r in _ok():
            if r["lang"] != lang or f"probs/{r['id']}" not in f.files:
                continue
            probs, en = f[f"probs/{r['id']}"], f[f"energy/{r['id']}"].astype(np.float32)
            segs = [("skip", s) for s in pp.segments(probs, 0.5, cfg, en)]
            segs += [("maybe", s) for s in pp.questions(probs, 0.5, cfg, en)]
            # a few per episode, so many shows get heard
            random.Random(r["id"]).shuffle(segs)
            cands += [
                (r, kind, s)
                for kind, s in segs[:3]
                if (f"x:{r['id']}", round(s.start, 1)) not in have
            ]
        random.Random(0).shuffle(cands)
        for r, kind, sg in cands[: int(per_lang)]:
            iid = f"{len(existing) + len(new):04d}"
            s, e = sg.start, sg.end
            if e - s <= labelling.LONG_S:
                spans = [(s - labelling.CONTEXT_S, e + labelling.CONTEXT_S)]
            else:
                spans = [
                    (s - labelling.CONTEXT_S, s + labelling.EDGE_CLIP_S),
                    (e - labelling.EDGE_CLIP_S, e + labelling.CONTEXT_S),
                ]
            clips = []
            for k, (a, b) in enumerate(spans):
                a = max(0.0, a)
                fname = f"{iid}_{k}.ogg"
                labelling._cut(paths.DATA / r["path"], a, b, d / "clips" / fname)
                clips.append({"file": fname, "t0": a, "t1": b})
            new.append(
                {
                    "id": iid,
                    "source": f"extra-{kind}",
                    "episode_id": f"x:{r['id']}",
                    "show": r["show"],
                    "title": r["title"],
                    "start": s,
                    "end": e,
                    "info": f"{lang}, model {kind} (p {sg.score:.2f})",
                    "clips": clips,
                }
            )
        print(f"{lang}: {len(cands)} candidates, {min(len(cands), int(per_lang))} taken")
    with items_path.open("a") as fh:
        for it in new:
            fh.write(json.dumps(it, ensure_ascii=False) + "\n")
    print(f"{len(new)} new items ({len(existing) + len(new)} in set {set_name!r}) -> {d}")


OUTSIDE = re.compile(r"before|after|earlier|later|past|beyond|extend|continu", re.IGNORECASE)


def widen(src: str, dst: str, context: str = "60") -> None:
    from podfree_ml import labelling

    ctx = float(context)
    ans = labelling.answers(src)
    items = list(
        map(json.loads, (labelling.LABEL_DIR / src / "items.jsonl").read_text().splitlines())
    )
    by_id = {r["id"]: r for r in _ok()}
    d = labelling.LABEL_DIR / dst
    (d / "clips").mkdir(parents=True, exist_ok=True)
    new = []
    for it in items:
        a = ans.get(it["id"], {})
        note = a.get("note") or ""
        if a.get("verdict") != "partly" and not OUTSIDE.search(note):
            continue
        r = by_id[it["episode_id"][2:]]
        s, e = it["start"], it["end"]
        # around both edges; one clip when they are close
        if e - s <= 2 * labelling.EDGE_CLIP_S + 10:
            spans = [(s - ctx, e + ctx)]
        else:
            spans = [(s - ctx, s + labelling.EDGE_CLIP_S), (e - labelling.EDGE_CLIP_S, e + ctx)]
        iid = f"{len(new):04d}"
        clips = []
        for k, (x, y) in enumerate(spans):
            x = max(0.0, x)
            fname = f"{iid}_{k}.ogg"
            labelling._cut(paths.DATA / r["path"], x, y, d / "clips" / fname)
            clips.append({"file": fname, "t0": x, "t1": y})
        was = a.get("verdict", "")
        new.append(
            it
            | {
                "id": iid,
                "source": it["source"] + "-wide",
                "info": f"{it['info']}; before: {was}" + (f" ({note})" if note else ""),
                "clips": clips,
                "from": f"{src}/{it['id']}",
            }
        )
    (d / "items.jsonl").write_text("".join(json.dumps(x, ensure_ascii=False) + "\n" for x in new))
    print(f"{len(new)} items -> {d}")


def refetch(tag: str) -> None:
    log_path = EXTRA / f"downloads_{tag}.jsonl"
    done = set()
    if log_path.exists():
        done = {
            r["id"]
            for r in map(json.loads, log_path.read_text().splitlines())
            if r["status"] == "ok" or r["status"] in PERMANENT
        }
    eps = [r for r in _ok() if r["id"] not in done]
    print(f"{len(done)} done, {len(eps)} to fetch")
    for r in eps:
        first = paths.DATA / r["path"]
        dest = EXTRA / f"audio_{tag}" / r["lang"] / first.name
        dest.parent.mkdir(parents=True, exist_ok=True)
        rec = {"id": r["id"], "path": str(dest.relative_to(paths.DATA)), "at": time.time()}
        try:
            rss.download_enclosure(r["url"], dest)
            rec |= {
                "status": "ok",
                "bytes": dest.stat().st_size,
                "first_bytes": first.stat().st_size,
            }
        except Exception as e:  # noqa: BLE001
            code = getattr(e, "code", None)
            rec |= {"status": f"http_{code}" if code else "error", "error": str(e)[:200]}
            dest.unlink(missing_ok=True)
        with log_path.open("a") as f:
            f.write(json.dumps(rec) + "\n")
        same = rec.get("bytes") == rec.get("first_bytes")
        print(
            f"  [{r['lang']}] {rec['status']:8} {'same size' if same else 'differs  '} {r['show'][:30]}",
            flush=True,
        )


DAI_PQ = EXTRA / "dai.parquet"
MIN_GAP_S, MAX_GAP_S = 5.0, 300.0  # an inserted break; longer gaps are a failed alignment


def align(tag: str) -> None:
    import numpy as np
    import torch

    from podfree_ml import audio, dai
    from podfree_ml.features import FrontendConfig, LogMel, logmel_long

    device = "cuda" if torch.cuda.is_available() else "cpu"
    frontend = LogMel(FrontendConfig()).to(device)
    fb_dir = EXTRA / f"features_{tag}"
    fb_dir.mkdir(parents=True, exist_ok=True)
    second = {
        r["id"]: r
        for r in map(json.loads, (EXTRA / f"downloads_{tag}.jsonl").read_text().splitlines())
        if r["status"] == "ok"
    }
    rows, stats = [], {}
    for r in _ok():
        b = second.get(r["id"])
        fa = FEATURES / f"{r['id']}.npy"
        if b is None or not fa.exists():
            continue
        fb = fb_dir / f"{r['id']}.npy"
        if not fb.exists():
            np.save(fb, logmel_long(audio.load(paths.DATA / b["path"]), frontend, device))
        mel_a, mel_b = np.load(fa), np.load(fb)
        al = dai.align_mels(mel_a, mel_b, device)
        gaps = {w: al.inserted(w) for w in ("a", "b")}
        unshared = max(al.dur_a, al.dur_b) - al.shared
        if not al.runs or al.shared < 0.5 * min(al.dur_a, al.dur_b):
            status = "no_alignment"
        elif not gaps["a"] and not gaps["b"]:
            status = "same"  # no inserted ads, or the same ones in both copies
        elif any(e - s > MAX_GAP_S for g in gaps.values() for s, e in g) or unshared > rss.MAX_DAI:
            status = "suspect"
        else:
            status = "ok"
        stats[(r["lang"], status)] = stats.get((r["lang"], status), 0) + 1
        if status != "ok":
            continue
        for w, g in gaps.items():
            for s, e in g:
                if e - s >= MIN_GAP_S:
                    rows.append(
                        {"id": r["id"], "copy": w if w == "a" else tag, "start_s": s, "end_s": e}
                    )
    df = pl.DataFrame(
        rows,
        schema={"id": pl.String, "copy": pl.String, "start_s": pl.Float64, "end_s": pl.Float64},
    )
    df.write_parquet(DAI_PQ)
    for k in sorted(stats):
        print(k, stats[k])
    print(
        df.join(pl.DataFrame(_ok()).select("id", "lang"), on="id")
        .group_by("lang", "copy")
        .agg(
            pl.len().alias("ads"),
            pl.col("id").n_unique().alias("episodes"),
            ((pl.col("end_s") - pl.col("start_s")).sum() / 60).round(1).alias("min"),
        )
        .sort("lang", "copy")
    )


LABELS_PQ = EXTRA / "labels.parquet"


def apply(set_name: str) -> None:
    from podfree_ml import labelling

    d = labelling.LABEL_DIR / set_name
    items = {it["id"]: it for it in map(json.loads, (d / "items.jsonl").read_text().splitlines())}
    rows = []
    for i, a in labelling.answers(set_name).items():
        it = items.get(i)
        if it is None or not it["episode_id"].startswith("x:"):
            continue
        eid, s, e = it["episode_id"][2:], it["start"], it["end"]
        v = a.get("verdict")
        ms, me = a.get("start"), a.get("end")
        if v == "ad":
            rows.append((eid, ms if ms is not None else s, me if me is not None else e, 1))
        elif v == "not_ad":
            rows.append((eid, s, e, 0))
        elif v == "partly":
            if ms is None and me is None:
                q = (e - s) / 4
                rows.append((eid, s + q, e - q, 1))
            else:
                rows.append((eid, ms if ms is not None else s, me if me is not None else e, 1))
        elif v == "selfpromo":
            ps, pe = a.get("promo_start"), a.get("promo_end")
            rows.append((eid, ps if ps is not None else s, pe if pe is not None else e, 2))
    df = pl.DataFrame(rows, schema=["id", "start_s", "end_s", "label"], orient="row")
    df = df.with_columns(pl.lit(set_name).alias("set"))
    if LABELS_PQ.exists():
        df = pl.concat([pl.read_parquet(LABELS_PQ).filter(pl.col("set") != set_name), df])
    df.write_parquet(LABELS_PQ)
    print(
        df.group_by("set", "label")
        .agg(pl.len(), ((pl.col("end_s") - pl.col("start_s")).sum() / 60).round(1).alias("min"))
        .sort("set", "label")
    )


STEPS = EXTRA / "steps"
EPISODES_PQ = EXTRA / "episodes.parquet"
STEP = 0.5


VAL_SHARE = 0.25
VAL_SHOWS = EXTRA / "val_shows.json"


def _pick_val(df: pl.DataFrame) -> set[str]:
    val: set[str] = set()
    for lang in df["lang"].unique():
        per_show = (
            df.filter(pl.col("lang") == lang).group_by("show").agg(pl.col("ad_s").sum()).rows()
        )
        total = sum(a for _, a in per_show)
        got = 0.0
        for show, a in sorted(per_show, key=lambda x: hashlib.sha1(x[0].encode()).hexdigest()):
            if got >= VAL_SHARE * total:
                break
            val.add(show)
            got += a
    return val


def build(preds: str) -> None:
    import numpy as np

    from podfree_ml import postprocess as pp
    from podfree_ml.dataset import IGNORE, ORIGIN_DAI, ORIGIN_NONE, ORIGIN_SB

    f = np.load(PREDS / f"{preds}.npz")
    dai_df = pl.read_parquet(DAI_PQ).filter(pl.col("copy") == "a")
    gaps: dict[str, list[tuple[float, float]]] = {}
    for i, a, b in dai_df.select("id", "start_s", "end_s").iter_rows():
        gaps.setdefault(i, []).append((a, b))
    heard: dict[str, list[tuple[float, float, int]]] = {}
    for i, a, b, v in (
        pl.read_parquet(LABELS_PQ).sort("set").select("id", "start_s", "end_s", "label").iter_rows()
    ):
        heard.setdefault(i, []).append((a, b, v))
    cfg = pp.PostConfig(hi=0.95)
    STEPS.mkdir(parents=True, exist_ok=True)
    rows = []
    for r in _ok():
        i = r["id"]
        fa = FEATURES / f"{i}.npy"
        if not fa.exists() or f"probs/{i}" not in f.files:
            continue
        n = len(np.load(fa, mmap_mode="r")) // 25

        def sl(a: float, b: float, n: int = n) -> slice:
            return slice(max(0, round(a / STEP)), min(n, round(b / STEP)))

        differs = i in gaps
        lab = np.full(n, 0 if differs else IGNORE, np.int64)
        origin = np.full(n, ORIGIN_NONE, np.int8)
        if differs:
            probs, en = f[f"probs/{i}"], f[f"energy/{i}"].astype(np.float32)
            flagged = pp.segments(probs, STEP, cfg, en) + pp.questions(probs, STEP, cfg, en)
            for sg in flagged:
                lab[sl(sg.start, sg.end)] = IGNORE
        for a, b in gaps.get(i, []):
            lab[sl(a, b)] = 1
            origin[sl(a, b)] = ORIGIN_DAI
        for a, b, v in heard.get(i, []):  # later sets override earlier ones
            k = sl(a, b)
            lab[k] = v
            origin[k] = np.where(
                origin[k] == ORIGIN_DAI, ORIGIN_DAI, ORIGIN_SB if v == 1 else ORIGIN_NONE
            )
        if not (lab != IGNORE).any():
            continue
        np.savez(STEPS / f"{i}.npz", labels=lab, origin=origin)
        rows.append(
            {
                "id": i,
                "lang": r["lang"],
                "show": r["show"],
                "duration": n * STEP,
                "differs": differs,
                "ad_s": float((lab == 1).sum() * STEP),
                "content_s": float((lab == 0).sum() * STEP),
            }
        )
    df = pl.DataFrame(rows)
    # Val: whole shows, in a fixed (hashed) order, until they hold a quarter of the
    # language's labelled ad time. Chosen once and kept in VAL_SHOWS: new labels must
    # not move shows between the splits (a model trained earlier would be scored on
    # shows it was trained on, or the numbers would stop being comparable).
    if VAL_SHOWS.exists():
        val = set(json.loads(VAL_SHOWS.read_text()))
    else:
        val = _pick_val(df)
        VAL_SHOWS.write_text(json.dumps(sorted(val), ensure_ascii=False, indent=1))
    df = df.with_columns(
        pl.when(pl.col("show").is_in(list(val)))
        .then(pl.lit("val"))
        .otherwise(pl.lit("train"))
        .alias("split")
    )
    df.write_parquet(EPISODES_PQ)
    print(
        df.group_by("lang", "split")
        .agg(
            pl.len().alias("episodes"),
            pl.col("show").n_unique().alias("shows"),
            (pl.col("ad_s").sum() / 60).round(1).alias("ad_min"),
            (pl.col("content_s").sum() / 3600).round(1).alias("content_h"),
        )
        .sort("lang", "split")
    )


def score(preds: str) -> None:
    import numpy as np

    from podfree_ml import evaluate as E
    from podfree_ml import postprocess as pp

    f = np.load(PREDS / f"{preds}.npz")
    eps = pl.read_parquet(EPISODES_PQ).filter(pl.col("split") == "val")
    for lang in sorted(eps["lang"].unique()):
        for hi in (0.9, 0.95):
            c = E.Counts()
            for i in eps.filter(pl.col("lang") == lang)["id"]:
                z = np.load(STEPS / f"{i}.npz")
                probs, en = f[f"probs/{i}"], f[f"energy/{i}"].astype(np.float32)
                segs = pp.segments(probs, STEP, pp.PostConfig(hi=hi), en)
                c += E.score(z["labels"], probs, segs, STEP, z["origin"])
            m = c.summary()
            print(
                f"{preds} {lang} val hi {hi}: recall {m['ad_recall']:.3f} (inserted {m['dai_recall']:.3f}, "
                f"listened {m['sb_recall']:.3f}), false {m['false_skip_s_per_h']:.1f} s/h "
                f"over {c.seconds / 3600:.1f} h labelled"
            )


if __name__ == "__main__":
    cmd, *args = sys.argv[1:]
    {
        "charts": charts,
        "download": download,
        "status": status,
        "predict": predict,
        "listen": listen,
        "apply": apply,
        "refetch": refetch,
        "widen": widen,
        "align": align,
        "build": build,
        "score": score,
    }[cmd](*args)
