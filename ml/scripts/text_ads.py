"""Ads from the transcripts' text (the bench's Phase 4): a second, independent view to
find ads SponsorBlock left unlabelled.

Run from ml/ after ``scripts/transcribe.py``:

* ``fit``: every whisper segment (with one segment of context on each side) as hashed
  word 1-2-grams -> logistic regression, labelled by the share of its steps that are
  ads. English train is scored out of fold (5 folds grouped by show, so a show's own
  sponsors never help score it); val and test by a model fit on all of train ->
  ``data/text_ads/segments.parquet``.
* ``report``: how well text separates ads from content (segment AUC by label source),
  which cue phrases fire where, the strongest n-grams, and the check that matters: the
  text score of the listening clips the user judged (``data/labelling/model-*``: a
  model's confident false skips, judged ad / partly / not an ad).
* ``spans <threshold>``: content-labelled stretches the text calls ads ->
  ``data/text_ads/gaps.parquet`` (episode_id, start, end in steps, score).
"""

from __future__ import annotations

import json
import re
import sys
import zlib
from itertools import pairwise
from pathlib import Path

import numpy as np
import polars as pl
import torch

sys.path.insert(0, str(Path(__file__).parent))
import hostread_bench as H

TRANSCRIPTS = Path("data/transcripts")
OUT = Path("data/text_ads")
DIM = 1 << 18
STEP = 0.5
WORD = re.compile(r"[a-z0-9']+")
CUES = {
    "brought to you by": r"brought to you by",
    "sponsor": r"\bsponsor(?:ed|s|ing)?\b",
    "promo/offer code": r"\b(?:promo|offer|coupon|discount) code\b",
    "use code": r"\buse (?:the )?code\b",
    "% off": r"(?:\d+ ?%|percent) off\b",
    "free trial": r"\bfree trial\b",
    "dot com slash": r"(?:dot com|\.com) ?(?:slash|/)",
    "go to X.com": r"\b(?:go|head) (?:on )?(?:over )?to \w+(?: dot com|\.com)",
    "patreon": r"\bpatreon\b",
    "subscribe/review": r"\b(?:subscribe|rate and review|leave (?:us )?a review)\b",
    "tickets/tour": r"\b(?:tickets|tour dates)\b",
}


def load_segments(i: str) -> list[list]:
    return json.loads((TRANSCRIPTS / f"{i}.json").read_text())


def segment_table(ids: list[str], split: str) -> pl.DataFrame:
    """One row per whisper segment: text with context, its step span and label mix."""
    idx = H.index(None).select("episode_id", "channel_id")
    chan = dict(idx.iter_rows())
    rows = []
    for i in ids:
        if not (TRANSCRIPTS / f"{i}.json").exists():
            continue
        segs = load_segments(i)
        m = H.load_meta(i)
        lab, org, conf = m["labels"], m["origin"], m["confuser"]
        n = len(lab)
        for k, (s, e, text) in enumerate(segs):
            a, b = int(s / STEP), min(int(np.ceil(e / STEP)), n)
            if b <= a:
                continue
            ctx = " ".join(t for _, _, t in segs[max(k - 1, 0) : k + 2])
            seg_lab = lab[a:b] > 0
            rows.append(
                {
                    "episode_id": i,
                    "channel_id": chan[i],
                    "split": split,
                    "a": a,
                    "b": b,
                    "text": text,
                    "ctx": ctx,
                    "ad_frac": float(seg_lab.mean()),
                    "host_frac": float((seg_lab & (org[a:b] == 1)).mean()),
                    "dai_frac": float((seg_lab & (org[a:b] == 2)).mean()),
                    "conf_frac": float(conf[a:b].mean()),
                }
            )
    return pl.DataFrame(rows)


def grams(text: str) -> list[int]:
    w = WORD.findall(text.lower())
    toks = w + [f"{x} {y}" for x, y in pairwise(w)]
    return sorted({zlib.crc32(t.encode()) % DIM for t in toks}) or [0]


class Bag(torch.nn.Module):
    def __init__(self):
        super().__init__()
        self.emb = torch.nn.EmbeddingBag(DIM, 1, mode="sum")
        torch.nn.init.zeros_(self.emb.weight)
        self.bias = torch.nn.Parameter(torch.zeros(1))

    def forward(self, flat, offsets):
        return self.emb(flat, offsets)[:, 0] + self.bias


