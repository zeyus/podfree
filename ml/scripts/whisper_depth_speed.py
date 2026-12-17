"""Size and 1-thread CPU speed of whisper-tiny's encoder cut after the conv stem or
after block k (k = 1..4), per 30 s chunk."""

import time

import torch
import torch.nn.functional as F
from transformers import WhisperModel

torch.set_num_threads(1)
enc = WhisperModel.from_pretrained("data/models/whisper-tiny").encoder.eval()
x = torch.randn(1, 80, 3000)


def run(depth: int) -> torch.Tensor:
    h = F.gelu(enc.conv2(F.gelu(enc.conv1(x)))).permute(0, 2, 1)
    if depth == 0:
        return h
    h = h + enc.embed_positions.weight
    for layer in enc.layers[:depth]:
        h = layer(h, None)
        h = h[0] if isinstance(h, tuple) else h
    return h


stem = sum(p.numel() for m in (enc.conv1, enc.conv2) for p in m.parameters())
block = sum(p.numel() for p in enc.layers[0].parameters())
pos = enc.embed_positions.weight.numel()
for depth in range(5):
    n = stem + (pos + depth * block if depth else 0)
    with torch.no_grad():
        run(depth)
        t = time.perf_counter()
        for _ in range(5):
            run(depth)
    dt = (time.perf_counter() - t) / 5
    name = "stem" if depth == 0 else f"stem+{depth} block{'s' if depth > 1 else ''}"
    print(
        f"{name:15s} {n / 1e6:5.2f} M params ({n * 2 / 2**20:4.1f} MiB fp16)  "
        f"{dt:.3f} s/chunk  {30 / dt:5.0f}x real time"
    )
