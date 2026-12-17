"""Training audio from podcast RSS feeds.

Many labelled podcast channels also publish the same episodes in an RSS feed.
When an RSS episode's audio has the same duration as the upload that SponsorBlock
labelled (within 1.5 s), it is the same edit and the labels carry
over unchanged. Episodes whose feed inserts dynamic ads differ in length and are
discarded. This audio is also exactly what the app will see.

Steps:
* ``rss-discover``: map labelled channels to podcast feeds. Up to 3 of the
  channel's episode titles are searched in a public podcast directory;
  a feed is accepted when 2 matching episodes agree. Results are cached in
  ``data/rss/discover.jsonl``, and ``rss:`` entries in ``configs/channels.yaml``
  override them;
* ``rss-match``: fetch each feed and match its items to the channel's labelled
  videos by title and date. The feed duration may exceed SponsorBlock's
  ``videoDuration`` by up to ``MAX_DAI`` seconds, because inserted ads only add
  audio. Output: ``data/rss_manifest.parquet``;
* ``download`` fetches the enclosures. A file whose duration matches
  is clean training audio. A longer file most likely has inserted ads, so it is
  kept as a DAI candidate for ``dai.py`` (diffing two downloads labels the
  inserted ads, which SponsorBlock can't).
"""

from __future__ import annotations

import difflib
import email.utils
import hashlib
import json
import re
import time
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path

import duckdb
import polars as pl
import yaml
from defusedxml import ElementTree as ET  # feeds are untrusted XML
from tqdm import tqdm

from . import paths
from .select import SelectConfig, channel_stats_sql

RSS_DIR = paths.DATA / "rss"
DISCOVER_LOG = RSS_DIR / "discover.jsonl"
FEED_CACHE = RSS_DIR / "feeds"
RSS_MANIFEST_PQ = paths.DATA / "rss_manifest.parquet"

USER_AGENT = "podfree-research/0.1 (podcast ad-detection research)"
ITUNES_NS = "{http://www.itunes.com/dtds/podcast-1.0.dtd}"
MAX_DAI = 1200.0  # s; most inserted ad time we expect in one episode
STOPWORDS = {"the", "a", "an", "and", "ep", "episode", "podcast", "with", "w", "ft", "feat", "full"}


def http_get(url: str, timeout: float = 30.0) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def norm_title(t: str) -> str:
    """Lowercase, strip punctuation, emoji, episode numbers and filler words,
    so the same episode titled differently by the uploader and in RSS still matches."""
    t = t.lower()
    t = re.sub(r"^\s*\d+\s*[.):-]\s*", " ", t)  # "68. Title"
    t = re.sub(r"#\s?\d+|\bep\.?\s*\d+|\bepisode\s*\d+", " ", t)
    t = re.sub(r"[^\w ]+", " ", t)  # keep letters of any script
    return " ".join(w for w in t.split() if w not in STOPWORDS)


def title_parts(t: str) -> list[str]:
    """The whole title plus its ``|`` / `` - `` separated parts. Upload titles
    often wrap the episode title with the show name, guest or number."""
    parts = [p.strip() for p in re.split(r"\s[|\-–—]\s|\|", t) if p.strip()]
    return [t, *parts] if len(parts) > 1 else [t]


def _score_norm(a: str, b: str) -> float:
    if not a or not b:
        return 0.0
    s = difflib.SequenceMatcher(None, a, b).ratio()
    ta, tb = a.split(), b.split()
    short, long_ = (ta, tb) if len(ta) <= len(tb) else (tb, ta)
    # every word of a specific (3+ word) title appears in the other one
    if len(short) >= 3 and set(short) <= set(long_):
        s = max(s, 0.9)
    return s


def title_score(a: str, b: str) -> float:
    """Best similarity between any part of ``a`` and any part of ``b``."""
    na = [norm_title(x) for x in title_parts(a)]
    nb = [norm_title(x) for x in title_parts(b)]
    return max(_score_norm(x, y) for x in na for y in nb)


def parse_duration(s: str | None) -> float | None:
    """``itunes:duration`` is seconds or ``[[h:]m:]s``; anything else -> None."""
    if not s:
        return None
    s = s.strip()
    try:
        if ":" not in s:
            return float(s)
        t = 0.0
        for part in s.split(":"):
            t = t * 60 + float(part)
        return t
    except ValueError:
        return None


