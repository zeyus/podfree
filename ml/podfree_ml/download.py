"""Step 5: download the podcasts' feed audio and store it as 16 kHz mono Opus.

Resumable: every attempt is appended to ``downloads.jsonl``. A rerun skips episodes
that succeeded or failed permanently (removed, duration mismatch) and retries
transient errors. After ``max_consecutive_errors`` failures in a row the
run stops, because that usually means something is wrong that retrying won't fix.

The audio is for private model training only and is never redistributed.
"""

from __future__ import annotations

import json
import random
import shutil
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from pathlib import Path

import polars as pl
from tqdm import tqdm

from . import audio, paths

PERMANENT = {"ok", "unavailable", "duration_mismatch", "dai_candidate"}
DAI_DIR = paths.DATA / "dai"
SOURCE = "rss"  # in the log; older records can have another


@dataclass
class DownloadConfig:
    limit: int | None = None
    workers: int = 1
    sleep_min: float = 3.0
    sleep_max: float = 10.0
    max_consecutive_errors: int = 8
    duration_tol: float = 1.5
    # only shows in these languages / not in these (feed <language> tag)
    langs: tuple[str, ...] = ()
    exclude_langs: tuple[str, ...] = ()
    # at most this many downloaded episodes per show, counting those already there:
    # more shows, not more of one host's voice and jingles
    per_show: int | None = None
    # only shows whose channel hashes to these splits (``split.split_for_channel``),
    # e.g. ("train",) to grow training data without changing the (audited) val/test sets
    splits: tuple[str, ...] = ()


def load_log(path: Path = paths.DOWNLOAD_LOG) -> dict[str, dict]:
    """Latest log record per videoID."""
    state: dict[str, dict] = {}
    if path.exists():
        for line in path.read_text().splitlines():
            if line.strip():
                rec = json.loads(line)
                state[rec["videoID"]] = rec
    return state


class _Log:
    def __init__(self, path: Path):
        self.path = path
        self.lock = threading.Lock()

    def write(self, rec: dict) -> None:
        rec["t"] = time.time()
        with self.lock, self.path.open("a") as f:
            f.write(json.dumps(rec) + "\n")


def _fetch_rss(url: str, tmpdir: Path) -> Path | dict:
    import urllib.error

    from . import rss

    dest = tmpdir / "enclosure"
    try:
        rss.download_enclosure(url, dest)
    except urllib.error.HTTPError as e:
        status = "unavailable" if e.code in (403, 404, 410) else "error"
        return {"status": status, "error": f"HTTP {e.code}"}
    return dest


def fetch_one(video_id: str, expected: float, cfg: DownloadConfig, url: str) -> dict:
    """Download one episode (the RSS enclosure ``url``), transcode it, and keep it
    only if its duration matches the labelled one."""
    base = {"videoID": video_id, "source": SOURCE}
    out = paths.AUDIO_DIR / f"{video_id}.opus"
    tmpdir = Path(tempfile.mkdtemp(prefix="podfree-dl-", dir=paths.DATA))
    try:
        got = _fetch_rss(url, tmpdir)
        if isinstance(got, dict):
            return {**base, **got}
        audio.transcode(got, out)
        actual = audio.probe_duration(out)
        if not audio.duration_ok(actual, expected, cfg.duration_tol):
            from .rss import MAX_DAI

            if expected < actual <= expected + MAX_DAI:
                # Longer than the labelled edit: probably inserted ads. Keep it as
                # variant "a" for dai.py to diff against a second download.
                dst = DAI_DIR / video_id / "a.opus"
                dst.parent.mkdir(parents=True, exist_ok=True)
                out.rename(dst)
                return {
                    **base,
                    "status": "dai_candidate",
                    "duration": actual,
                    "expected": expected,
                    "url": url,
                }
            out.unlink(missing_ok=True)
            return {**base, "status": "duration_mismatch", "duration": actual, "expected": expected}
        return {
            **base,
            "status": "ok",
            "duration": actual,
            "expected": expected,
            "bytes": out.stat().st_size,
        }
    except Exception as e:  # noqa: BLE001  any network/transcode/probe failure: retry next run
        out.unlink(missing_ok=True)
        return {**base, "status": "error", "error": f"{type(e).__name__}: {e}"[:500]}
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


