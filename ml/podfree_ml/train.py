"""Training.

Stage ``e2e``: the encoder and sequence model are trained together on random crops
of 4-12 minutes, long enough to span a multi-minute ad break with context
(mel features, augmented on the GPU).

Stage ``seq``: the encoder is frozen and every episode's embeddings are computed
once (about 1.8 MB per hour). The sequence model is then trained on *whole
episodes*, so its episode-level context matches inference. This is cheap.

With ``student`` (a ``scripts/distill.py`` checkpoint) a fresh detector is built around
the distilled whisper-tiny student (``ModelConfig.encoder = "student"``): stage ``seq``
then trains the sequence model on its frozen features, and stage ``e2e`` (usually with
``init`` from that run) fine-tunes everything, the pretrained encoder at
``encoder_lr_scale`` times the learning rate.

Every run writes ``runs/<name>/{best,last}.pt`` and ``log.jsonl``.

Pause and resume: create ``runs/<name>/PAUSE`` (or send SIGINT / SIGTERM) and the run
saves its whole state (model, optimizer, schedule, best so far, RNG) to
``runs/<name>/state.pt`` after the current step and exits with code 75;
``podfree-ml train --resume --name <name>`` continues from that step with the run's
saved config (not bit-identical: the data order after the pause differs). The state
file is also written after every epoch (a crash loses at most one epoch) and removed
when the run completes. "best" maximises
ad recall at 10 s/h or less of falsely skipped content on the validation split, with
raw F1 breaking ties: while no threshold meets the target (all zero), it picks the best
F1 rather than the first epoch.
"""

from __future__ import annotations

import json
import math
import os
import random
import signal
import time
from dataclasses import asdict, dataclass
from itertools import islice
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader

from . import dataset as D
from . import evaluate as E
from .model import (
    AdDetector,
    ModelConfig,
    count_params,
    load_checkpoint,
    load_student,
    save_checkpoint,
)

RUNS = Path(__file__).resolve().parent.parent / "runs"


@dataclass
class TrainConfig:
    name: str = "e2e"
    stage: str = "e2e"  # e2e | seq
    seq: str = "tcn"
    init: str | None = None  # checkpoint to start from (required for stage seq)
    epochs: int = 30
    steps_per_epoch: int = 300
    batch: int = 12
    crop_min: float = 4.0  # minutes; long enough to hold a multi-minute ad break plus context
    crop_max: float = 12.0  # batch 12 x 12 min peaks at about 4.6 GiB with bf16 autocast
    lr: float = 2e-3
    weight_decay: float = 1e-2
    warmup: int = 300
    boundary_ignore: int = 2  # steps (0.5 s each)
    workers: int = 6
    seed: int = 0
    amp: bool = True
    # mine-negatives parquet: crops around a checkpoint's false skips (e.g. music beds)
    hard_negatives: str | None = None
    hard_bias: float = 0.25  # share of crops placed on a hard negative
    # "all": every ad; "dai": inserted ads only, host-read (SponsorBlock) steps ignored
    target: str = "all"
    # scripts/distill.py checkpoint: build a student-encoder detector around it
    student: str | None = None
    encoder_lr_scale: float = 0.1  # pretrained (student) encoder's share of the lr in e2e
    # stage seq: loss weight of content steps SponsorBlock marks as intro or preview
    # (they sound like ads; 1 = no extra weight)
    confuser_weight: float = 1.0
    # stage seq: parquet of (episode_id, start, end) step spans whose content steps are
    # ignored (likely unlabelled ads, e.g. scripts/text_ads.py spans)
    ignore_spans: str | None = None
    # also train on the shows outside the SponsorBlock pool (data/extra, Danish and
    # Spanish; scripts/extra_feeds.py build)
    extra: bool = False
    # continue from runs/<name>/state.pt (see the module docstring)
    resume: bool = False


PAUSED_EXIT = 75  # EX_TEMPFAIL: paused, resumable


class Paused(SystemExit):
    def __init__(self, name: str, epoch: int, step: int):
        print(
            f"paused at epoch {epoch} step {step}; resume with "
            f"`podfree-ml train --resume --name {name}`",
            flush=True,
        )
        super().__init__(PAUSED_EXIT)


