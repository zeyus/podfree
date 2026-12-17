"""Where a checkpoint's errors come from: metrics per show and per language, from the
predictions ``scripts/postproc_hgf.py dump`` cached in ``data/preds/<name>``.

  uv run python scripts/breakdown.py <name> [hi]

Per show: hours, falsely skipped seconds (and how many fall in the first 5.5 min), ad
minutes and recall, the cumulative share of false skips and the split's false s/h
without that show. Per language (``rss.feed_languages``: the feed's ``<language>`` tag,
with ``rss.LANG_FIX`` for feeds that declare the wrong one): recall split by label
source, and false s/h. The two DAI downloads of one episode (``~a`` / ``~b``) count as two episodes, as in
``evaluate``.
"""

from __future__ import annotations

import sys
from collections import defaultdict
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
import postproc_hgf as P

from podfree_ml import dataset as D
from podfree_ml import evaluate as E
from podfree_ml import postprocess as pp
from podfree_ml.labelling import _languages, _titles

OPENING = 660  # steps: the first 5.5 min


def main(name: str, hi: float = pp.PostConfig().hi) -> None:
    lang, titles = _languages(), _titles()
    post = pp.PostConfig(hi=hi, lo=min(pp.PostConfig().lo, hi - 0.1))
    for split in P.SPLITS:
        f = np.load(P.PREDS / name / f"{split}.npz")
        eps = {e.episode_id: e for e in D.load_episodes(split)}
        by_show: dict[str, E.Counts] = defaultdict(E.Counts)
        by_lang: dict[str, E.Counts] = defaultdict(E.Counts)
        n_eps: dict[str, int] = defaultdict(int)
        opening: dict[str, float] = defaultdict(float)
        for i in P._episodes(f):
            probs, lab = f[f"probs/{i}"], f[f"labels/{i}"]
            origin = f[f"origin/{i}"] if f"origin/{i}" in f.files else None
            segs = pp.segments(probs, 0.5, post, f[f"energy/{i}"].astype(np.float32))
            c = E.score(lab, probs, segs, 0.5, origin)
            pred = np.zeros(len(lab), bool)
            for s in segs:
                pred[round(s.start / 0.5) : round(s.end / 0.5)] = True
            ch = eps[i].channel_id
            by_show[ch] += c
            n_eps[ch] += 1
            opening[ch] += float((pred & (lab == 0))[:OPENING].sum() * 0.5)
            by_lang[lang.get(eps[i].video_id, "?")] += c
        show = {e.channel_id: titles.get(e.video_id, ("?",))[0] for e in eps.values()}
        total = E.Counts()
        for c in by_show.values():
            total += c
        tot_f, tot_h = total.content_skipped, total.seconds / 3600
        print(
            f"== {split} at hi {hi}: {len(by_show)} shows, {tot_h:.1f} h, "
            f"false skips {tot_f:.0f} s = {tot_f / tot_h:.1f} s/h"
        )
        print(
            f"   {'show':34s} eps  hours  false_s  opening  s/h    ad_min  recall"
            "  cum   s/h without"
        )
        cum = 0.0
        for ch, c in sorted(by_show.items(), key=lambda kv: -kv[1].content_skipped):
            cum += c.content_skipped
            h = c.seconds / 3600
            rest = (tot_f - c.content_skipped) / (tot_h - h)
            rec = c.ad_hit / c.ad if c.ad else float("nan")
            print(
                f"   {show[ch][:34]:34s} {n_eps[ch]:3d} {h:6.1f} {c.content_skipped:8.0f} "
                f"{opening[ch]:7.0f} {c.content_skipped / h:6.1f} {c.ad / 60:6.1f}  {rec:6.3f}"
                f"  {cum / max(tot_f, 1e-9):4.0%}  {rest:6.1f}"
            )
        print("   by language:")
        for code, c in sorted(by_lang.items(), key=lambda kv: -kv[1].seconds):
            s = c.summary()
            print(
                f"   {code:3s} {s['hours']:5.1f} h, ads {c.ad / 60:5.1f} min: recall "
                f"{s['ad_recall']:.3f} (host-read {s['sb_recall']:.3f}, inserted "
                f"{s['dai_recall']:.3f}), false {s['false_skip_s_per_h']:5.1f} s/h"
            )


if __name__ == "__main__":
    main(sys.argv[1], *(float(x) for x in sys.argv[2:3]))