def handled(log_path: Path = paths.DOWNLOAD_LOG) -> set[str]:
    """Episodes to skip: downloaded from any source, or failed permanently from
    this one."""
    ok: set[str] = set()
    failed: set[str] = set()
    if log_path.exists():
        for line in log_path.read_text().splitlines():
            if not line.strip():
                continue
            rec = json.loads(line)
            if rec["status"] == "ok":
                ok.add(rec["videoID"])
            elif rec["status"] in PERMANENT and rec.get("source") == SOURCE:
                failed.add(rec["videoID"])
    return ok | failed


def ok_videos(log_path: Path = paths.DOWNLOAD_LOG) -> set[str]:
    """Episodes downloaded from any source."""
    out: set[str] = set()
    if log_path.exists():
        for line in log_path.read_text().splitlines():
            if line.strip() and (rec := json.loads(line))["status"] == "ok":
                out.add(rec["videoID"])
    return out


def select_todo(
    manifest: pl.DataFrame,
    done: set[str],
    have: set[str],
    cfg: DownloadConfig,
    languages: dict[str, str] | None = None,
) -> pl.DataFrame:
    """Manifest rows still to download, in manifest order (shows interleaved), after
    the language filter and the per-show cap (``have``: already downloaded)."""
    if cfg.langs or cfg.exclude_langs:
        if languages is None:
            from .rss import feed_languages

            languages = feed_languages()
        lang = pl.col("videoID").replace_strict(languages, default="?")
        if cfg.langs:
            manifest = manifest.filter(lang.is_in(list(cfg.langs)))
        if cfg.exclude_langs:
            manifest = manifest.filter(~lang.is_in(list(cfg.exclude_langs)))
    if cfg.splits:
        from .split import split_for_channel  # split imports this module

        manifest = manifest.filter(
            pl.col("channelID")
            .map_elements(split_for_channel, return_dtype=pl.String)
            .is_in(list(cfg.splits))
        )
    todo = manifest.filter(~pl.col("videoID").is_in(list(done)))
    if cfg.per_show is not None:
        n_have = (
            manifest.filter(pl.col("videoID").is_in(list(have))).group_by("channelID").len("n_have")
        )
        todo = (
            todo.with_row_index("_i")
            .join(n_have, on="channelID", how="left")
            .with_columns(pl.col("n_have").fill_null(0))
            .with_columns(pl.int_range(pl.len()).over("channelID", order_by="_i").alias("_k"))
            .filter(pl.col("n_have") + pl.col("_k") < cfg.per_show)
            .sort("_i")
            .drop("_i", "_k", "n_have")
        )
    return todo


def run(cfg: DownloadConfig) -> None:
    from . import rss

    paths.AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    manifest = pl.read_parquet(rss.RSS_MANIFEST_PQ)
    done = handled()
    todo = select_todo(manifest, done, ok_videos(), cfg)
    if cfg.limit is not None:
        todo = todo.head(cfg.limit)
    print(f"{len(done):,} already handled, {len(todo):,} to download")
    if todo.is_empty():
        return

    log = _Log(paths.DOWNLOAD_LOG)
    consecutive = 0
    stop = threading.Event()
    counts: dict[str, int] = {}

    def task(vid: str, expected: float, url: str) -> dict:
        if stop.is_set():
            return {"videoID": vid, "status": "skipped"}
        time.sleep(random.uniform(cfg.sleep_min, cfg.sleep_max))
        return fetch_one(vid, expected, cfg, url)

    with ThreadPoolExecutor(cfg.workers) as pool, tqdm(total=len(todo), unit="ep") as bar:
        futures = [
            pool.submit(task, r["videoID"], r["duration"], r["url"])
            for r in todo.iter_rows(named=True)
        ]
        for fut in as_completed(futures):
            rec = fut.result()
            bar.update()
            if rec["status"] == "skipped":
                continue
            log.write(rec)
            counts[rec["status"]] = counts.get(rec["status"], 0) + 1
            bar.set_postfix(counts)
            consecutive = consecutive + 1 if rec["status"] == "error" else 0
            if consecutive >= cfg.max_consecutive_errors and not stop.is_set():
                stop.set()
                tqdm.write(f"stopping: {consecutive} errors in a row (last: {rec.get('error')})")
    print("done:", counts)
