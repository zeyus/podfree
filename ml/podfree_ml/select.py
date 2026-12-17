"""Step 3: pick podcast episodes from the labelled SponsorBlock videos.

A channel counts as a podcast if it is listed in ``configs/channels.yaml``, or if
the heuristics agree: long videos (median of at least 30 min) whose titles often
look like episodes. Channels marked ``exclude: true`` in the YAML are always
skipped. Videos are capped per channel so no single show dominates, and channels
are interleaved so that ``--limit`` takes a diverse sample.
"""

from __future__ import annotations

from dataclasses import dataclass, field

import duckdb
import yaml

from . import paths

PODCAST_TITLE_RE = r"(?i)(podcast|episode|\bep\.?\s*#?\d+|#\s?\d+|\bpod\b|\bfull interview\b)"
# Numbered let's-play/gaming series look episodic but their audio is mostly game
# sound, which isn't useful as podcast "content". A channel with many such titles is
# dropped. Cyrillic and Polish terms are included because these channels were common
# in the dump.
NOT_PODCAST_RE = (
    r"(?i)(gameplay|let'?s play|walkthrough|playthrough|speedrun|minecraft|\bgta\b|fortnite|"
    r"roblox|\bpart\s*\d+|\bчасть\s*\d+|прохождение|\bgame\b.*#\d+|"
    r"►|\bdying light\b|\bprawdziwe życie\b)"
)


@dataclass
class SelectConfig:
    min_duration: float = 20 * 60  # per video
    min_channel_median: float = 30 * 60
    min_title_share: float = 0.3
    max_not_podcast_share: float = 0.15
    min_channel_videos: int = 3
    per_channel: int = 25
    limit: int = 1500
    require_reviewed: bool = True
    seed_channels: set[str] = field(default_factory=set)
    excluded_channels: set[str] = field(default_factory=set)


def load_channels_yaml(path=paths.CHANNELS_YAML) -> tuple[set[str], set[str]]:
    if not path.exists():
        return set(), set()
    data = yaml.safe_load(path.read_text()) or {}
    seeds, excluded = set(), set()
    for ch in data.get("channels") or []:
        cid = ch.get("channel_id")
        if not cid:
            continue
        (excluded if ch.get("exclude") else seeds).add(cid)
    return seeds, excluded


def _sql_str(s: str) -> str:
    return "'" + s.replace("'", "''") + "'"


def _list_sql(values: set[str]) -> str:
    if not values:
        # Not "(NULL)": `x NOT IN (NULL)` is NULL, which would filter out every row.
        return "('')"
    return "(" + ", ".join(_sql_str(v) for v in sorted(values)) + ")"


def channel_stats_sql(cfg: SelectConfig, videos: str, info: str) -> str:
    return f"""
    WITH v AS (
        SELECT v.*, i.channelID, i.title, i.published
        FROM {videos} v JOIN {info} i USING (videoID)
    )
    SELECT channelID,
           count(*) AS n_videos,
           count(*) FILTER (WHERE duration >= {cfg.min_duration} AND n_sponsor >= 1
                            {"AND reviewed" if cfg.require_reviewed else ""}) AS n_eligible,
           median(duration) AS median_duration,
           avg(CASE WHEN regexp_matches(title, {_sql_str(PODCAST_TITLE_RE)}) THEN 1 ELSE 0 END)
               AS title_share,
           avg(CASE WHEN regexp_matches(title, {_sql_str(NOT_PODCAST_RE)}) THEN 1 ELSE 0 END)
               AS not_podcast_share,
           any_value(title) AS example_title,
           channelID IN {_list_sql(cfg.seed_channels)} AS seed
    FROM v GROUP BY channelID
    """


def manifest_sql(cfg: SelectConfig, videos: str, info: str) -> str:
    stats = channel_stats_sql(cfg, videos, info)
    return f"""
    WITH stats AS ({stats}),
    podcast_channels AS (
        SELECT channelID, seed FROM stats
        WHERE channelID NOT IN {_list_sql(cfg.excluded_channels)}
          AND (seed OR (median_duration >= {cfg.min_channel_median}
                        AND title_share >= {cfg.min_title_share}
                        AND not_podcast_share <= {cfg.max_not_podcast_share}
                        AND n_eligible >= {cfg.min_channel_videos}))
    ),
    candidates AS (
        SELECT v.videoID, i.channelID, i.title, i.published, v.duration, v.n_sponsor,
               v.n_selfpromo, v.sponsor_seconds, v.reviewed, p.seed,
               row_number() OVER (PARTITION BY i.channelID
                                  ORDER BY v.reviewed DESC, i.published DESC) AS rank_in_channel
        FROM {videos} v JOIN {info} i USING (videoID) JOIN podcast_channels p USING (channelID)
        WHERE v.duration >= {cfg.min_duration} AND v.n_sponsor >= 1
              {"AND v.reviewed" if cfg.require_reviewed else ""}
    )
    SELECT * EXCLUDE (rank_in_channel), rank_in_channel FROM candidates
    WHERE rank_in_channel <= {cfg.per_channel}
    -- interleave: everyone's 1st episode, then everyone's 2nd, ...; seeds first,
    -- hash for a stable but arbitrary channel order.
    ORDER BY rank_in_channel, seed DESC, hash(channelID)
    LIMIT {cfg.limit}
    """


def run(cfg: SelectConfig, list_channels: int = 0) -> None:
    seeds, excluded = load_channels_yaml()
    cfg.seed_channels |= seeds
    cfg.excluded_channels |= excluded
    con = duckdb.connect()
    videos, info = f"'{paths.VIDEOS_PQ}'", f"'{paths.VIDEO_INFO_PQ}'"
    if list_channels:
        rows = con.execute(
            channel_stats_sql(cfg, videos, info)
            + f"""ORDER BY (median_duration >= {cfg.min_channel_median}
                           AND title_share >= {cfg.min_title_share}
                           AND not_podcast_share <= {cfg.max_not_podcast_share}) DESC,
                           n_eligible DESC
                  LIMIT {list_channels}"""
        ).fetchall()
        print(f"{'channelID':26} {'elig':>5} {'med_min':>7} {'title%':>6}  example title")
        for cid, _n, elig, med, share, _not_share, title, _seed in rows:
            print(f"{cid:26} {elig:5d} {med / 60:7.0f} {share * 100:5.0f}%  {(title or '')[:70]}")
        return
    con.execute(
        f"COPY ({manifest_sql(cfg, videos, info)}) TO '{paths.MANIFEST_PQ}' (FORMAT parquet)"
    )
    n, ch, hours = con.execute(
        f"SELECT count(*), count(DISTINCT channelID), sum(duration) / 3600 FROM '{paths.MANIFEST_PQ}'"
    ).fetchone()
    print(
        f"selected {n:,} episodes from {ch:,} channels ({hours or 0:,.0f} h) -> {paths.MANIFEST_PQ.name}"
    )