@dataclass
class FeedItem:
    title: str
    guid: str
    published: float | None
    duration: float | None
    url: str


def parse_feed(xml: bytes) -> list[FeedItem]:
    root = ET.fromstring(xml)
    items = []
    for it in root.iter("item"):
        enc = it.find("enclosure")
        url = enc.get("url") if enc is not None else None
        if not url:
            continue
        pub = it.findtext("pubDate")
        try:
            ts = email.utils.parsedate_to_datetime(pub).timestamp() if pub else None
        except TypeError, ValueError:
            ts = None
        items.append(
            FeedItem(
                title=(it.findtext("title") or "").strip(),
                guid=(it.findtext("guid") or url).strip(),
                published=ts,
                duration=parse_duration(it.findtext(ITUNES_NS + "duration")),
                url=url,
            )
        )
    return items


# ---------------------------------------------------------------------------
# rss-discover
# ---------------------------------------------------------------------------


def _load_discover() -> dict[str, dict]:
    out: dict[str, dict] = {}
    if DISCOVER_LOG.exists():
        for line in DISCOVER_LOG.read_text().splitlines():
            if line.strip():
                rec = json.loads(line)
                out[rec["channelID"]] = rec
    return out


def _yaml_feeds() -> dict[str, str]:
    if not paths.CHANNELS_YAML.exists():
        return {}
    data = yaml.safe_load(paths.CHANNELS_YAML.read_text()) or {}
    return {
        ch["channel_id"]: ch["rss"]
        for ch in data.get("channels") or []
        if ch.get("channel_id") and ch.get("rss") and not ch.get("exclude")
    }


def itunes_episode_search(title: str) -> list[dict]:
    q = urllib.parse.urlencode(
        {"term": title[:200], "media": "podcast", "entity": "podcastEpisode", "limit": 10}
    )
    return json.loads(http_get(f"https://itunes.apple.com/search?{q}")).get("results", [])


def discover_channel(titles: list[str], sleep: float, min_score: float = 0.8) -> dict:
    """Search up to 3 episode titles and accept a feed once 2 agree."""
    votes: dict[str, dict] = {}
    for title in titles[:3]:
        try:
            results = itunes_episode_search(title)
        except Exception as e:  # noqa: BLE001  network/JSON errors: count as no vote
            results = []
            err = str(e)
        else:
            err = None
        time.sleep(sleep)
        best = max(results, key=lambda r: title_score(title, r.get("trackName", "")), default=None)
        if best and best.get("feedUrl") and title_score(title, best["trackName"]) >= min_score:
            v = votes.setdefault(best["feedUrl"], {"n": 0, "name": best.get("collectionName")})
            v["n"] += 1
            if v["n"] >= 2:
                return {"status": "ok", "feed": best["feedUrl"], "name": v["name"]}
        if err and "429" in err:
            return {"status": "rate_limited", "error": err}
    return {"status": "no_match", "votes": {k: v["n"] for k, v in votes.items()}}


def discover(
    limit: int = 1000, sleep: float = 3.0, min_channel_videos: int = 3, retry_misses: bool = False
) -> None:
    """Map candidate channels to podcast feeds (resumable; rate-limited)."""
    RSS_DIR.mkdir(parents=True, exist_ok=True)
    cfg = SelectConfig(min_channel_videos=min_channel_videos)
    con = duckdb.connect()
    videos, info = f"'{paths.VIDEOS_PQ}'", f"'{paths.VIDEO_INFO_PQ}'"
    # Any long-form channel can be a podcast; the feed lookup is the real test,
    # so no title heuristics here.
    chans = con.execute(
        f"""SELECT channelID FROM ({channel_stats_sql(cfg, videos, info)})
            WHERE n_eligible >= {min_channel_videos} AND median_duration >= {cfg.min_duration}
            -- likely podcasts first (episodic titles, long), then by labelled volume
            ORDER BY (title_share >= {cfg.min_title_share}
                      AND median_duration >= {cfg.min_channel_median}) DESC,
                     n_eligible DESC
            LIMIT {limit}"""
    ).fetchall()
    final = ("ok",) if retry_misses else ("ok", "no_match")
    done = {k for k, v in _load_discover().items() if v["status"] in final}
    todo = [c for (c,) in chans if c not in done]
    print(f"{len(chans):,} candidate channels, {len(todo):,} to look up")
    with DISCOVER_LOG.open("a") as log:
        for cid in tqdm(todo, unit="ch"):
            titles = [
                t
                for (t,) in con.execute(
                    f"""SELECT i.title FROM {videos} v JOIN {info} i USING (videoID)
                        WHERE i.channelID = ? AND v.n_sponsor >= 1 AND i.title <> ''
                        ORDER BY i.published DESC LIMIT 3""",
                    [cid],
                ).fetchall()
            ]
            rec = {"channelID": cid, **discover_channel(titles, sleep), "t": time.time()}
            log.write(json.dumps(rec) + "\n")
            log.flush()
            if rec["status"] == "rate_limited":
                print("search rate limit hit; stopping (rerun later to resume)")
                break
    found = sum(1 for v in _load_discover().values() if v["status"] == "ok")
    print(f"{found:,} channels mapped to feeds -> {DISCOVER_LOG}")


