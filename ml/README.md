# podfree-ml

Training pipeline for Podfree's on-device podcast ad detector.

Labels come from the [SponsorBlock](https://sponsor.ajay.app) database (CC BY-NC-SA 4.0).
Training audio is the podcasts' own RSS feed audio, matched to the uploads SponsorBlock labelled.
It is used for private research only and is never redistributed. Because of the licence, models trained here are non-commercial.

## Setup

```sh
melos run ml:setup           # = uv --directory ml sync: uv-managed CPython 3.14, torch on ROCm 10 (gfx1102)
melos run ml:test            # unit tests (labels, selection, model/ONNX parity, DAI alignment)
```

`MIOPEN_FIND_MODE=FAST` is set by default (see `cli.py`). Without it, ROCm benchmarks every convolution again for each new input shape, which stalls training for minutes.

## Data pipeline

Run `melos run ml:data` for all steps, or run each `melos run ml:<step>` on its own. Every step is resumable.
Outputs go to `ml/data/`, which is gitignored.

| # | step | what it does | output |
|---|------|--------------|--------|
| 1 | `sb-dump` | SponsorBlock dump from a mirror (about 8 GB) | `data/sb/*.parquet` |
| 2 | `labels` | filter and merge submissions; canonical duration per video | `labels.parquet`, `videos.parquet` |
| 3 | `rss-discover` | map labelled channels to podcast feeds (episode title search; 2 matching episodes must agree) | `rss/discover.jsonl` |
| 4 | `rss-match` | match feed items to labelled videos by title and date | `rss_manifest.parquet` |
| 5 | `download` | fetch enclosures; keep a file if its duration matches the labelled edit (±1.5 s); longer files become **DAI candidates** | `audio/`, `downloads.jsonl`, `dai/<id>/a.opus` |
| 6 | `dai-fetch` | second download of each DAI candidate | `dai/<id>/b.opus` |
| 7 | `dai-align` | diff the two downloads; label the inserted ads | `dai_labels.parquet`, `audio/<id>~a.opus`, `~b` |
| 8 | `adlib-search` | search every download for the ads step 7 found (ad fingerprint library) | `adlib_matches.parquet` |
| 9 | `adlib-label` | label DAI candidates whose extra audio is all known ads, without a varied second download | appends to the step 7 outputs |
| 10 | `split` | train/val/test split by a hash of the channel (no show in two splits) | `splits.parquet` |
| 11 | `features` | log-mel (64 bands, 50 fps), fp16, about 23 MB per hour | `features/*.npy` |

### Why RSS feeds, and how inserted ads get labelled

- **Clean episodes.** When a feed file is as long as the upload SponsorBlock labelled, it's the same edit. In tests this held to 0.1 s, so the labels carry over unchanged.
- **Dynamically inserted ads (DAI).** Hosts stitch ads into feed audio per request, often targeted by region and time, and SponsorBlock never labels them. `dai-align` aligns two downloads of the same episode with gain-insensitive spectral fingerprints. Audio found in both files is the episode; audio found in only one is an inserted ad, and that label is exact. Joining the shared audio must reproduce the labelled duration (±2 s). Only then are SponsorBlock's host-read labels mapped onto both files, so identical ads in both downloads can never be mislabelled as content. To get more variety, run `dai-fetch` hours later.

### Ad fingerprint library

Multinational campaigns run the same spot across regions and shows, often as byte-identical files. `adlib-search` cuts every inserted ad from step 7 into 6 s windows and searches all downloads for them. The fingerprints are time differences of the log-mel spectrum at 10 fps, so a show's EQ, gain and long-term spectrum cancel out. On real data, unrelated audio never scored above 0.33 and repeats scored 0.8–1.0 (threshold 0.55). At least 3 windows (about 10 s) must chain at one offset. Edges are placed per frame (0.1 s) from where the two fingerprints stop agreeing, not at the window edges, because a library segment often holds a whole break of several spots. Against the diff labels (each episode's own ads left out of the library): precision 0.99, recall 0.82, median edge error 0.1 s.

`adlib-label` then treats a DAI candidate like a diffed pair: the hits are the inserted ads and the rest is the episode. It's labelled only if the rest matches the labelled duration (±2 s). This also recovers pairs rejected as `no_variation` (both downloads carried the same ads). Matches record `trusted` (a different show, or more than 60 s from either end), because shows reuse their own intro music. Labelling uses every hit, because the duration check rejects any that cover the episode.

## Label policy

- Only `actionType=skip`, `hidden=0`, `shadowHidden=0`, and (`votes >= 0` or `locked = 1`).
- Classes: `0 = content`, `1 = sponsor` (paid reads and inserted ads), `2 = selfpromo` (self-promotion and `interaction` reminders).
- Overlapping submissions of the same class keep the best one (locked first, then votes). Where `sponsor` overlaps `selfpromo`, `sponsor` wins.
- Canonical duration per video: the vote-weighted `videoDuration`. Videos whose segments were submitted against durations more than 1.5 s apart are dropped as ambiguous.
- Steps within 1 s of a label boundary are left out of the loss, because SponsorBlock boundaries are only accurate to about a second.

## Model

`encoder.onnx` produces one vector per 0.5 s step:
- a learned embedding of the log-mel spectrogram, from one of two encoders:
  - `cnn` (about 76k parameters): a depthwise-separable CNN, receptive field under 2 steps;
  - `student` (1.8M parameters): a small transformer distilled from whisper-tiny's
    encoder (`scripts/distill.py`). It attends within fixed 30 s windows aligned to the
    episode start, as whisper does, and carries the speech content that host-read ads
    need. Build a detector around one with `train --student runs/<distill-run>/student.pt`;
- explicit acoustic markers: band spectrum, loudness and loudness dynamics.

It also outputs the log energy of each 20 ms frame, which is used to snap segment boundaries
into pauses.

`sequence.onnx` (a non-causal dilated TCN, about 8.5 min receptive field) classifies every step of the whole episode. It sees the explicit markers **relative to the episode mean**: louder than usual, a different voice or mic, less dynamic. That makes them independent of the show's mastering. The front-end is a fixed DFT-as-conv, so the ONNX graphs contain only basic ops (Conv, MatMul, Log, …) that tract and onnxruntime both support.

```sh
melos run ml:train                                   # end-to-end on 4-12 min crops
melos run ml:train:seq -- --init runs/e2e-tcn/best.pt # optional: sequence model on whole episodes
# student encoder: sequence model on frozen student features, then fine-tune everything
uv run podfree-ml train --stage seq --student runs/distill-1/student.pt --name student-seq1
uv run podfree-ml train --init runs/student-seq1/best.pt --name student-e2e1
# short whole-episode recalibration; SponsorBlock intro/preview steps (content that
# sounds like an ad) weighted 10x in the loss -> the current best, student-conf1
uv run podfree-ml train --stage seq --init runs/student-e2e1/last.pt --confuser-weight 10 \
    --epochs 3 --steps-per-epoch 150 --lr 3e-4 --name student-conf1
melos run ml:evaluate -- runs/e2e-tcn/best.pt
melos run ml:export -- runs/e2e-tcn/best.pt           # ONNX + streaming parity check -> app/assets/models
```

The app runs these graphs with the Rust core (`app/rust`). Its golden tests compare against this
code, so after changing the front-end, model export or `postprocess.py`, run
`melos run rust:golden` and then `melos run rust:test`.

Evaluation reports **ad recall** (share of ad time skipped) and **false skip** (seconds of content skipped per hour; target under 10). It also sweeps the start threshold. The checkpoint kept as "best" maximises recall subject to the false-skip target.