class _State:
    """The resumable training state of one run (``state.pt``) and the pause request
    (a ``PAUSE`` file in the run directory, or SIGINT / SIGTERM)."""

    def __init__(self, run_dir: Path, model: AdDetector, opt, sched):
        self.path, self.pause_file = run_dir / "state.pt", run_dir / "PAUSE"
        self.model, self.opt, self.sched = model, opt, sched
        self._signalled = False
        self._pid = os.getpid()  # forked data workers inherit the handler
        self._old = {}
        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                self._old[sig] = signal.signal(sig, self._on_signal)
            except ValueError:  # not the main thread
                pass

    def _on_signal(self, sig, frame):
        if os.getpid() != self._pid:
            return
        if self._signalled:  # a second signal: stop now
            self.restore_signals()
            raise KeyboardInterrupt
        self._signalled = True
        print("pause requested: saving after this step", flush=True)

    def restore_signals(self) -> None:
        for sig, h in self._old.items():
            signal.signal(sig, h)
        self._old = {}

    @property
    def pause_requested(self) -> bool:
        return self._signalled or self.pause_file.exists()

    def save(self, epoch: int, step: int, loss_sum: float, best: tuple[float, float]) -> None:
        st = {
            "epoch": epoch,
            "step": step,
            "loss_sum": loss_sum,
            "best": best,
            "model": self.model.state_dict(),
            "opt": self.opt.state_dict(),
            "sched": self.sched.state_dict(),
            "rng": {
                "python": random.getstate(),
                "numpy": np.random.get_state(),
                "torch": torch.get_rng_state(),
                "cuda": torch.cuda.get_rng_state_all() if torch.cuda.is_available() else [],
            },
        }
        tmp = self.path.with_suffix(".tmp")
        torch.save(st, tmp)
        os.replace(tmp, self.path)  # never a half-written state

    def load(self) -> tuple[int, int, float, tuple[float, float]]:
        if not self.path.exists():
            raise SystemExit(f"nothing to resume: no {self.path}")
        st = torch.load(self.path, map_location="cpu", weights_only=False)
        self.model.load_state_dict(st["model"])
        self.opt.load_state_dict(st["opt"])
        self.sched.load_state_dict(st["sched"])
        r = st["rng"]
        random.setstate(r["python"])
        np.random.set_state(r["numpy"])
        torch.set_rng_state(r["torch"])
        if r["cuda"] and torch.cuda.is_available():
            torch.cuda.set_rng_state_all(r["cuda"])
        self.pause_file.unlink(missing_ok=True)
        print(f"resuming at epoch {st['epoch']} step {st['step']}", flush=True)
        return st["epoch"], st["step"], st["loss_sum"], tuple(st["best"])

    def pause(self, name: str, epoch: int, step: int, loss_sum: float, best) -> None:
        self.save(epoch, step, loss_sum, best)
        self.pause_file.unlink(missing_ok=True)
        self.restore_signals()
        raise Paused(name, epoch, step)

    def finish(self) -> None:
        self.restore_signals()
        self.path.unlink(missing_ok=True)


def build_model(cfg: TrainConfig, train_eps: list[D.Episode]) -> AdDetector:
    if cfg.init:
        model, _ = load_checkpoint(cfg.init)
        return model
    if cfg.student:
        model = AdDetector(ModelConfig(seq=cfg.seq, encoder="student"))
        load_student(model, cfg.student)
        return model
    model = AdDetector(ModelConfig(seq=cfg.seq))
    mean, std = D.norm_stats(train_eps)
    model.encoder.norm.mean.copy_(torch.from_numpy(mean))
    model.encoder.norm.std.copy_(torch.from_numpy(std))
    return model


def class_weights(episodes: list[D.Episode], n_classes: int) -> torch.Tensor:
    """Inverse square-root frequency, content = 1, capped at 5."""
    lab = np.concatenate([e.labels for e in episodes])
    counts = np.bincount(lab[lab >= 0], minlength=n_classes)
    w = np.sqrt(counts[0] / np.maximum(counts, 1))
    return torch.tensor(np.clip(w, 1.0, 5.0), dtype=torch.float32)


