"""``podfree-ml`` command line: one subcommand per pipeline step (see README)."""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

# ROCm: by default MIOpen benchmarks every conv for each new input shape, which
# stalls training for minutes whenever the crop or episode length changes.
# FAST uses its heuristics for unseen shapes. Override by setting it yourself.
os.environ.setdefault("MIOPEN_FIND_MODE", "FAST")


def main(argv: list[str] | None = None) -> None:
    p = argparse.ArgumentParser(prog="podfree-ml", description=__doc__)
    sub = p.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("sb-dump", help="download the SponsorBlock dump and convert to parquet")
    s.add_argument("--skip-download", action="store_true", help="only convert existing CSVs")
    s.add_argument("--force", action="store_true", help="re-convert even if parquet exists")

    sub.add_parser("labels", help="filter and merge segments into labels.parquet / videos.parquet")

    s = sub.add_parser("select", help="choose podcast episodes -> manifest.parquet")
    s.add_argument("--limit", type=int, default=1500)
    s.add_argument("--per-channel", type=int, default=25)
    s.add_argument("--min-duration-min", type=float, default=20)
    s.add_argument("--include-unreviewed", action="store_true")
    s.add_argument(
        "--list-channels",
        type=int,
        default=0,
        metavar="N",
        help="print the top N candidate channels (for curating channels.yaml) and exit",
    )

    s = sub.add_parser("download", help="fetch the matched episodes' feed audio (resumable)")
    s.add_argument("--limit", type=int)
    s.add_argument("--workers", type=int, default=3)
    s.add_argument("--sleep-min", type=float, default=3.0)
    s.add_argument("--sleep-max", type=float, default=10.0)
    s.add_argument("--lang", help="only shows in these languages, e.g. es,pt")
    s.add_argument("--exclude-lang", help="skip shows in these languages, e.g. en")
    s.add_argument(
        "--per-show",
        type=int,
        help="at most this many episodes per show, counting those already downloaded",
    )
    s.add_argument(
        "--split",
        help="only shows whose channel falls in these splits, e.g. train",
    )

    s = sub.add_parser("rss-discover", help="map labelled channels to podcast RSS feeds")
    s.add_argument("--limit", type=int, default=1000, help="max channels to look up")
    s.add_argument("--sleep", type=float, default=3.0, help="seconds between search requests")
    s.add_argument("--retry-misses", action="store_true", help="look up no_match channels again")

    sub.add_parser("rss-match", help="match feed items to labelled videos -> rss_manifest.parquet")

    s = sub.add_parser("dai-fetch", help="second download of DAI candidates (variant b)")
    s.add_argument("--limit", type=int)

    s = sub.add_parser("dai-align", help="diff DAI variants -> labelled episodes")
    s.add_argument("--device")

    s = sub.add_parser("adlib-search", help="search all downloads for known inserted ads")
    s.add_argument("--limit", type=int)
    s.add_argument("--device")

    sub.add_parser("adlib-label", help="label DAI candidates whose extra audio is all known ads")

    s = sub.add_parser("label-prepare", help="cut clips of candidate ads for listening checks")
    s.add_argument("--source", choices=["dai", "adlib", "model"], required=True)
    s.add_argument("--ckpt", type=Path, help="checkpoint, for --source model")
    s.add_argument(
        "--lang", help="comma-separated feed languages to keep, e.g. en,da,es (default: all)"
    )
    s.add_argument("--set", required=True, help="name of the labelling set")
    s.add_argument("-n", type=int, default=30, help="candidates to add")
    s.add_argument("--seed", type=int, default=0)

    s = sub.add_parser("label-serve", help="serve the listening page on 127.0.0.1")
    s.add_argument("--set", required=True)
    s.add_argument("--port", type=int, default=8765)

    s = sub.add_parser("label-summary", help="count the answers in a labelling set")
    s.add_argument("--set", required=True)

    sub.add_parser("split", help="channel-grouped train/val/test split -> splits.parquet")

    s = sub.add_parser(
        "features", help="decode downloaded audio to log-mel .npy (GPU if available)"
    )
    s.add_argument("--limit", type=int)
    s.add_argument("--device")

    s = sub.add_parser("train", help="train the ad detector (stage e2e, then optionally seq)")
    s.add_argument(
        "--resume",
        action="store_true",
        help="continue the paused or interrupted run --name from runs/<name>/state.pt, "
        "with its saved config (other options are ignored)",
    )
    s.add_argument("--name", default=None, help="run name under ml/runs/ (default: <stage>-<seq>)")
    s.add_argument("--stage", choices=["e2e", "seq"], default="e2e")
    s.add_argument("--seq", choices=["tcn", "gru"], default="tcn")
    s.add_argument("--init", help="checkpoint to start from (stage seq: this or --student)")
    s.add_argument(
        "--student",
        help="scripts/distill.py checkpoint: build the detector around this distilled encoder",
    )
    s.add_argument(
        "--encoder-lr-scale",
        type=float,
        default=0.1,
        help="e2e: lr multiplier for a pretrained (student) encoder",
    )
    s.add_argument(
        "--extra",
        action="store_true",
        help="also train on the Danish/Spanish shows of data/extra (scripts/extra_feeds.py build)",
    )
    s.add_argument(
        "--confuser-weight",
        type=float,
        default=1.0,
        help="stage seq: loss weight of SponsorBlock intro/preview steps (content that "
        "sounds like an ad)",
    )
    s.add_argument(
        "--ignore-spans",
        type=Path,
        help="stage seq: parquet of (episode_id, start, end) step spans whose content "
        "steps are ignored (likely unlabelled ads, scripts/text_ads.py spans)",
    )
    s.add_argument("--epochs", type=int, default=30)
    s.add_argument("--steps-per-epoch", type=int, default=300)
    s.add_argument("--batch", type=int, default=12)
    s.add_argument("--crop-min", type=float, default=4.0, help="minutes")
    s.add_argument("--crop-max", type=float, default=12.0, help="minutes")
    s.add_argument("--lr", type=float, default=2e-3)
    s.add_argument("--workers", type=int, default=6)
    s.add_argument("--no-amp", action="store_true")
    s.add_argument("--seed", type=int, default=0)
    s.add_argument(
        "--hard-negatives",
        type=Path,
        help="mine-negatives parquet: place some crops on a checkpoint's false skips",
    )
    s.add_argument("--hard-bias", type=float, default=0.25, help="share of hard-negative crops")
    s.add_argument(
        "--target",
        choices=["all", "dai"],
        default="all",
        help="dai: inserted ads only (host-read SponsorBlock spans ignored)",
    )
    s.add_argument("--device")

    s = sub.add_parser(
        "mine-negatives",
        help="a checkpoint's confident false skips on train -> hard_negatives.parquet",
    )
    s.add_argument("ckpt", type=Path)
    s.add_argument("--hi", type=float, default=0.9, help="start threshold")
    s.add_argument("--min-s", type=float, default=5.0, help="shortest span, seconds")
    s.add_argument("--device")

    s = sub.add_parser("evaluate", help="metrics for a checkpoint on one or more splits")
    s.add_argument("ckpt", type=Path)
    s.add_argument("--splits", nargs="+", default=["val", "test"])
    s.add_argument("--out", type=Path, help="write metrics JSON here")
    s.add_argument("--target", choices=["all", "dai"], default="all")
    s.add_argument("--device")

    s = sub.add_parser(
        "baseline", help="fit and evaluate the stats-only baseline (no learned embedding)"
    )
    s.add_argument("--splits", nargs="+", default=["val", "test"])
    s.add_argument("--out", type=Path, help="metrics JSON (default: runs/stats-baseline)")
    s.add_argument("--device")

    s = sub.add_parser("export", help="export a checkpoint to ONNX (+ parity check)")
    s.add_argument("ckpt", type=Path)
    s.add_argument("--install", action="store_true", help="copy into app/assets/models")
    s.add_argument("--hi", type=float, help="operating point: post-processing start threshold")

    s = sub.add_parser("golden", help="write golden fixtures for the Rust core's tests")
    s.add_argument("--out", type=Path, help="default: app/rust/tests/fixtures")

    a = p.parse_args(argv)
    # Imports are deferred so `--help` stays fast (torch/duckdb are heavy).
    if a.cmd == "sb-dump":
        from . import sb_dump

        sb_dump.run(skip_download=a.skip_download, force=a.force)
    elif a.cmd == "labels":
        from . import labels

        labels.run()
    elif a.cmd == "select":
        from . import select

        cfg = select.SelectConfig(
            limit=a.limit,
            per_channel=a.per_channel,
            min_duration=a.min_duration_min * 60,
            require_reviewed=not a.include_unreviewed,
        )
        select.run(cfg, list_channels=a.list_channels)
    elif a.cmd == "download":
        from . import download

        download.run(
            download.DownloadConfig(
                limit=a.limit,
                workers=a.workers,
                sleep_min=a.sleep_min,
                sleep_max=a.sleep_max,
                source=a.source,
                langs=tuple(a.lang.split(",")) if a.lang else (),
                exclude_langs=tuple(a.exclude_lang.split(",")) if a.exclude_lang else (),
                per_show=a.per_show,
                splits=tuple(a.split.split(",")) if a.split else (),
            )
        )
    elif a.cmd == "rss-discover":
        from . import rss

        rss.discover(limit=a.limit, sleep=a.sleep, retry_misses=a.retry_misses)
    elif a.cmd == "rss-match":
        from . import rss

        rss.match()
    elif a.cmd == "dai-fetch":
        from . import dai

        dai.run_fetch(limit=a.limit)
    elif a.cmd == "dai-align":
        from . import dai

        dai.run_align(device=a.device)
    elif a.cmd == "adlib-search":
        from . import adlib

        adlib.run_search(device=a.device, limit=a.limit)
    elif a.cmd == "adlib-label":
        from . import adlib

        adlib.run_label()
    elif a.cmd == "label-prepare":
        from . import labelling

        langs = set(a.lang.split(",")) if a.lang else None
        labelling.prepare(a.source, a.set, a.n, a.seed, a.ckpt, langs)
    elif a.cmd == "label-serve":
        from . import labelling

        labelling.serve(a.set, a.port)
    elif a.cmd == "label-summary":
        from . import labelling

        labelling.summary(a.set)
    elif a.cmd == "split":
        from . import split

        split.run()
    elif a.cmd == "features":
        from . import features

        features.extract(device=a.device, limit=a.limit)
    elif a.cmd == "train":
        from . import train

        cfg = train.TrainConfig(
            name=a.name or f"{a.stage}-{a.seq}",
            stage=a.stage,
            seq=a.seq,
            init=a.init,
            epochs=a.epochs,
            steps_per_epoch=a.steps_per_epoch,
            batch=a.batch,
            crop_min=a.crop_min,
            crop_max=a.crop_max,
            lr=a.lr,
            workers=a.workers,
            amp=not a.no_amp,
            seed=a.seed,
            hard_negatives=str(a.hard_negatives) if a.hard_negatives else None,
            hard_bias=a.hard_bias,
            target=a.target,
            student=a.student,
            encoder_lr_scale=a.encoder_lr_scale,
            confuser_weight=a.confuser_weight,
            ignore_spans=str(a.ignore_spans) if a.ignore_spans else None,
            extra=a.extra,
        )
        if a.resume:
            if not a.name:
                raise SystemExit("--resume needs --name <run>")
            saved = json.loads((train.RUNS / a.name / "train_config.json").read_text())
            cfg = train.TrainConfig(**{**saved, "resume": True})
        train.run(cfg, device=a.device)
    elif a.cmd == "mine-negatives":
        from . import evaluate

        evaluate.mine_negatives(a.ckpt, device=a.device, hi=a.hi, min_s=a.min_s)
    elif a.cmd == "evaluate":
        from . import evaluate

        evaluate.run(a.ckpt, a.splits, device=a.device, out=a.out, target=a.target)
    elif a.cmd == "baseline":
        from . import baseline

        baseline.run(a.splits, device=a.device, out=a.out)
    elif a.cmd == "export":
        from . import export

        export.run(a.ckpt, install=a.install, hi=a.hi)
    elif a.cmd == "golden":
        from . import golden

        golden.run(a.out or golden.FIXTURES)


if __name__ == "__main__":
    main()
