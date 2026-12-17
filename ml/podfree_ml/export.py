"""Export a checkpoint to the two ONNX graphs the app runs, plus their metadata.

``encoder.onnx``  : ``pcm`` float32 ``[1, S]`` (16 kHz mono, S a multiple of 8000)
                    -> ``emb`` ``[1, S / 8000, emb_dim]``
                    and ``energy`` ``[1, S / 320]``: log energy per 20 ms frame
                    (``postprocess.frame_energy``), for snapping boundaries into pauses
``sequence.onnx`` : ``emb`` ``[1, N, emb_dim]`` (whole episode) -> ``probs`` ``[1, N, classes]``
``model.json``    : frontend, step, classes, streaming contract and post-processing defaults.

Streaming contract (mirrors ``evaluate.embed_mel_chunked``): feed chunks aligned to
whole steps with ``context_steps`` of extra audio on each side, then keep the
embeddings for the chunk's own steps. With ``window_steps`` > 1 (the student encoder,
which attends within fixed 30 s windows), ``context_steps`` is 0, chunks start at
multiples of ``window_steps`` (``chunk_steps`` is one), and the episode's last chunk is
zero-padded to a whole window; only its real steps are kept. Such a chunk is followed by
``lookahead_steps`` of the audio after it (zeros after the episode's end or after
padding), which the encoder graph drops after computing the log-mel.

Uses the TorchScript exporter (opset 17), which emits only basic ops (Conv,
MatMul, Log, ...). tract and onnxruntime both run these on every platform.
"""

from __future__ import annotations

import json
import shutil
from pathlib import Path

import numpy as np
import onnxruntime as ort
import torch
from torch import nn

from . import postprocess as pp
from .labels import CLASS_NAMES
from .model import AdDetector, load_checkpoint

ROOT = Path(__file__).resolve().parent.parent
EXPORT_DIR = ROOT / "data" / "export"
APP_MODELS = ROOT.parent / "app" / "assets" / "models"
CHUNK_STEPS = 120  # 60 s per encoder call on device


