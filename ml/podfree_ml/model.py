"""Ad detector: log-mel -> encoder (one embedding per 0.5 s) -> sequence model -> classes.

Two encoders:
* ``cnn``: a small depthwise-separable CNN, receptive field under 2 steps;
* ``student``: a transformer distilled from whisper-tiny's encoder (scripts/distill.py)
  that attends within fixed 30 s windows aligned to the start of the episode. It
  carries the speech content that host-read ads need.

Export splits the detector into two graphs (see export.py):
* ``encoder.onnx``: PCM -> embeddings. It runs on chunks aligned to 0.5 s while the
  episode downloads: with overlapping context (cnn), or on whole windows (student);
* ``sequence.onnx``: embeddings of the whole episode -> per-step class logits.
"""

from __future__ import annotations

import math
from dataclasses import asdict, dataclass, field

import torch
import torch.nn.functional as F
from torch import nn

from .features import FrontendConfig, LogMel
from .labels import CLASS_NAMES


@dataclass
class ModelConfig:
    frontend: FrontendConfig = field(default_factory=FrontendConfig)
    widths: tuple[int, ...] = (24, 48, 64, 96, 128)
    emb_dim: int = 128
    seq: str = "tcn"  # "tcn" | "gru"
    seq_dim: int = 96
    tcn_dilations: tuple[int, ...] = (1, 2, 4, 8, 16, 32, 64, 128, 256)
    gru_layers: int = 2
    dropout: float = 0.1
    n_classes: int = len(CLASS_NAMES)
    # Explicit per-step statistics next to the learned embedding (see StepStats):
    # band energies, loudness and its dynamics. The sequence model sees them
    # relative to the episode mean.
    step_stats: bool = True
    encoder: str = "cnn"  # "cnn" | "student"
    # student (distilled whisper-tiny) encoder, see Student
    student_dim: int = 160
    student_layers: int = 5
    student_heads: int = 4
    student_out: int = 384
    student_window: int = 60  # steps per attention window: 30 s, whisper's chunk

    @property
    def n_stats(self) -> int:
        return self.frontend.n_mels + 2 if self.step_stats else 0

    @property
    def enc_dim(self) -> int:
        """Size of the encoder's per-step output (embedding + statistics)."""
        emb = self.student_out if self.encoder == "student" else self.emb_dim
        return emb + self.n_stats

    @property
    def context_steps(self) -> int:
        """Streaming: extra steps of audio on each side of an encoder chunk."""
        return 0 if self.encoder == "student" else 4

    @property
    def lookahead_steps(self) -> int:
        """Streaming, windowed encoders: one extra step of audio after a chunk (zeros at
        the end of the episode) that the encoder graph drops after the log-mel. A
        log-mel frame reads ``n_fft - hop`` samples past its hop, so without it the
        chunk's last frame would see zeros instead of the next chunk's audio."""
        return 1 if self.encoder == "student" else 0

    @property
    def window_steps(self) -> int:
        """Streaming: encoder chunks start at multiples of this and are zero-padded
        to whole windows (1 = any whole number of steps)."""
        return self.student_window if self.encoder == "student" else 1

    def to_dict(self) -> dict:
        return asdict(self)

    @classmethod
    def from_dict(cls, d: dict) -> ModelConfig:
        d = dict(d)
        d["frontend"] = FrontendConfig(**d["frontend"])
        for k in ("widths", "tcn_dilations"):
            d[k] = tuple(d[k])
        return cls(**d)


class InputNorm(nn.Module):
    """Per-mel-bin standardisation with statistics fixed from the training set."""

    def __init__(self, n_mels: int):
        super().__init__()
        self.register_buffer("mean", torch.zeros(n_mels))
        self.register_buffer("std", torch.ones(n_mels))

    def forward(self, mel: torch.Tensor) -> torch.Tensor:  # (B, F, T)
        return (mel - self.mean[:, None]) / self.std[:, None]


def _bn_relu(c: int) -> list[nn.Module]:
    return [nn.BatchNorm2d(c), nn.ReLU(inplace=True)]


class DSBlock(nn.Sequential):
    """Depthwise-separable conv over (freq, time)."""

    def __init__(self, cin: int, cout: int, kt: int, st: int):
        pt = 0 if st > 1 else kt // 2  # strided: kernel == stride, so lengths stay exact
        super().__init__(
            nn.Conv2d(cin, cin, (3, kt), (2, st), (1, pt), groups=cin, bias=False),
            *_bn_relu(cin),
            nn.Conv2d(cin, cout, 1, bias=False),
            *_bn_relu(cout),
        )


