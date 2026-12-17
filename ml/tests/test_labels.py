import duckdb
import numpy as np
import pyarrow as pa
import pytest

from podfree_ml import labels

COLS = [
    "videoID",
    "startTime",
    "endTime",
    "votes",
    "locked",
    "category",
    "actionType",
    "service",
    "videoDuration",
    "hidden",
    "shadowHidden",
]


def row(
    vid,
    start,
    end,
    votes=1,
    locked=0,
    category="sponsor",
    action="skip",
    service="YouTube",
    vd=600.0,
    hidden=0,
    shadow=0,
):
    return (vid, start, end, votes, locked, category, action, service, vd, hidden, shadow)


def run(rows):
    con = duckdb.connect()
    table = pa.table({c: [r[i] for r in rows] for i, c in enumerate(COLS)})
    con.register("raw", table)
    seg_sql, vid_sql = labels.build_sql("raw")
    segs = con.execute(seg_sql).fetchall()
    vids = {r[0]: r for r in con.execute(vid_sql).fetchall()}
    return segs, vids


def test_filters_hidden_downvoted_and_irrelevant():
    segs, _ = run(
        [
            row("a", 10, 40),
            row("a", 100, 130, hidden=1),
            row("a", 200, 230, shadow=1),
            row("a", 300, 330, votes=-2),
            row("a", 310, 340, votes=-2, locked=1, category="selfpromo"),  # locked overrides votes
            row("a", 400, 430, category="intro"),
            row("a", 500, 530, action="mute"),
            row("a", 550, 550.5),  # too short
        ]
    )
    assert [(s[1], s[2], s[3]) for s in segs] == [
        (labels.SPONSOR, 10, 40),
        (labels.SELFPROMO, 310, 340),
    ]


def test_overlapping_submissions_keep_best_adjacent_stay_separate():
    segs, _ = run(
        [
            row("a", 10, 40, votes=2),
            row("a", 12, 45, votes=9),  # overlaps, more votes -> wins
            row("a", 45, 70, votes=1),  # touches but doesn't overlap -> separate
            row("a", 11, 39, votes=0, locked=1),  # overlaps, locked beats votes
        ]
    )
    assert [(s[2], s[3]) for s in segs] == [(11, 39), (45, 70)]


def test_conflicting_durations_drop_video_and_zero_duration_is_kept():
    segs, vids = run(
        [
            row("a", 10, 40, vd=600),
            row("a", 100, 130, vd=0),  # legacy submission, kept
            row("b", 10, 40, vd=600),
            row("b", 100, 130, vd=640),  # re-upload: ambiguous -> drop whole video
            row("c", 10, 40, vd=0),  # no known duration at all -> dropped
        ]
    )
    assert {s[0] for s in segs} == {"a"}
    assert set(vids) == {"a"}
    assert vids["a"][1] == pytest.approx(600)


def test_canonical_duration_is_vote_weighted_and_segments_clipped():
    segs, vids = run(
        [
            row("a", 10, 40, vd=600.2, votes=10),
            row("a", 100, 130, vd=600.9, votes=0),  # within tolerance, outvoted
            row("a", 590, 605, vd=600.2, votes=3),  # runs past the end -> clipped
        ]
    )
    assert vids["a"][1] == pytest.approx(600.2)
    assert segs[-1][3] == pytest.approx(600.2)


def test_video_summary_reviewed_flag():
    _, vids = run(
        [
            row("a", 10, 40, votes=0),
            row("b", 10, 40, votes=0),
            row("b", 100, 130, votes=0, locked=1),
        ]
    )
    assert vids["a"][-1] is False
    assert vids["b"][-1] is True


def test_rasterize_priority_and_frame_centres():
    lab = labels.rasterize(
        [(labels.SELFPROMO, 0.0, 3.0), (labels.SPONSOR, 1.0, 2.0)], duration=4.0, hop=0.5
    )
    # frame centres: .25 .75 1.25 1.75 2.25 2.75 3.25 3.75
    np.testing.assert_array_equal(lab, [2, 2, 1, 1, 2, 2, 0, 0])


def test_confuser_segments_filter_quality_category_and_edit(tmp_path, monkeypatch):
    import pyarrow.parquet as pq

    from podfree_ml import paths

    rows = [
        row("a", 0, 30, category="intro"),
        row("a", 100, 120, category="preview", vd=0.0),  # old submission: kept
        row("a", 200, 230, category="sponsor"),  # an ad, not a confuser
        row("a", 300, 310, category="intro", votes=-1),  # downvoted
        row("a", 400, 410, category="intro", hidden=1),
        row("a", 500, 640, category="preview"),  # clipped to the duration
        row("b", 0, 20, category="intro", vd=900.0),  # another edit of the video
        row("c", 0, 20, category="intro"),  # not asked for
    ]
    p = tmp_path / "sponsorTimes.parquet"
    pq.write_table(pa.table({c: [r[i] for r in rows] for i, c in enumerate(COLS)}), p)
    monkeypatch.setattr(paths, "SPONSOR_TIMES_PQ", p)
    got = labels.confuser_segments({"a": 600.0, "b": 600.0})
    assert sorted(got["a"]) == [(0, 30), (100, 120), (500, 600.0)]
    assert "b" not in got and "c" not in got