def _pack(texts: list[str]):
    g = [grams(t) for t in texts]
    offsets = torch.tensor(np.r_[0, np.cumsum([len(x) for x in g])[:-1]], dtype=torch.long)
    flat = torch.tensor([v for x in g for v in x], dtype=torch.long)
    return flat, offsets


def fit_model(texts: list[str], y: np.ndarray, epochs: int = 6, l2: float = 1e-6) -> Bag:
    torch.manual_seed(0)
    model = Bag()
    opt = torch.optim.Adam(model.parameters(), lr=0.05)
    yt = torch.from_numpy(y.astype(np.float32))
    pos_w = torch.tensor((1 - y.mean()) / max(y.mean(), 1e-6))
    g = torch.Generator().manual_seed(0)
    for _ in range(epochs):
        perm = torch.randperm(len(texts), generator=g).tolist()
        for a in range(0, len(perm), 2048):
            b = perm[a : a + 2048]
            flat, off = _pack([texts[j] for j in b])
            loss = (
                torch.nn.functional.binary_cross_entropy_with_logits(
                    model(flat, off), yt[b], pos_weight=pos_w
                )
                + l2 * model.emb.weight.pow(2).sum()
            )
            opt.zero_grad()
            loss.backward()
            opt.step()
    return model


def predict(model: Bag, texts: list[str]) -> np.ndarray:
    out = []
    with torch.no_grad():
        for a in range(0, len(texts), 8192):
            out.append(torch.sigmoid(model(*_pack(texts[a : a + 8192]))).numpy())
    return np.concatenate(out) if out else np.zeros(0)


def fit(lang: str = "en", folds: int = 5) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    tabs = {
        sp: segment_table(H.index(lang, (sp,))["episode_id"].to_list(), sp)
        for sp in ("train", "val", "test")
    }
    tr = tabs["train"]
    y = (tr["ad_frac"].to_numpy() > 0.5).astype(np.float32)
    texts = tr["ctx"].to_list()
    fold = np.array([zlib.crc32(c.encode()) % folds for c in tr["channel_id"]])
    oof = np.zeros(len(tr))
    for f in range(folds):
        m = fit_model([t for t, k in zip(texts, fold, strict=True) if k != f], y[fold != f])
        oof[fold == f] = predict(m, [t for t, k in zip(texts, fold, strict=True) if k == f])
        print(f"fold {f}: {int((fold == f).sum())} segments", flush=True)
    full = fit_model(texts, y)
    torch.save(full.state_dict(), OUT / "bag.pt")
    out = [tr.with_columns(pl.Series("score", oof, dtype=pl.Float64))]
    for sp in ("val", "test"):
        t = tabs[sp]
        out.append(
            t.with_columns(pl.Series("score", predict(full, t["ctx"].to_list()), dtype=pl.Float64))
        )
    pl.concat(out).write_parquet(OUT / "segments.parquet")
    print({sp: t.height for sp, t in tabs.items()}, "segments")


def _verdicts() -> pl.DataFrame:
    rows = []
    for d in sorted(Path("data/labelling").glob("model-*")):
        items = {r["id"]: r for r in map(json.loads, (d / "items.jsonl").read_text().splitlines())}
        last = {}
        for r in map(json.loads, (d / "answers.jsonl").read_text().splitlines()):
            last[r["id"]] = r
        for k, r in last.items():
            if r.get("verdict"):
                it = items[k]
                rows.append(
                    {
                        "round": d.name,
                        "episode_id": it["episode_id"],
                        "start": it["start"],
                        "end": it["end"],
                        "verdict": r["verdict"],
                    }
                )
    return pl.DataFrame(rows)