def weighted_cross_entropy(
    logits: torch.Tensor, lab: torch.Tensor, class_w: torch.Tensor, step_w: torch.Tensor
) -> torch.Tensor:
    """``F.cross_entropy(weight=class_w, ignore_index=IGNORE)`` with an extra weight per
    step: the mean over valid steps weighted by class weight x step weight."""
    valid = lab != D.IGNORE
    tgt = lab.clamp_min(0)
    w = class_w[tgt] * step_w * valid
    nll = F.cross_entropy(logits, tgt, reduction="none")
    return (nll * w).sum() / w.sum().clamp_min(1e-8)


def _lr_lambda(total: int, warmup: int):
    def f(step: int) -> float:
        if step < warmup:
            return (step + 1) / warmup
        return 0.5 * (1 + math.cos(math.pi * min(1.0, (step - warmup) / max(1, total - warmup))))

    return f


class _Runner:
    def __init__(self, cfg: TrainConfig, model: AdDetector, device: str):
        self.cfg, self.model, self.device = cfg, model, device
        self.dir = RUNS / cfg.name
        self.dir.mkdir(parents=True, exist_ok=True)
        (self.dir / "train_config.json").write_text(json.dumps(asdict(cfg), indent=2))
        self.best: tuple[float, float] = (-1.0, -1.0)
        self.log = (self.dir / "log.jsonl").open("a")

    def end_epoch(self, epoch: int, train_loss: float, val_eps: list[D.Episode], t0: float):
        m = E.evaluate_episodes(self.model, val_eps, self.device) if val_eps else {}
        obj = (m.get("recall_at_target", 0.0), m.get("raw_f1", 0.0))
        rec = {
            "epoch": epoch,
            "loss": train_loss,
            "secs": time.time() - t0,
            **{k: v for k, v in m.items() if k != "sweep"},
        }
        self.log.write(json.dumps(rec, default=float) + "\n")
        self.log.flush()
        save_checkpoint(self.dir / "last.pt", self.model, epoch=epoch, metrics=m)
        flag = ""
        if obj > self.best:
            self.best = obj
            save_checkpoint(self.dir / "best.pt", self.model, epoch=epoch, metrics=m)
            flag = " *"
        if m:
            print(
                f"epoch {epoch:3d} loss {train_loss:.4f} | val recall {m['ad_recall']:.3f} "
                f"(sb {m['sb_recall']:.3f} dai {m['dai_recall']:.3f}) "
                f"false {m['false_skip_s_per_h']:.1f}s/h raw F1 {m['raw_f1']:.3f} "
                f"recall@target {obj[0]:.3f}{flag}"
            )
        self.model.train()


def _seed(s: int) -> None:
    random.seed(s)
    np.random.seed(s)
    torch.manual_seed(s)


def _extra() -> list[D.Episode]:
    eps = D.load_extra("train")
    known = sum(int((e.labels != D.IGNORE).sum()) for e in eps) * D.FrontendConfig().step_seconds
    print(f"extra: {len(eps)} episodes, {known / 3600:.1f} h labelled")
    return eps


