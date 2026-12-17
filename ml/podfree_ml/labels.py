"""Step 2: filter SponsorBlock submissions into clean, per-video ad segments.

Policy (also in README):
* keep ``skip`` segments that are not hidden or shadow-hidden and have
  ``votes >= 0`` or ``locked = 1``;
* classes: 1 = ``sponsor``, 2 = ``selfpromo`` + ``interaction`` (0 = content);
* each video gets a canonical duration: the vote-weighted most common
  ``videoDuration`` among its segments. A video whose segments were submitted
  against durations more than ``DURATION_TOL`` apart (re-uploaded or edited) is
  dropped, because its timestamps are ambiguous. Segments with
  ``videoDuration = 0`` (older submissions) are kept if the video has a canonical
  duration;
* overlapping submissions of the same class form a cluster, and only the best
  one is kept (locked first, then votes). This mirrors what the API serves and
  keeps boundaries tight. Adjacent but separate reads stay separate.
"""

from __future__ import annotations

import duckdb
import numpy as np

from . import paths

CONTENT, SPONSOR, SELFPROMO = 0, 1, 2
CLASS_NAMES = ("content", "sponsor", "selfpromo")
CATEGORY_TO_CLASS = {"sponsor": SPONSOR, "selfpromo": SELFPROMO, "interaction": SELFPROMO}
# When classes overlap in time, the earlier class in this tuple wins.
CLASS_PRIORITY = (SPONSOR, SELFPROMO)

DURATION_TOL = 1.5  # seconds
MIN_SEGMENT = 1.0  # seconds; shorter submissions are almost always mistakes
END_OVERFLOW = 10.0  # seconds a segment may run past the end ("until the end") before it's dropped


def build_sql(source: str) -> tuple[str, str]:
    """Return ``(segments_sql, videos_sql)`` reading raw submissions from ``source``.

    ``source`` is a table name or parquet path; exposed so tests can feed a tiny
    in-memory table through the same SQL.
    """
    cases = " ".join(f"WHEN '{k}' THEN {v}" for k, v in CATEGORY_TO_CLASS.items())
    cats = ", ".join(f"'{k}'" for k in CATEGORY_TO_CLASS)
    tol = DURATION_TOL
    common = f"""
    WITH f AS (
        SELECT videoID, startTime AS seg_start, endTime AS seg_end, votes, locked,
               coalesce(videoDuration, 0) AS vd,
               CASE category {cases} END AS cls
        FROM {source}
        WHERE service = 'YouTube' AND actionType = 'skip'
          AND hidden = 0 AND shadowHidden = 0
          AND (votes >= 0 OR locked = 1)
          AND category IN ({cats})
          AND startTime >= 0 AND endTime - startTime >= {MIN_SEGMENT}
    ),
    dur_votes AS (
        SELECT videoID, round(vd) AS d,
               sum(greatest(votes, 0) + 1 + 10 * locked) AS w, median(vd) AS d_exact
        FROM f WHERE vd > 0 GROUP BY videoID, round(vd)
    ),
    canon AS (
        SELECT videoID, arg_max(d_exact, w) AS duration FROM dur_votes GROUP BY videoID
    ),
    conflicted AS (
        SELECT DISTINCT f.videoID FROM f JOIN canon USING (videoID)
        WHERE f.vd > 0 AND abs(f.vd - canon.duration) > {tol}
    ),
    kept AS (
        SELECT f.*, canon.duration FROM f JOIN canon USING (videoID)
        WHERE f.videoID NOT IN (SELECT videoID FROM conflicted)
          AND f.seg_end <= canon.duration + {END_OVERFLOW}
          AND f.seg_start < canon.duration
    ),
    w AS (
        SELECT *, max(seg_end) OVER (
            PARTITION BY videoID, cls ORDER BY seg_start, seg_end
            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prev_end
        FROM kept
    ),
    clustered AS (
        SELECT *, sum(CASE WHEN prev_end IS NULL OR seg_start >= prev_end THEN 1 ELSE 0 END)
            OVER (PARTITION BY videoID, cls ORDER BY seg_start, seg_end
                  ROWS UNBOUNDED PRECEDING) AS cluster
        FROM w
    ),
    best AS (
        SELECT videoID, cls, cluster, any_value(duration) AS duration,
               arg_max(seg_start, (locked, votes, -seg_start)) AS seg_start,
               arg_max(seg_end, (locked, votes, -seg_start)) AS seg_end,
               max(votes) AS votes, max(locked) AS locked, count(*) AS n_submissions
        FROM clustered GROUP BY videoID, cls, cluster
    )
    """
    segments_sql = (
        common
        + """
    SELECT videoID, cls, seg_start, least(seg_end, duration) AS seg_end, votes, locked,
           n_submissions
    FROM best ORDER BY videoID, seg_start
    """
    )
    videos_sql = (
        common
        + f"""
    SELECT videoID, any_value(duration) AS duration,
           count(*) FILTER (WHERE cls = {SPONSOR}) AS n_sponsor,
           count(*) FILTER (WHERE cls = {SELFPROMO}) AS n_selfpromo,
           coalesce(sum(least(seg_end, duration) - seg_start) FILTER (WHERE cls = {SPONSOR}), 0)
               AS sponsor_seconds,
           -- 'reviewed': at least one segment someone else confirmed, so the
           -- unlabelled remainder of the video is more likely really content.
           bool_or(votes >= 1 OR locked = 1) AS reviewed
    FROM best GROUP BY videoID
    """
    )
    return segments_sql, videos_sql


