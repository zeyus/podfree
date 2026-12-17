"""Offline transcripts: whisper-tiny over
fixed 30 s chunks of every English split episode, with segment timestamps ->
``data/transcripts/<episode>.json``: ``[[start_s, end_s, text], ...]``.

Used offline only, as a second view (text) on the audio, to find ads that SponsorBlock
did not label. Nothing here runs on the device.

The weights are the local ``data/models/whisper-tiny``; the tokenizer is whisper's
``tokenizer.json`` (already on disk in the faster-whisper-tiny snapshot of the HF cache,
the same vocabulary). Run offline:

  HF_HUB_OFFLINE=1 uv run --group speech --inexact python scripts/transcribe.py [lang] [batch]
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path

import polars as pl
import torch

from podfree_ml import audio, paths

OUT = Path("data/transcripts")
W = "data/models/whisper-tiny"
TOKENIZER = Path.home() / (
    ".cache/huggingface/hub/models--Systran--faster-whisper-tiny/snapshots/"
    "d90ca5fe260221311c53c58e660288d3deb8d356/tokenizer.json"
)
CH = 480_000  # 30 s at 16 kHz
TS0 = 50364  # <|0.00|>; timestamp tokens count 0.02 s each
EOT = 50257


def segments(ids: list[int], offset: float, tok) -> list[list]:
    """Token ids of one chunk -> ``[start, end, text]`` segments (seconds)."""
    out, start, text = [], None, []
    for t in ids:
        if t >= TS0:
            ts = offset + (t - TS0) * 0.02
            if start is None:
                start = ts
            else:
                s = tok.decode(text).strip()
                if s:
                    out.append([round(start, 2), round(ts, 2), s])
                start, text = None, []
        elif t < EOT:
            text.append(t)
    if start is not None and text:  # unterminated: runs to the chunk's end
        s = tok.decode(text).strip()
        if s:
            out.append([round(start, 2), round(offset + 30.0, 2), s])
    return out


def main(lang: str = "en", batch: int = 32) -> None:
    from tokenizers import Tokenizer
    from transformers import WhisperFeatureExtractor, WhisperForConditionalGeneration

    tok = Tokenizer.from_file(str(TOKENIZER))
    fe = WhisperFeatureExtractor.from_pretrained(W)
    model = WhisperForConditionalGeneration.from_pretrained(W).to("cuda").eval().half()
    OUT.mkdir(parents=True, exist_ok=True)
    idx = pl.read_parquet("data/bench/index.parquet").filter(pl.col("lang").str.starts_with(lang))
    order = {"val": 0, "test": 1, "train": 2}
    ids = sorted(idx.select("episode_id", "split").iter_rows(), key=lambda r: order[r[1]])
    t0, done_s = time.time(), 0.0
    for k, (i, split) in enumerate(ids):
        dst = OUT / f"{i}.json"
        if dst.exists():
            continue
        wav = audio.load(paths.AUDIO_DIR / f"{i}.opus")
        n_ch = -(-len(wav) // CH)
        chunks = [wav[a * CH : (a + 1) * CH] for a in range(n_ch)]
        segs: list[list] = []
        for a in range(0, n_ch, batch):
            x = fe(chunks[a : a + batch], sampling_rate=16000, return_tensors="pt")
            feats = x.input_features.to("cuda").half()
            with torch.no_grad():
                seqs = model.generate(
                    feats, language="en", task="transcribe", return_timestamps=True
                )
            for b, s in enumerate(seqs.tolist()):
                segs += segments(s, (a + b) * 30.0, tok)
        dst.write_text(json.dumps(segs))
        done_s += len(wav) / 16000
        el = time.time() - t0
        print(
            f"{k + 1}/{len(ids)} {split} {i}: {len(segs)} segments; "
            f"{done_s / 3600:.1f} h audio in {el / 60:.1f} min ({done_s / el:.0f}x)",
            flush=True,
        )


if __name__ == "__main__":
    main(*sys.argv[1:2], *(int(x) for x in sys.argv[2:3]))
