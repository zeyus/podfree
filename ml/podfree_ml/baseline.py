"""Stats-only baseline: how far do loudness and spectral change get on their own?

There is no learned audio embedding. Each 0.5 s step gets the same explicit
statistics the network's encoder outputs (``model.step_stats``: band spectrum,
loudness, loudness dynamics). They are taken relative to the episode mean,
like the sequence model sees them, and smoothed over several time scales from
0.5 s to 2 min. A multinomial logistic regression classifies each step.

It goes through the same post-processing and metrics as the network
(``evaluate.evaluate_episodes``). The gap between the two is what the CNN
embedding and the TCN add. If the gap is small, the network isn't earning its size.
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F
from torch import nn

from . import dataset as D
from . import evaluate as E
from .model import ModelConfig, episode_contrast, step_stats

SCALES = (1, 9, 41, 121, 241)  # steps: 0.5 s, 4.5 s, 20 s, 1 min, 2 min (odd = centred)


class StatsEncoder(nn.Module):
    """``(B, n_mels, T)`` log-mel -> ``(B, n_mels + 2, N)`` step statistics."""

    def __init__(self, fps: int):
        super().__init__()
        self.fps = fps

    def forward(self, mel: torch.Tensor) -> torch.Tensor:
        # The spectrum isn't standardised per bin: the episode contrast removes
        # the per-bin offset, and the head standardises its features anyway.
        return step_stats(mel, mel, self.fps)


def contrast_features(st: torch.Tensor, mask: torch.Tensor | None = None) -> torch.Tensor:
    """``(B, D, N)`` statistics -> ``(B, 2 * D * len(SCALES), N)``: the episode
    contrast smoothed at each scale, and its magnitude (a change in either
    direction, such as a different voice, is a cue as well)."""
    x = episode_contrast(st, st.shape[1], mask)
    feats = []
    for k in SCALES:
        s = x if k == 1 else F.avg_pool1d(x, k, 1, k // 2, count_include_pad=False)
        feats += [s, s.abs()]
    return torch.cat(feats, dim=1)


class StatsHead(nn.Module):
    def __init__(self, n_stats: int, n_classes: int):
        super().__init__()
        d = 2 * n_stats * len(SCALES)
        self.register_buffer("mean", torch.zeros(d))
        self.register_buffer("std", torch.ones(d))
        self.linear = nn.Conv1d(d, n_classes, 1)

    def standardised(self, st: torch.Tensor, mask: torch.Tensor | None = None) -> torch.Tensor:
        f = contrast_features(st, mask)
        return (f - self.mean[:, None]) / self.std[:, None]

    def forward(self, st: torch.Tensor, mask: torch.Tensor | None = None) -> torch.Tensor:
        return self.linear(self.standardised(st, mask))


class StatsBaseline(nn.Module):
    """Same interface as ``AdDetector`` where ``evaluate`` needs it
    (``cfg.frontend``, ``encoder``, ``seq``)."""

    def __init__(self, cfg: ModelConfig | None = None):
        super().__init__()
        self.cfg = cfg or ModelConfig()
        self.encoder = StatsEncoder(self.cfg.frontend.frames_per_step)
        self.seq = StatsHead(self.cfg.frontend.n_mels + 2, self.cfg.n_classes)


@torch.no_grad()
def _episode_features(
    model: StatsBaseline, ep: D.Episode, device, boundary_ignore: int
) -> tuple[torch.Tensor, torch.Tensor]:
    fps = model.cfg.frontend.frames_per_step
    mel, lab = D.align(np.asarray(ep.mel()), ep.labels, fps)
    st = E.embed_mel_chunked(model.encoder, mel, device, fps)
    f = contrast_features(st[None])[0].T  # (N, d)
    y = torch.from_numpy(D.ignore_boundaries(lab, boundary_ignore))
    n = min(len(f), len(y))
    return f[:n], y[:n].to(f.device)


def fit(
    episodes: list[D.Episode],
    device,
    max_content_steps: int = 400_000,
    epochs: int = 40,
    weight_decay: float = 1e-4,
    boundary_ignore: int = 2,
    seed: int = 0,
) -> StatsBaseline:
    """Logistic regression on whole-episode features: every ad step, plus a random
    sample of content steps, with the network's class weights."""
    from .train import class_weights

    g = torch.Generator().manual_seed(seed)
    model = StatsBaseline().to(device).eval()
    per_ep = max(1, max_content_steps // max(1, len(episodes)))
    xs, ys = [], []
    for ep in episodes:
        f, y = _episode_features(model, ep, device, boundary_ignore)
        keep = y != D.IGNORE
        content = torch.nonzero(keep & (y == 0)).flatten().cpu()
        content = content[torch.randperm(len(content), generator=g)[:per_ep]]
        idx = torch.cat([torch.nonzero(keep & (y > 0)).flatten().cpu(), content])
        xs.append(f[idx.to(f.device)])
        ys.append(y[idx.to(y.device)])
    x, y = torch.cat(xs), torch.cat(ys)
    mean, std = x.mean(0), x.std(0) + 1e-5
    model.seq.mean.copy_(mean)
    model.seq.std.copy_(std)
    x = (x - mean) / std
    print(f"baseline: {len(x):,} steps x {x.shape[1]} features, {(y > 0).sum().item():,} ad")

    # Content was subsampled, so weight it back up to its real share before
    # applying the class weights the network trains with.
    w = class_weights(episodes, model.cfg.n_classes).to(device)
    n_content = sum(int((e.labels == 0).sum()) for e in episodes)
    w[0] *= n_content / max(1, int((y == 0).sum()))
    w = w / w.mean()
    lin = model.seq.linear
    opt = torch.optim.LBFGS(lin.parameters(), lr=1.0, max_iter=20, line_search_fn="strong_wolfe")

    def closure():
        opt.zero_grad()
        logits = lin(x.T[None])[0].T
        loss = F.cross_entropy(logits, y, weight=w)
        loss = loss + weight_decay * lin.weight.pow(2).sum()
        loss.backward()
        return loss

    for i in range(epochs):
        loss = opt.step(closure)
        if i % 10 == 0 or i == epochs - 1:
            print(f"  iter {i:3d} loss {loss.item():.4f}")
    return model


def run(splits: list[str], device: str | None = None, out: Path | None = None) -> None:
    from .train import RUNS

    device = device or ("cuda" if torch.cuda.is_available() else "cpu")
    train_eps = D.load_episodes("train")
    if not train_eps:
        raise SystemExit("no training episodes with features; run split and features first")
    model = fit(train_eps, device)
    run_dir = RUNS / "stats-baseline"
    run_dir.mkdir(parents=True, exist_ok=True)
    torch.save(model.state_dict(), run_dir / "model.pt")
    results = {}
    for split in splits:
        eps = D.load_episodes(split)
        results[split] = E.evaluate_episodes(model, eps, device)
        print(E.format_report(f"stats baseline / {split}", results[split]))
    (out or run_dir / "metrics.json").write_text(json.dumps(results, indent=2, default=str))
