import json
from collections import Counter

import duckdb
import pyarrow as pa

from podfree_ml import audio, download, select, split


def test_duration_check():
    assert audio.duration_ok(600.0, 601.4)
    assert not audio.duration_ok(600.0, 602.0)


def test_split_is_deterministic_and_roughly_proportional():
    ids = [f"UC{i:022d}" for i in range(5000)]
    a = [split.split_for_channel(c) for c in ids]
    assert a == [split.split_for_channel(c) for c in ids]
    frac = {k: v / len(ids) for k, v in Counter(a).items()}
    assert abs(frac["train"] - 0.8) < 0.03
    assert abs(frac["val"] - 0.1) < 0.02
    assert abs(frac["test"] - 0.1) < 0.02


def test_download_log_latest_record_wins(tmp_path):
    log = tmp_path / "downloads.jsonl"
    log.write_text(
        "\n".join(
            json.dumps(r)
            for r in [
                {"videoID": "a", "status": "error"},
                {"videoID": "a", "status": "ok"},
                {"videoID": "b", "status": "unavailable"},
            ]
        )
    )
    state = download.load_log(log)
    assert state["a"]["status"] == "ok" and state["b"]["status"] == "unavailable"


def _select(cfg):
    con = duckdb.connect()
    vids, info = [], []

    def channel(cid, n, dur, title):
        for i in range(n):
            vid = f"{cid}-{i}"
            vids.append((vid, dur, 1, 0, 60.0, True))
            info.append((vid, cid, title.format(i=i), 1.7e9 + i))

    channel("pod", 30, 3600, "My Show Episode {i}")
    channel("vlog", 30, 3600, "Day in the life {i}")  # long but titles aren't episodic
    channel("short", 30, 600, "Podcast clip #{i}")  # episodic titles but too short
    channel("seed", 2, 1500, "whatever {i}")  # curated seed bypasses heuristics
    channel("blocked", 30, 3600, "Podcast ep {i}")  # excluded in YAML
    con.register(
        "videos",
        pa.table(
            dict(
                zip(
                    [
                        "videoID",
                        "duration",
                        "n_sponsor",
                        "n_selfpromo",
                        "sponsor_seconds",
                        "reviewed",
                    ],
                    map(list, zip(*vids)),
                )
            )
        ),
    )
    con.register(
        "info",
        pa.table(dict(zip(["videoID", "channelID", "title", "published"], map(list, zip(*info))))),
    )
    return con.execute(select.manifest_sql(cfg, "videos", "info")).fetchall()


def test_select_heuristics_seeds_excludes_and_cap():
    cfg = select.SelectConfig(
        per_channel=5, limit=100, seed_channels={"seed"}, excluded_channels={"blocked"}
    )
    rows = _select(cfg)
    by_channel = Counter(r[1] for r in rows)
    assert by_channel == {"pod": 5, "seed": 2}


def test_select_interleaves_channels_under_limit():
    cfg = select.SelectConfig(per_channel=25, limit=4, seed_channels={"seed"})
    rows = _select(cfg)
    # Round 1 takes every channel's first episode; round 2 starts with seeds.
    # "blocked" isn't excluded here, so it qualifies as a podcast.
    assert Counter(r[1] for r in rows) == {"seed": 2, "pod": 1, "blocked": 1}