def step_stats(mel: torch.Tensor, norm_mel: torch.Tensor, fps: int) -> torch.Tensor:
    """Explicit acoustic markers per step: ``(B, n_mels + 2, N)``.

    * mean normalised log-mel per band: the step's spectrum. Relative to the
      episode's long-term average, it shows a different voice, mic or music;
    * mean frame log-energy: loudness. Relative to the episode, it shows the
      typical level jump of produced ads;
    * std of frame log-energy within the step: dynamics. Heavily compressed ads
      and music beds vary less than conversation.

    Each step uses only its own frames, so chunked streaming stays exact.
    """
    spec = F.avg_pool1d(norm_mel, fps)
    mx = mel.amax(dim=1, keepdim=True)
    energy = mx + torch.log(torch.exp(mel - mx).sum(dim=1, keepdim=True))  # logsumexp
    e_mean = F.avg_pool1d(energy, fps)
    e_var = F.avg_pool1d(energy * energy, fps) - e_mean * e_mean
    e_std = torch.sqrt(torch.clamp(e_var, min=1e-6))
    return torch.cat([spec, e_mean, e_std], dim=1)


def episode_contrast(x: torch.Tensor, n_stats: int, mask: torch.Tensor | None) -> torch.Tensor:
    """Subtract the episode (or crop) mean from the statistics channels of ``x``,
    so they say "louder / different spectrum than this show's usual", which holds
    across shows, mics and mastering."""
    if n_stats == 0:
        return x
    emb, st = x[:, :-n_stats], x[:, -n_stats:]
    if mask is None:
        mu = st.mean(dim=2, keepdim=True)
    else:
        m = mask[:, None, :].to(st.dtype)
        mu = (st * m).sum(2, keepdim=True) / m.sum(2, keepdim=True).clamp_min(1.0)
    return torch.cat([emb, st - mu], dim=1)


class Encoder(nn.Module):
    """``(B, n_mels, T)`` log-mel -> ``(B, enc_dim, T / frames_per_step)``.

    Time is reduced by 5 and then by 5 again (50 fps -> 2 per second), and frequency
    is halved at each stage. All time reductions use kernel == stride, so ``T``
    frames always give exactly ``T / 25`` outputs, which keeps chunking exact.
    """

    def __init__(self, cfg: ModelConfig):
        super().__init__()
        fpe = cfg.frontend.frames_per_step
        assert fpe == 25, "time reductions below assume 25 frames per step"
        w = cfg.widths
        self.norm = InputNorm(cfg.frontend.n_mels)
        self.convs = nn.Sequential(
            nn.Conv2d(1, w[0], 3, (2, 1), 1, bias=False),
            *_bn_relu(w[0]),
            DSBlock(w[0], w[1], 3, 1),
            DSBlock(w[1], w[2], 5, 5),
            DSBlock(w[2], w[3], 3, 1),
            DSBlock(w[3], w[4], 5, 5),
        )
        self.proj = nn.Sequential(
            nn.Conv1d(w[4], cfg.emb_dim, 3, padding=1, bias=False),
            nn.BatchNorm1d(cfg.emb_dim),
            nn.ReLU(inplace=True),
        )
        self.with_stats = cfg.step_stats
        self.fps = fpe

    def forward(self, mel: torch.Tensor) -> torch.Tensor:
        nm = self.norm(mel)
        x = self.convs(nm.unsqueeze(1))  # (B, C, F', N)
        emb = self.proj(x.mean(dim=2))  # (B, emb, N)
        if not self.with_stats:
            return emb
        return torch.cat([emb, step_stats(mel, nm, self.fps)], dim=1)


