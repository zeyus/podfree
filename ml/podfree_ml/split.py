"""Step 5: train/val/test split grouped by channel.

The split is a stable hash of the channel ID, so adding more episodes or channels
later never moves an existing channel to another split, and no show appears in
two splits.
"""

from __future__ import annotations

import hashlib

import polars as pl

from . import download, paths

SPLITS = (("train", 80), ("val", 10), ("test", 10))  # percent


def split_for_channel(channel_id: str) -> str:
    bucket = int.from_bytes(hashlib.sha256(channel_id.encode()).digest()[:4], "big") % 100
    acc = 0
    for name, pct in SPLITS:
        acc += pct
        if bucket < acc:
            return name
    raise AssertionError("split percentages must sum to 100")


def run() -> None:
    import duckdb

    # Every successful download, whatever its source.
    ok = [k for k, v in download.load_log().items() if v["status"] == "ok"]
    con = duckdb.connect()
    con.register("ok_ids", pl.DataFrame({"videoID": ok}).to_arrow())
    from .dai import DAI_EPISODES_PQ

    # Clean episodes use the labelled duration; DAI variants their own.
    dai_sql = ""
    if DAI_EPISODES_PQ.exists():
        dai_sql = f"""UNION ALL
            SELECT d.episode_id, d.videoID, i.channelID, d.duration
            FROM '{DAI_EPISODES_PQ}' d JOIN '{paths.VIDEO_INFO_PQ}' i USING (videoID)"""
    df = (
        con.sql(
            f"""SELECT v.videoID AS episode_id, v.videoID, i.channelID, v.duration
                FROM ok_ids JOIN '{paths.VIDEOS_PQ}' v USING (videoID)
                JOIN '{paths.VIDEO_INFO_PQ}' i USING (videoID)
                {dai_sql}"""
        )
        .pl()
        .with_columns(
            pl.col("channelID")
            .map_elements(split_for_channel, return_dtype=pl.String)
            .alias("split")
        )
    )
    df.write_parquet(paths.SPLITS_PQ)
    summary = (
        df.group_by("split")
        .agg(
            pl.len().alias("episodes"),
            pl.col("channelID").n_unique().alias("channels"),
            (pl.col("duration").sum() / 3600).round(1).alias("hours"),
        )
        .sort("split")
    )
    print(summary)
