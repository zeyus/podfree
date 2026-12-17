"""Step 1: fetch the SponsorBlock database dump and convert it to parquet.

The main server (sponsor.ajay.app) no longer serves CSVs, so this uses public
sb-mirror instances. The dump is CC BY-NC-SA 4.0.
"""

from __future__ import annotations

import shutil
import subprocess
from pathlib import Path

import duckdb

from . import paths

MIRRORS = (
    "https://sb.minibomba.pro/mirror",
    "https://sb.ltn.fi/database",
)

# Only the columns the pipeline uses; typed explicitly so a malformed row can't
# change the inferred schema halfway through a 7 GB file.
SPONSOR_TIMES_COLUMNS = {
    "videoID": "VARCHAR",
    "startTime": "DOUBLE",
    "endTime": "DOUBLE",
    "votes": "INTEGER",
    "locked": "INTEGER",
    "incorrectVotes": "INTEGER",
    "UUID": "VARCHAR",
    "userID": "VARCHAR",
    "timeSubmitted": "BIGINT",
    "views": "BIGINT",
    "category": "VARCHAR",
    "actionType": "VARCHAR",
    "service": "VARCHAR",
    "videoDuration": "DOUBLE",
    "hidden": "INTEGER",
    "reputation": "DOUBLE",
    "shadowHidden": "INTEGER",
    "hashedVideoID": "VARCHAR",
    "userAgent": "VARCHAR",
    "description": "VARCHAR",
}
SPONSOR_TIMES_KEEP = [
    "videoID",
    "startTime",
    "endTime",
    "votes",
    "locked",
    "timeSubmitted",
    "views",
    "category",
    "actionType",
    "service",
    "videoDuration",
    "hidden",
    "shadowHidden",
]

VIDEO_INFO_COLUMNS = {
    "videoID": "VARCHAR",
    "channelID": "VARCHAR",
    "title": "VARCHAR",
    "published": "DOUBLE",
}


def download(table: str, dest: Path, mirrors: tuple[str, ...] = MIRRORS) -> None:
    """Download ``<table>.csv`` with resume support, trying each mirror in turn."""
    if shutil.which("curl") is None:
        raise RuntimeError("curl is required to download the SponsorBlock dump")
    dest.parent.mkdir(parents=True, exist_ok=True)
    last_err: Exception | None = None
    for base in mirrors:
        url = f"{base}/{table}.csv"
        print(f"downloading {url} -> {dest}")
        try:
            subprocess.run(
                [
                    "curl",
                    "-fL",
                    "-C",
                    "-",
                    "--retry",
                    "5",
                    "--retry-delay",
                    "10",
                    "-o",
                    str(dest),
                    url,
                ],
                check=True,
            )
            return
        except subprocess.CalledProcessError as e:
            # curl exits 33 when the server ignores the range request because the
            # file is already complete.
            if e.returncode == 33:
                return
            last_err = e
            print(f"  mirror failed ({e}); trying next")
    raise RuntimeError(f"all mirrors failed for {table}") from last_err


def _read_csv_sql(path: Path, columns: dict[str, str]) -> str:
    cols = ", ".join(f"'{k}': '{v}'" for k, v in columns.items())
    # ignore_errors: a handful of rows have broken quoting in free-text columns.
    return (
        f"read_csv('{path}', header=true, columns={{{cols}}}, quote='\"', escape='\"', "
        f"ignore_errors=true, parallel=true)"
    )


def to_parquet(force: bool = False) -> None:
    con = duckdb.connect()
    con.execute(f"SET temp_directory='{paths.SB_DIR / 'duckdb_tmp'}'")

    if force or not paths.SPONSOR_TIMES_PQ.exists():
        keep = ", ".join(f'"{c}"' for c in SPONSOR_TIMES_KEEP)
        print(f"converting {paths.SPONSOR_TIMES_CSV.name} -> parquet")
        con.execute(
            f"COPY (SELECT {keep} FROM {_read_csv_sql(paths.SPONSOR_TIMES_CSV, SPONSOR_TIMES_COLUMNS)}"
            f" WHERE service = 'YouTube') TO '{paths.SPONSOR_TIMES_PQ}' (FORMAT parquet, COMPRESSION zstd)"
        )
    if force or not paths.VIDEO_INFO_PQ.exists():
        print(f"converting {paths.VIDEO_INFO_CSV.name} -> parquet")
        con.execute(
            f"COPY (SELECT * FROM {_read_csv_sql(paths.VIDEO_INFO_CSV, VIDEO_INFO_COLUMNS)}"
            f" WHERE channelID <> '') TO '{paths.VIDEO_INFO_PQ}' (FORMAT parquet, COMPRESSION zstd)"
        )
    for p in (paths.SPONSOR_TIMES_PQ, paths.VIDEO_INFO_PQ):
        n = con.execute(f"SELECT count(*) FROM '{p}'").fetchone()[0]
        print(f"{p.name}: {n:,} rows")


def run(skip_download: bool = False, force: bool = False) -> None:
    if not skip_download:
        download("videoInfo", paths.VIDEO_INFO_CSV)
        download("sponsorTimes", paths.SPONSOR_TIMES_CSV)
    to_parquet(force=force)