class Student(nn.Module):
    """Distilled from whisper-tiny (scripts/distill.py): ``(B, n_mels, k * W * fps)``
    natural-log mel -> ``(B, k * W, out)``, where W = ``window`` steps (30 s).

    Each window is encoded on its own, as whisper encodes 30 s chunks: conv stem
    (50 -> 10 frames/s), learned positions, pre-norm transformer, mean over each
    step's 5 tokens, linear to the teacher's 384 dims (standardised per dimension).
    Attending over 300 tokens per window instead of whisper's 1,500 is most of the
    saving. Input normalisation (``mel_mean`` / ``mel_std``) is part of the module.
    """

    def __init__(self, n_mels=64, dim=160, layers=5, heads=4, out=384, dropout=0.1, window=60):
        super().__init__()
        self.window = window
        self.register_buffer("mel_mean", torch.zeros(n_mels))
        self.register_buffer("mel_std", torch.ones(n_mels))
        self.stem = nn.Sequential(
            nn.Conv1d(n_mels, dim, 3, padding=1),
            nn.GELU(),
            nn.Conv1d(dim, dim, 5, stride=5),  # 50 -> 10 frames/s
            nn.GELU(),
        )
        self.pos = nn.Parameter(torch.randn(window * 5, dim) * 0.02)
        layer = nn.TransformerEncoderLayer(
            dim, heads, 4 * dim, dropout, activation="gelu", batch_first=True, norm_first=True
        )
        self.body = nn.TransformerEncoder(layer, layers, enable_nested_tensor=False)
        self.norm = nn.LayerNorm(dim)
        self.head = nn.Linear(dim, out)

    def normalise(self, mel: torch.Tensor) -> torch.Tensor:
        return (mel - self.mel_mean[:, None]) / self.mel_std[:, None]

    def forward_normalised(self, nm: torch.Tensor) -> torch.Tensor:
        B, F_ = nm.shape[:2]
        wf = self.window * 25  # frames per window
        x = nm.reshape(B, F_, -1, wf).permute(0, 2, 1, 3).reshape(-1, F_, wf)  # (B*k, F, wf)
        x = self.stem(x).transpose(1, 2) + self.pos  # (B*k, 5W, dim)
        x = self.norm(self.body(x))
        x = x.reshape(x.shape[0], self.window, 5, -1).mean(2)  # (B*k, W, dim)
        x = self.head(x)
        return x.reshape(B, -1, x.shape[-1])  # (B, k*W, out)

    def forward(self, mel: torch.Tensor) -> torch.Tensor:
        return self.forward_normalised(self.normalise(mel))


class StudentEncoder(nn.Module):
    """``(B, n_mels, T)`` log-mel, T a whole number of windows -> ``(B, enc_dim, T / 25)``:
    the student's features plus the explicit step statistics (as ``Encoder``)."""

    def __init__(self, cfg: ModelConfig):
        super().__init__()
        assert cfg.frontend.frames_per_step == 25
        self.student = Student(
            cfg.frontend.n_mels,
            cfg.student_dim,
            cfg.student_layers,
            cfg.student_heads,
            cfg.student_out,
            cfg.dropout,
            cfg.student_window,
        )
        self.with_stats = cfg.step_stats
        self.fps = cfg.frontend.frames_per_step

    def forward(self, mel: torch.Tensor) -> torch.Tensor:
        nm = self.student.normalise(mel)
        emb = self.student.forward_normalised(nm).transpose(1, 2)  # (B, out, N)
        if not self.with_stats:
            return emb
        return torch.cat([emb, step_stats(mel, nm, self.fps)], dim=1)


SILENCE = math.log(1e-6)  # LogMel of digital silence


def pad_to_window(mel: torch.Tensor, window_frames: int) -> torch.Tensor:
    """Right-pad ``(B, F, T)`` log-mel with digital silence to a whole number of
    windows, as the streaming encoder zero-pads the episode's last chunk."""
    pad = (-mel.shape[2]) % window_frames
    return F.pad(mel, (0, pad), value=SILENCE) if pad else mel


class TCNBlock(nn.Module):
    def __init__(self, dim: int, dilation: int, dropout: float):
        super().__init__()
        self.conv = nn.Conv1d(dim, dim, 3, padding=dilation, dilation=dilation)
        self.mix = nn.Conv1d(dim, dim, 1)
        self.drop = nn.Dropout(dropout)

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return x + self.drop(self.mix(F.relu(self.conv(F.relu(x)))))