class _Encoder(nn.Module):
    def __init__(self, m: AdDetector):
        super().__init__()
        self.m = m

    def forward(self, pcm: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
        mel = self.m.frontend(pcm)
        la = self.m.cfg.lookahead_steps * self.m.cfg.frontend.frames_per_step
        if la:
            mel = mel[:, :, : mel.shape[2] - la]
        emb = self.m.encoder(mel).transpose(1, 2)
        # postprocess.frame_energy, spelled out in basic ops (logsumexp over mel bins)
        mx = mel.max(dim=1, keepdim=True).values
        energy = (mx + torch.log(torch.exp(mel - mx).sum(dim=1, keepdim=True)))[:, 0]
        return emb, energy


class _Sequence(nn.Module):
    def __init__(self, m: AdDetector):
        super().__init__()
        self.m = m

    def forward(self, emb: torch.Tensor) -> torch.Tensor:
        return torch.softmax(self.m.seq(emb.transpose(1, 2)), dim=1).transpose(1, 2)


def export(
    model: AdDetector,
    out_dir: Path,
    opset: int = 17,
    post: pp.PostConfig | None = None,
) -> dict:
    """``post``: the post-processing (operating point) shipped with the model; default
    ``PostConfig()``."""
    model = model.cpu().eval()
    out_dir.mkdir(parents=True, exist_ok=True)
    fe = model.cfg.frontend
    assert CHUNK_STEPS % model.cfg.window_steps == 0
    steps = max(40, 2 * model.cfg.window_steps) + model.cfg.lookahead_steps
    pcm = torch.randn(1, fe.samples_per_step * steps) * 0.1
    with torch.no_grad():
        emb, _ = _Encoder(model)(pcm)
    torch.onnx.export(
        _Encoder(model),
        (pcm,),
        out_dir / "encoder.onnx",
        dynamo=False,
        opset_version=opset,
        input_names=["pcm"],
        output_names=["emb", "energy"],
        dynamic_axes={"pcm": {1: "samples"}, "emb": {1: "steps"}, "energy": {1: "frames"}},
    )
    torch.onnx.export(
        _Sequence(model),
        (emb,),
        out_dir / "sequence.onnx",
        dynamo=False,
        opset_version=opset,
        input_names=["emb"],
        output_names=["probs"],
        dynamic_axes={"emb": {1: "steps"}, "probs": {1: "steps"}},
    )
    meta = {
        "format": 1,
        "classes": list(CLASS_NAMES),
        "sample_rate": fe.sample_rate,
        "step_seconds": fe.step_seconds,
        "samples_per_step": fe.samples_per_step,
        "frames_per_step": fe.frames_per_step,
        "frame_seconds": fe.hop / fe.sample_rate,
        "emb_dim": model.cfg.enc_dim,  # learned embedding + step statistics
        "context_steps": model.cfg.context_steps,
        "chunk_steps": CHUNK_STEPS,
        "window_steps": model.cfg.window_steps,
        "lookahead_steps": model.cfg.lookahead_steps,
        "frontend": {"n_fft": fe.n_fft, "hop": fe.hop, "n_mels": fe.n_mels},
        "postprocess": (post or pp.PostConfig()).to_dict(),
    }
    (out_dir / "model.json").write_text(json.dumps(meta, indent=2))
    return meta


def synthetic_signal(seconds: float, sps: int = 8000, seed: int = 0) -> np.ndarray:
    """Speech-like test signal: noise bursts with varying loudness, whole steps long."""
    n = int(seconds / (sps / 16000))
    rng = np.random.default_rng(seed)
    return (rng.standard_normal(n * sps) * np.repeat(rng.uniform(0.01, 0.3, n), sps)).astype(
        np.float32
    )


@torch.no_grad()
def reference(model: AdDetector, pcm: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """PyTorch ``(probs (N, C), frame energy (T,))`` for a whole signal in one pass."""
    model = model.cpu().eval()
    mel = model.frontend(torch.from_numpy(pcm)[None])
    probs = torch.softmax(model.seq(model.embed(mel)), 1)[0].T.numpy()
    return probs, pp.frame_energy(mel[0].T.numpy())


def run_streaming(
    out_dir: Path, pcm: np.ndarray, chunk_steps: int | None = None
) -> tuple[np.ndarray, np.ndarray]:
    """The on-device algorithm with onnxruntime: chunked encoder, one sequence pass."""
    meta = json.loads((out_dir / "model.json").read_text())
    sps, fps = meta["samples_per_step"], meta["frames_per_step"]
    ctx, win = meta["context_steps"], meta.get("window_steps", 1)
    la = meta.get("lookahead_steps", 0)
    chunk_steps = chunk_steps or meta["chunk_steps"]
    assert chunk_steps % win == 0
    n = len(pcm) // sps
    enc = ort.InferenceSession(str(out_dir / "encoder.onnx"), providers=["CPUExecutionProvider"])
    seq = ort.InferenceSession(str(out_dir / "sequence.onnx"), providers=["CPUExecutionProvider"])
    embs, energy = [], []
    for a in range(0, n, chunk_steps):
        b = min(n, a + chunk_steps)
        lo, hi = max(0, a - ctx), min(n, b + ctx)
        x = pcm[lo * sps : hi * sps]
        pad = (-(hi - lo)) % win  # last chunk of a windowed encoder: zero-pad
        tail = np.zeros((pad + la) * sps, dtype=pcm.dtype)
        if la and not pad:  # lookahead: the audio after the chunk, if any
            nxt = pcm[hi * sps : (hi + la) * sps]
            tail[: len(nxt)] = nxt
        if len(tail):
            x = np.concatenate([x, tail])
        e, en = enc.run(None, {"pcm": x[None]})
        embs.append(e[0, a - lo : a - lo + (b - a)])
        energy.append(en[0, (a - lo) * fps : (a - lo + (b - a)) * fps])
    probs = seq.run(None, {"emb": np.concatenate(embs)[None]})[0][0]
    return probs, np.concatenate(energy)


def check_parity(
    model: AdDetector, out_dir: Path, seconds: float = 95.0, tol: float = 1e-3
) -> float:
    """Max abs probability difference between PyTorch and onnxruntime, using
    chunked streaming on the ONNX side, exactly as the device will."""
    pcm = synthetic_signal(seconds, model.cfg.frontend.samples_per_step)
    ref, ref_energy = reference(model, pcm)
    probs, energy = run_streaming(out_dir, pcm)
    diff = float(np.abs(probs - ref).max())
    if diff > tol:
        raise AssertionError(f"ONNX/PyTorch mismatch: max |dp| = {diff:.2e} > {tol}")
    ediff = float(np.abs(energy - ref_energy).max())
    if ediff > 1e-2:
        raise AssertionError(f"frame energy mismatch: max diff {ediff:.2e}")
    return diff


def _rel(p: Path) -> str:
    try:
        return str(p.resolve().relative_to(ROOT))
    except ValueError:
        return p.name


def run(
    ckpt: Path, out_dir: Path = EXPORT_DIR, install: bool = False, hi: float | None = None
) -> None:
    """``hi``: the start threshold of the shipped operating point (``lo`` stays at its
    default, capped at ``hi - 0.1``, as in ``evaluate``'s sweep)."""
    model, ck = load_checkpoint(ckpt)
    post = pp.PostConfig()
    if hi is not None:
        post = pp.PostConfig(**{**post.to_dict(), "hi": hi, "lo": min(post.lo, hi - 0.1)})
    meta = export(model, out_dir, post=post)
    diff = check_parity(model, out_dir)
    sizes = {p.name: p.stat().st_size for p in out_dir.glob("*.onnx")}
    print(
        f"exported to {out_dir}: " + ", ".join(f"{k} {v / 1024:.0f} KiB" for k, v in sizes.items())
    )
    print(f"parity OK (max |dp| = {diff:.2e}); epoch {ck.get('epoch')}")
    if install:
        APP_MODELS.mkdir(parents=True, exist_ok=True)
        for name in ("encoder.onnx", "sequence.onnx", "model.json"):
            shutil.copy2(out_dir / name, APP_MODELS / name)
        (APP_MODELS / "model.json").write_text(
            json.dumps({**meta, "source_checkpoint": _rel(ckpt)}, indent=2)
        )
        print(f"installed into {APP_MODELS}")