def train_e2e(cfg: TrainConfig, device: str) -> Path:
    hard = Path(cfg.hard_negatives) if cfg.hard_negatives else None
    train_eps = D.load_episodes("train", hard_negatives=hard)
    val_eps = D.load_episodes("val")
    if cfg.extra:
        train_eps += _extra()
    if cfg.target == "dai":
        train_eps, val_eps = D.dai_only(train_eps), D.dai_only(val_eps)
    if not train_eps:
        raise SystemExit(
            "no training episodes with features; run download, split and features first"
        )
    print(
        f"train {len(train_eps)} eps ({sum(e.duration for e in train_eps) / 3600:.1f} h), "
        f"val {len(val_eps)} eps"
    )
    model = build_model(cfg, train_eps)
    model.to(device).train()
    print(f"params: encoder {count_params(model.encoder):,}, seq {count_params(model.seq):,}")

    spm = int(60 / model.cfg.frontend.step_seconds)
    ds = D.CropDataset(
        train_eps,
        int(cfg.crop_min * spm),
        int(cfg.crop_max * spm),
        length=cfg.steps_per_epoch * cfg.batch,
        boundary_ignore=cfg.boundary_ignore,
        hard_bias=cfg.hard_bias,
        cfg=model.cfg.frontend,
    )
    if ds.hard:
        print(f"hard negatives: {len(ds.hard)} spans, {ds.hard_bias:.0%} of crops")
    dl = DataLoader(
        ds,
        batch_size=cfg.batch,
        num_workers=cfg.workers,
        collate_fn=ds.collate,
        persistent_workers=cfg.workers > 0,
        pin_memory=True,
    )
    weights = class_weights(train_eps, model.cfg.n_classes).to(device)
    print("class weights", weights.tolist())
    enc_lr = cfg.lr * (cfg.encoder_lr_scale if model.cfg.encoder == "student" else 1.0)
    opt = torch.optim.AdamW(
        [
            {"params": model.encoder.parameters(), "lr": enc_lr},
            {"params": model.seq.parameters(), "lr": cfg.lr},
        ],
        weight_decay=cfg.weight_decay,
    )
    sched = torch.optim.lr_scheduler.LambdaLR(
        opt, _lr_lambda(cfg.epochs * cfg.steps_per_epoch, cfg.warmup)
    )
    run = _Runner(cfg, model, device)
    state = _State(run.dir, model, opt, sched)
    start, n, total = 0, 0, 0.0
    if cfg.resume:
        start, n, total, run.best = state.load()
    use_amp = cfg.amp and device == "cuda"
    for epoch in range(start, cfg.epochs):
        t0 = time.time()
        if epoch > start:
            total, n = 0.0, 0
        try:
            for mel, lab, mask in islice(dl, cfg.steps_per_epoch - n):
                mel = D.augment(mel.to(device, non_blocking=True), mask)
                lab, mask = lab.to(device), mask.to(device)
                with torch.autocast("cuda", dtype=torch.bfloat16, enabled=use_amp):
                    logits = model(mel, mask)
                loss = F.cross_entropy(
                    logits.float(),
                    lab[:, : logits.shape[2]],
                    weight=weights,
                    ignore_index=D.IGNORE,
                )
                opt.zero_grad(set_to_none=True)
                loss.backward()
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                opt.step()
                sched.step()
                total, n = total + loss.item(), n + 1
                if state.pause_requested and n < cfg.steps_per_epoch:
                    state.pause(cfg.name, epoch, n, total, run.best)
        except RuntimeError, KeyboardInterrupt:
            # Ctrl-C also reaches the data workers, which then die mid-batch: keep the
            # steps done so far.
            if not state.pause_requested:
                raise
            state.pause(cfg.name, epoch, n, total, run.best)
        run.end_epoch(epoch, total / max(1, n), val_eps, t0)
        state.save(epoch + 1, 0, 0.0, run.best)
        if state.pause_requested and epoch + 1 < cfg.epochs:
            state.pause(cfg.name, epoch + 1, 0, 0.0, run.best)
    state.finish()
    return run.dir / "best.pt"


@torch.no_grad()
def _embed_all(
    model: AdDetector, eps: list[D.Episode], device
) -> list[tuple[torch.Tensor, torch.Tensor]]:
    model.eval()
    fps = model.cfg.frontend.frames_per_step
    out = []
    for ep in eps:
        mel, lab = D.align(np.asarray(ep.mel()), ep.labels, fps)
        emb = E.embed_episode(model, mel, device).half().cpu()
        out.append((emb, torch.from_numpy(lab)))
    return out


