"""Whisper-tiny encoder: size, CPU speed, ONNX export and int8 quantisation."""

import os
import time

import numpy as np
import onnxruntime as ort
import torch
from transformers import WhisperModel

D = "data/models/whisper-tiny"
OUT = "data/models"
enc = WhisperModel.from_pretrained(D).encoder.eval()
n = sum(p.numel() for p in enc.parameters())
print(f"encoder params {n / 1e6:.2f} M (fp32 {n * 4 / 2**20:.1f} MiB)")
x = torch.randn(1, 80, 3000)  # one 30 s chunk of log-mel

for th in (1, 4):
    torch.set_num_threads(th)
    with torch.no_grad():
        enc(x)
        t = time.perf_counter()
        for _ in range(3):
            enc(x)
    dt = (time.perf_counter() - t) / 3
    print(f"torch cpu {th} thread(s): {dt:.3f} s per 30 s chunk -> {30 / dt:.0f}x real time")

onnx_path = f"{OUT}/whisper_tiny_encoder.onnx"


class Wrap(torch.nn.Module):
    def __init__(self, e):
        super().__init__()
        self.e = e

    def forward(self, mel):
        return self.e(mel).last_hidden_state


torch.onnx.export(
    Wrap(enc),
    (x,),
    onnx_path,
    input_names=["mel"],
    output_names=["h"],
    opset_version=17,
    dynamo=False,
)
from onnxruntime.quantization import QuantType, quantize_dynamic

q_path = f"{OUT}/whisper_tiny_encoder.int8.onnx"
quantize_dynamic(onnx_path, q_path, weight_type=QuantType.QInt8)
with torch.no_grad():
    ref = Wrap(enc)(x).numpy()
for p in (onnx_path, q_path):
    for th in (1, 4):
        so = ort.SessionOptions()
        so.intra_op_num_threads = th
        s = ort.InferenceSession(p, so, providers=["CPUExecutionProvider"])
        out = s.run(None, {"mel": x.numpy()})[0]
        t = time.perf_counter()
        for _ in range(3):
            s.run(None, {"mel": x.numpy()})
        dt = (time.perf_counter() - t) / 3
        cos = (out * ref).sum(-1) / (np.linalg.norm(out, axis=-1) * np.linalg.norm(ref, axis=-1))
        print(
            f"{os.path.basename(p)}: {os.path.getsize(p) / 2**20:.1f} MiB, ort {th} thr "
            f"{dt:.3f} s/chunk ({30 / dt:.0f}x), cos vs torch {cos.mean():.4f}"
        )
import onnx

ops = sorted({nd.op_type for nd in onnx.load(onnx_path).graph.node})
print("onnx ops:", ", ".join(ops))
