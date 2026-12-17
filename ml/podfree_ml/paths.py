"""Filesystem layout of the pipeline. Everything under ``ml/data`` is gitignored."""

from __future__ import annotations

import os
from pathlib import Path

ML_ROOT = Path(__file__).resolve().parent.parent
DATA = Path(os.environ.get("PODFREE_DATA", ML_ROOT / "data"))
CONFIGS = ML_ROOT / "configs"

SB_DIR = DATA / "sb"
SPONSOR_TIMES_CSV = SB_DIR / "sponsorTimes.csv"
VIDEO_INFO_CSV = SB_DIR / "videoInfo.csv"
SPONSOR_TIMES_PQ = SB_DIR / "sponsorTimes.parquet"
VIDEO_INFO_PQ = SB_DIR / "videoInfo.parquet"

LABELS_PQ = DATA / "labels.parquet"  # one row per merged segment
VIDEOS_PQ = DATA / "videos.parquet"  # one row per labelled video (canonical duration)
MANIFEST_PQ = DATA / "manifest.parquet"  # selected podcast episodes to download
AUDIO_DIR = DATA / "audio"
DOWNLOAD_LOG = DATA / "downloads.jsonl"  # append-only, one line per attempt
SPLITS_PQ = DATA / "splits.parquet"

CHANNELS_YAML = CONFIGS / "channels.yaml"
