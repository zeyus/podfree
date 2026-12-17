#!/usr/bin/env python3
"""Builds the ad detector for the web version: compiles rust/web to WebAssembly,
compressed as web/detector/core.bin (the worker unpacks it, so the download is
small whether or not the host compresses), and writes web/detector/manifest.json, which tells the
page what to fetch (the core, and the model that's bundled as an asset).

Run by `melos run app:web:build`, before `flutter build web`.
"""

import gzip
import hashlib
import json
import subprocess
from pathlib import Path

APP = Path(__file__).resolve().parent.parent
CRATE = APP / "rust/web"
OUT = APP / "web/detector"
MODELS = APP / "assets/models"

subprocess.run(["cargo", "build", "--release", "--locked"], cwd=CRATE, check=True)
wasm = CRATE / "target/wasm32-unknown-unknown/release/podfree_web.wasm"
core = OUT / "core.bin"
# mtime=0: the same core always gives the same file.
core.write_bytes(gzip.compress(wasm.read_bytes(), 9, mtime=0))

# Where the built site serves each file, relative to its base address.
files = [("core", core, "detector/core.bin")] + [
    (name, MODELS / file, f"assets/assets/models/{file}")
    for name, file in [
        ("encoder", "encoder.onnx"),
        ("sequence", "sequence.onnx"),
        ("meta", "model.json"),
    ]
]


def digest(paths: list[Path]) -> str:
    h = hashlib.sha1()
    for p in paths:
        h.update(p.read_bytes())
    return h.hexdigest()[:12]


manifest = {
    # Names the browser's copy: a new one is fetched when this changes.
    "id": digest([p for _, p, _ in files]),
    # As NativeAdAnalyzer.load computes it.
    "model": digest([p for name, p, _ in files if name != "core"]),
    "files": [
        {"name": name, "url": url, "size": p.stat().st_size} for name, p, url in files
    ],
}
(OUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
total = sum(f["size"] for f in manifest["files"]) / 2**20
print(f"Web detector {manifest['id']}: {total:.1f} MB to download")