# ---------------------------------------------------------------------------
# rss-match
# ---------------------------------------------------------------------------


def fetch_feed(url: str, max_age_s: float = 7 * 86400) -> bytes:
    FEED_CACHE.mkdir(parents=True, exist_ok=True)
    p = FEED_CACHE / (hashlib.sha256(url.encode()).hexdigest()[:24] + ".xml")
    if p.exists() and time.time() - p.stat().st_mtime < max_age_s:
        return p.read_bytes()
    data = http_get(url, timeout=60)
    p.write_bytes(data)
    return data


def match_items(
    videos: list[tuple[str, str, float, float | None]],
    items: list[FeedItem],
    min_score: float = 0.8,
    tol: float = 3.0,
    max_days: float = 45.0,
) -> list[dict]:
    """Pair labelled videos ``(videoID, title, duration, published)`` with feed items.

    A pair needs a title match of at least ``min_score`` and publish dates no more
    than ``max_days`` apart (when both are known). Its ``itunes:duration``, if
    given, must lie in ``[duration - tol, duration + MAX_DAI]``, since inserted ads
    only make a file longer. Each feed item is used at most once.
    """
    from collections import Counter

    normed = [[norm_title(p) for p in title_parts(it.title)] for it in items]
    tokens = [set(" ".join(parts).split()) for parts in normed]
    # Inverted index over words, ignoring words in over 20% of items (the show
    # name, "with", ...). Only items sharing words with a video get the
    # (slow) similarity score.
    df = Counter(t for ts in tokens for t in ts)
    common = {t for t, n in df.items() if n > max(5, 0.2 * len(items))}
    index: dict[str, list[int]] = {}
    for i, ts in enumerate(tokens):
        for t in ts - common:
            index.setdefault(t, []).append(i)
    used: set[int] = set()
    out = []
    for vid, title, vdur, vpub in videos:
        nt = [norm_title(p) for p in title_parts(title)]
        vt = set(" ".join(nt).split()) - common
        if not vt:
            continue
        hits = Counter(i for t in vt for i in index.get(t, ()))
        need = 2 if len(vt) >= 3 else 1
        best, best_s = None, 0.0
        for i, n_shared in hits.items():
            if i in used or n_shared < need:
                continue
            ip = items[i].published
            if vpub and ip and abs(vpub - ip) > max_days * 86400:
                continue
            s = max(_score_norm(x, y) for x in nt for y in normed[i])
            if s > best_s:
                best, best_s = i, s
        if best is None or best_s < min_score:
            continue
        it = items[best]
        if vpub and it.published and abs(vpub - it.published) > max_days * 86400:
            continue
        if it.duration is not None and not (vdur - tol <= it.duration <= vdur + MAX_DAI):
            continue
        used.add(best)
        out.append(
            {
                "videoID": vid,
                "item_title": it.title,
                "item_guid": it.guid,
                "url": it.url,
                "itunes_duration": it.duration,
                "duration": vdur,
                # feed-declared length matches the labelled edit: likely no inserted ads
                "dur_match": it.duration is not None and abs(it.duration - vdur) <= tol,
                "title_score": best_s,
            }
        )
    return out