# SponsorBlock categories that sound like ads but are content: show intros and
# "coming up" previews. Training can weight them as hard negatives (confusers).
CONFUSER_CATEGORIES = ("intro", "preview")


def confuser_segments(durations: dict[str, float]) -> dict[str, list[tuple[float, float]]]:
    """SponsorBlock ``intro``/``preview`` spans per videoID (labelled timeline), with the
    ad labels' quality filter. ``durations``: videoID -> our duration; submissions made
    against a different edit (``videoDuration`` off by more than ``DURATION_TOL``) are
    dropped. Overlapping submissions are kept: callers take the union."""
    if not durations:
        return {}
    import polars as pl

    vids = pl.DataFrame({"videoID": list(durations), "duration": list(durations.values())})
    cats = ", ".join(f"'{c}'" for c in CONFUSER_CATEGORIES)
    con = duckdb.connect()
    con.register("vids", vids)
    rows = con.execute(
        f"""
        SELECT t.videoID, t.startTime, least(t.endTime, v.duration)
        FROM '{paths.SPONSOR_TIMES_PQ}' t JOIN vids v USING (videoID)
        WHERE t.service = 'YouTube' AND t.actionType = 'skip'
          AND t.hidden = 0 AND t.shadowHidden = 0
          AND (t.votes >= 0 OR t.locked = 1)
          AND t.category IN ({cats})
          AND t.startTime >= 0 AND t.endTime - t.startTime >= {MIN_SEGMENT}
          AND t.startTime < v.duration
          AND (coalesce(t.videoDuration, 0) = 0
               OR abs(t.videoDuration - v.duration) <= {DURATION_TOL})
        """
    ).fetchall()
    out: dict[str, list[tuple[float, float]]] = {}
    for vid, a, b in rows:
        out.setdefault(vid, []).append((a, b))
    return out


def run() -> None:
    con = duckdb.connect()
    con.execute(f"SET temp_directory='{paths.DATA / 'duckdb_tmp'}'")
    seg_sql, vid_sql = build_sql(f"'{paths.SPONSOR_TIMES_PQ}'")
    con.execute(f"COPY ({seg_sql}) TO '{paths.LABELS_PQ}' (FORMAT parquet, COMPRESSION zstd)")
    con.execute(f"COPY ({vid_sql}) TO '{paths.VIDEOS_PQ}' (FORMAT parquet, COMPRESSION zstd)")
    n_seg = con.execute(f"SELECT count(*) FROM '{paths.LABELS_PQ}'").fetchone()[0]
    n_vid = con.execute(f"SELECT count(*) FROM '{paths.VIDEOS_PQ}'").fetchone()[0]
    print(
        f"{n_seg:,} segments across {n_vid:,} videos -> {paths.LABELS_PQ.name}, {paths.VIDEOS_PQ.name}"
    )


def rasterize(
    segments: list[tuple[int, float, float]] | np.ndarray,
    duration: float,
    hop: float = 0.5,
) -> np.ndarray:
    """Per-frame class labels (frame i covers ``[i*hop, (i+1)*hop)``, labelled by its centre).

    ``segments`` holds ``(cls, start, end)``. Where classes overlap, ``CLASS_PRIORITY``
    decides.
    """
    n = int(np.ceil(duration / hop))
    labels = np.zeros(n, dtype=np.int64)
    centres = (np.arange(n) + 0.5) * hop
    for cls in reversed(CLASS_PRIORITY):  # lowest priority first, so higher overwrites
        for c, s, e in segments:
            if int(c) == cls:
                labels[(centres >= s) & (centres < e)] = cls
    return labels