def report() -> None:
    seg = pl.read_parquet(OUT / "segments.parquet")
    print("== segment AUC (text score; label = > half the segment's steps)")
    for sp in ("train", "val", "test"):
        s = seg.filter(pl.col("split") == sp)
        sc = s["score"].to_numpy()
        cont = s["ad_frac"].to_numpy() == 0
        cells = []
        for nm, col in (("host-read", "host_frac"), ("inserted", "dai_frac")):
            pos = s[col].to_numpy() > 0.5
            if pos.sum():
                cells.append(
                    f"{nm} {H.auc(sc[pos], sc[cont]):.3f} "
                    f"rec@1% {H.recall_at(sc[pos], sc[cont], 0.01):.3f} (n {pos.sum()})"
                )
        conf = (s["conf_frac"].to_numpy() > 0.5) & cont
        if conf.sum():
            cells.append(f"intro/preview vs content {H.auc(sc[conf], sc[cont & ~conf]):.3f}")
        print(f"   {sp:5s} " + " | ".join(cells))
    print("== cue phrases (all splits): hits in ad / content segments")
    txt = seg["text"].str.to_lowercase()
    ad = seg["ad_frac"].to_numpy() > 0.5
    for nm, pat in CUES.items():
        hit = txt.str.contains(pat).to_numpy()
        print(f"   {nm:18s} ad {int((hit & ad).sum()):5d}  content {int((hit & ~ad).sum()):5d}")
    print("== listening verdicts (model false skips): max / mean text score in the clip")
    v = _verdicts()
    scored = []
    for r in v.iter_rows(named=True):
        s = seg.filter(
            (pl.col("episode_id") == r["episode_id"])
            & (pl.col("b") * STEP > r["start"])
            & (pl.col("a") * STEP < r["end"])
        )
        if s.height:
            scored.append({**r, "max": s["score"].max(), "mean": s["score"].mean()})
    sv = pl.DataFrame(scored)
    print(
        sv.group_by("verdict")
        .agg(pl.len(), pl.col("max").median().alias("median max"), pl.col("mean").median())
        .sort("verdict")
    )
    a = sv.filter(pl.col("verdict") == "ad")["max"].to_numpy()
    n = sv.filter(pl.col("verdict") == "not_ad")["max"].to_numpy()
    if len(a) and len(n):
        print(f"   ad vs not_ad AUC (max score): {H.auc(a, n):.3f} ({len(a)} vs {len(n)})")
    sv.write_parquet(OUT / "verdicts.parquet")
    _top_grams()


def _top_grams(k: int = 25) -> None:
    m = Bag()
    m.load_state_dict(torch.load(OUT / "bag.pt"))
    w = m.emb.weight[:, 0].detach().numpy()
    seg = pl.read_parquet(OUT / "segments.parquet").filter(pl.col("split") == "train")
    vocab: dict[int, str] = {}
    for t in seg["ctx"].to_list()[:200_000]:
        ws = WORD.findall(t.lower())
        for tok in ws + [f"{x} {y}" for x, y in pairwise(ws)]:
            vocab.setdefault(zlib.crc32(tok.encode()) % DIM, tok)
    top = sorted(vocab, key=lambda h: -w[h])[:k]
    print("== strongest ad n-grams:", ", ".join(vocab[h] for h in top))


def spans(threshold: float) -> None:
    """Content-labelled segments with a text score above ``threshold``, merged when
    under 10 s apart -> gaps.parquet."""
    seg = pl.read_parquet(OUT / "segments.parquet")
    rows = []
    for (i,), s in seg.sort("a").group_by("episode_id", maintain_order=True):
        hot = s.filter((pl.col("score") > threshold) & (pl.col("ad_frac") < 0.5))
        cur = None
        for a, b, sc, sp in hot.select("a", "b", "score", "split").iter_rows():
            if cur and a - cur[1] <= 20:
                cur[1], cur[2] = b, max(cur[2], sc)
            else:
                if cur:
                    rows.append((i, *cur))
                cur = [a, b, sc, sp]
        if cur:
            rows.append((i, *cur))
    df = pl.DataFrame(rows, schema=["episode_id", "start", "end", "score", "split"], orient="row")
    df.write_parquet(OUT / "gaps.parquet")
    print(
        df.group_by("split").agg(
            pl.len(), ((pl.col("end") - pl.col("start")).sum() * STEP / 60).alias("minutes")
        )
    )


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "fit":
        fit()
    elif cmd == "report":
        report()
    elif cmd == "spans":
        spans(float(sys.argv[2]))
    else:
        raise SystemExit(__doc__)