def match(min_score: float = 0.8) -> None:
    feeds = {k: v["feed"] for k, v in _load_discover().items() if v["status"] == "ok"}
    feeds.update(_yaml_feeds())
    con = duckdb.connect()
    rows = []
    stats = {"feeds": 0, "feed_errors": 0}
    for cid, feed in tqdm(sorted(feeds.items()), unit="feed"):
        try:
            items = parse_feed(fetch_feed(feed))
        except Exception as e:  # noqa: BLE001  broken/moved feeds are common; skip them
            stats["feed_errors"] += 1
            tqdm.write(f"{cid}: feed error {type(e).__name__}: {str(e)[:120]}")
            continue
        stats["feeds"] += 1
        vids = con.execute(
            f"""SELECT v.videoID, i.title, v.duration, i.published
                FROM '{paths.VIDEOS_PQ}' v JOIN '{paths.VIDEO_INFO_PQ}' i USING (videoID)
                WHERE i.channelID = ? AND v.n_sponsor >= 1 AND v.duration >= 600""",
            [cid],
        ).fetchall()
        for m in match_items(vids, items, min_score):
            rows.append({"channelID": cid, "feed": feed, **m})
    df = pl.DataFrame(rows) if rows else pl.DataFrame(schema={"videoID": pl.String})
    if rows:
        # Interleave channels (each one's 1st episode, then 2nd, ...), likely-clean
        # files first, so `download --limit N` takes a diverse sample.
        df = (
            df.with_columns(
                pl.col("dur_match")
                .rank("ordinal", descending=True)
                .over("channelID")
                .alias("rank_in_channel"),
                pl.col("channelID").hash().alias("_h"),
            )
            .sort("rank_in_channel", "_h")
            .drop("_h")
        )
    df.write_parquet(RSS_MANIFEST_PQ)
    hours = df["duration"].sum() / 3600 if rows else 0
    n_match = int(df["dur_match"].sum()) if rows else 0
    print(
        f"{len(df):,} episodes ({hours:,.0f} h) from {stats['feeds']:,} feeds "
        f"({stats['feed_errors']} feed errors); {n_match:,} declare the labelled duration "
        f"-> {RSS_MANIFEST_PQ.name}"
    )


def download_enclosure(
    url: str, dest: Path, timeout: float = 120.0, window: float = 60.0, min_rate: float = 16_384
) -> None:
    """Stream ``url`` to ``dest``. ``timeout`` catches a silent connection; a stuck one that
    still trickles bytes (seen in practice: hours at a few KB/s, while a fresh
    connection gets ~1 MB/s) is caught by ``min_rate`` bytes/s over each ``window``
    seconds, and raises TimeoutError so the caller retries it later."""
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as r, dest.open("wb") as f:
        t0, n = time.monotonic(), 0
        while chunk := r.read(1 << 16):
            f.write(chunk)
            n += len(chunk)
            if (dt := time.monotonic() - t0) >= window:
                if n < min_rate * dt:
                    raise TimeoutError(f"{n / dt / 1024:.1f} KiB/s over {dt:.0f} s")
                t0, n = time.monotonic(), 0


# channelID -> language, for feeds whose <language> tag is wrong
LANG_FIX = {"UChrJ09nCp7pp2pqp0SgJdNQ": "lt"}  # Negyvas Eteris: Lithuanian, declares en


def feed_languages() -> dict[str, str]:
    """videoID -> two-letter language of the show, from its feed's ``<language>`` tag
    (cached feeds only) or ``LANG_FIX``."""
    if not RSS_MANIFEST_PQ.exists():
        return {}
    m = pl.read_parquet(RSS_MANIFEST_PQ, columns=["videoID", "channelID", "feed"])
    by_feed: dict[str, str] = {}
    for feed in m["feed"].unique():
        p = FEED_CACHE / (hashlib.sha256(feed.encode()).hexdigest()[:24] + ".xml")
        if p.exists():
            head = p.read_bytes()[:20000].decode("utf-8", "replace")
            x = re.search(r"<language>\s*(?:<!\[CDATA\[)?\s*([A-Za-z]{2})", head)
            if x:
                by_feed[feed] = x.group(1).lower()
    out = {}
    for vid, ch, feed in m.iter_rows():
        code = LANG_FIX.get(ch) or by_feed.get(feed)
        if code:
            out[vid] = code
    return out