def train_seq(cfg: TrainConfig, device: str) -> Path:
    if not (cfg.init or cfg.student):
        raise SystemExit("--stage seq needs --init <checkpoint> or --student <distilled>")
    confusers = cfg.confuser_weight != 1.0
    train_eps = D.load_episodes("train", confusers=confusers)
    val_eps = D.load_episodes("val")
    if cfg.extra:
        train_eps += _extra()
    if cfg.ignore_spans:
        train_eps, n = D.ignore_spans(train_eps, Path(cfg.ignore_spans))
        print(
            f"ignore spans: {n * D.FrontendConfig().step_seconds / 3600:.2f} h of content ignored"
        )
    model = build_model(cfg, train_eps)
    model.to(device)
    print(f"params: encoder {count_params(model.encoder):,}, seq {count_params(model.seq):,}")
    if cfg.target == "dai":
        train_eps, val_eps = D.dai_only(train_eps), D.dai_only(val_eps)
    print(f"embedding {len(train_eps)} train episodes with the frozen encoder")
    data = _embed_all(model, train_eps, device)
    step_w = [torch.from_numpy(e.confuser_mask()) for e in train_eps]
    if confusers:
        n_conf = sum(int(m.sum()) for m in step_w)
        n_eps = sum(bool(m.any()) for m in step_w)
        step_s = model.cfg.frontend.step_seconds
        print(
            f"confusers: {n_conf * step_s / 3600:.2f} h in {n_eps} episodes "
            f"at weight {cfg.confuser_weight}"
        )
    order = list(range(len(data)))
    for p in model.encoder.parameters():
        p.requires_grad_(False)
    model.encoder.eval()
    weights = class_weights(train_eps, model.cfg.n_classes).to(device)
    opt = torch.optim.AdamW(model.seq.parameters(), lr=cfg.lr, weight_decay=cfg.weight_decay)
    total_steps = cfg.epochs * cfg.steps_per_epoch
    sched = torch.optim.lr_scheduler.LambdaLR(opt, _lr_lambda(total_steps, cfg.warmup))
    run = _Runner(cfg, model, device)
    state = _State(run.dir, model, opt, sched)
    start, done, total = 0, 0, 0.0
    if cfg.resume:
        start, done, total, run.best = state.load()
    for epoch in range(start, cfg.epochs):
        model.seq.train()
        t0 = time.time()
        if epoch > start:
            done, total = 0, 0.0
        for _ in range(cfg.steps_per_epoch - done):
            idx = random.sample(order, min(cfg.batch, len(data)))
            batch = [data[j] for j in idx]
            n = max(len(lab) for _, lab in batch)
            emb = torch.zeros(len(batch), batch[0][0].shape[0], n)
            lab = torch.full((len(batch), n), D.IGNORE, dtype=torch.long)
            mask = torch.zeros(len(batch), n, dtype=torch.bool)
            sw = torch.ones(len(batch), n)
            for i, (j, (e, y)) in enumerate(zip(idx, batch, strict=True)):
                k = min(e.shape[1], len(y), len(step_w[j]))
                emb[i, :, :k] = e[:, :k].float()
                lab[i, :k] = torch.from_numpy(
                    D.ignore_boundaries(y[:k].numpy(), cfg.boundary_ignore)
                )
                mask[i, :k] = True
                sw[i, :k][step_w[j][:k]] = cfg.confuser_weight
            emb, lab, mask, sw = emb.to(device), lab.to(device), mask.to(device), sw.to(device)
            # embedding dropout: robustness to encoder noise on unseen shows
            emb = F.dropout(emb, 0.1)
            logits = model.seq(emb, mask)
            loss = weighted_cross_entropy(logits, lab, weights, sw)
            opt.zero_grad(set_to_none=True)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.seq.parameters(), 1.0)
            opt.step()
            sched.step()
            total, done = total + loss.item(), done + 1
            if state.pause_requested and done < cfg.steps_per_epoch:
                state.pause(cfg.name, epoch, done, total, run.best)
        run.end_epoch(epoch, total / cfg.steps_per_epoch, val_eps, t0)
        state.save(epoch + 1, 0, 0.0, run.best)
        if state.pause_requested and epoch + 1 < cfg.epochs:
            state.pause(cfg.name, epoch + 1, 0, 0.0, run.best)
    state.finish()
    return run.dir / "best.pt"


def run(cfg: TrainConfig, device: str | None = None) -> None:
    device = device or ("cuda" if torch.cuda.is_available() else "cpu")
    _seed(cfg.seed)
    best = (train_seq if cfg.stage == "seq" else train_e2e)(cfg, device)
    print(f"best checkpoint: {best}")