class TCN(nn.Module):
    """Non-causal dilated TCN with episode-level context.

    Halfway through the stack, the mean over the whole input (the episode's
    "normal" sound) is concatenated to every step. The layers above can then
    compare a stretch against the show's baseline, which matters for host-read ads.
    """

    def __init__(self, cfg: ModelConfig):
        super().__init__()
        d = cfg.seq_dim
        self.n_stats = cfg.n_stats
        self.inp = nn.Conv1d(cfg.enc_dim, d, 1)
        half = len(cfg.tcn_dilations) // 2
        self.lower = nn.Sequential(*[TCNBlock(d, k, cfg.dropout) for k in cfg.tcn_dilations[:half]])
        self.fuse = nn.Conv1d(2 * d, d, 1)
        self.upper = nn.Sequential(*[TCNBlock(d, k, cfg.dropout) for k in cfg.tcn_dilations[half:]])
        self.head = nn.Conv1d(d, cfg.n_classes, 1)

    def forward(self, emb: torch.Tensor, mask: torch.Tensor | None = None) -> torch.Tensor:
        x = self.lower(self.inp(episode_contrast(emb, self.n_stats, mask)))
        if mask is None:
            g = x.mean(dim=2, keepdim=True)
        else:
            m = mask[:, None, :].to(x.dtype)
            g = (x * m).sum(2, keepdim=True) / m.sum(2, keepdim=True).clamp_min(1.0)
        x = self.fuse(torch.cat([x, g.expand_as(x)], dim=1))
        return self.head(F.relu(self.upper(x)))  # (B, classes, N)


class GRUSeq(nn.Module):
    def __init__(self, cfg: ModelConfig):
        super().__init__()
        self.n_stats = cfg.n_stats
        self.gru = nn.GRU(
            cfg.enc_dim,
            cfg.seq_dim,
            cfg.gru_layers,
            batch_first=True,
            bidirectional=True,
            dropout=cfg.dropout,
        )
        self.head = nn.Linear(2 * cfg.seq_dim, cfg.n_classes)

    def forward(self, emb: torch.Tensor, mask: torch.Tensor | None = None) -> torch.Tensor:
        y, _ = self.gru(episode_contrast(emb, self.n_stats, mask).transpose(1, 2))
        return self.head(y).transpose(1, 2)


class AdDetector(nn.Module):
    def __init__(self, cfg: ModelConfig | None = None):
        super().__init__()
        cfg = cfg or ModelConfig()
        self.cfg = cfg
        self.frontend = LogMel(cfg.frontend)
        self.encoder = StudentEncoder(cfg) if cfg.encoder == "student" else Encoder(cfg)
        self.seq = TCN(cfg) if cfg.seq == "tcn" else GRUSeq(cfg)

    def embed(self, mel: torch.Tensor) -> torch.Tensor:
        """``(B, n_mels, T)`` -> ``(B, enc_dim, T / 25)``, any whole number of steps
        (pads to whole windows for the student and drops the padding's steps)."""
        n = mel.shape[2] // self.cfg.frontend.frames_per_step
        w = self.cfg.window_steps
        if w > 1:
            mel = pad_to_window(mel, w * self.cfg.frontend.frames_per_step)
        return self.encoder(mel)[:, :, :n]

    def forward(self, mel: torch.Tensor, mask: torch.Tensor | None = None) -> torch.Tensor:
        """``(B, n_mels, T)`` -> logits ``(B, classes, T / 25)``."""
        return self.seq(self.embed(mel), mask)

    def embed_pcm(self, pcm: torch.Tensor) -> torch.Tensor:
        return self.embed(self.frontend(pcm))


def count_params(m: nn.Module) -> int:
    return sum(p.numel() for p in m.parameters())


def save_checkpoint(path, model: AdDetector, **extra) -> None:
    torch.save({"config": model.cfg.to_dict(), "state": model.state_dict(), **extra}, path)


def load_student(model: AdDetector, path) -> dict:
    """Copy a ``scripts/distill.py`` checkpoint into a student-encoder detector."""
    ck = torch.load(path, map_location="cpu", weights_only=False)
    c = model.cfg
    want = {"dim": c.student_dim, "layers": c.student_layers, "heads": c.student_heads}
    got = {k: ck["cfg"][k] for k in want}
    assert got == want, f"student config {got} != model config {want}"
    model.encoder.student.load_state_dict(ck["state"])
    return ck


def load_checkpoint(path, map_location="cpu") -> tuple[AdDetector, dict]:
    ck = torch.load(path, map_location=map_location, weights_only=False)
    model = AdDetector(ModelConfig.from_dict(ck["config"]))
    model.load_state_dict(ck["state"])
    return model, ck
