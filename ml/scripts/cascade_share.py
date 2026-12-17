"""Cascade budget: if the acoustic model (e2e-1) gates where the speech model runs, what
share of the audio must the speech model see to keep a given share of host-read ad steps?
Steps are gated after max-pooling the acoustic score over +-W steps (speech context)."""

import glob

import numpy as np
import torch
import torch.nn.functional as F

for split in ("train", "val"):
    sc, lab, org = [], [], []
    for p in sorted(glob.glob("data/probe/*.npz")):
        f = np.load(p)
        if str(f["split"]) != split:
            continue
        sc.append(1 - f["probs"][:, 0].astype(np.float32))
        lab.append(f["lab"])
        org.append(f["origin"])
    for w in (0, 10, 60):  # 0, 5 s, 30 s either side
        s = np.concatenate(
            [F.max_pool1d(torch.from_numpy(x)[None], 2 * w + 1, 1, w)[0].numpy() for x in sc]
        )
        lb, og = np.concatenate(lab), np.concatenate(org)
        hr = s[(lb > 0) & (og == 1)]
        out = f"{split:5s} +-{w / 2:4.0f} s: host-read recall when run on"
        for share in (0.05, 0.1, 0.2, 0.3, 0.5):
            thr = np.quantile(s, 1 - share)
            out += f" {share:.0%}: {(hr > thr).mean():.2f} |"
        print(out)
