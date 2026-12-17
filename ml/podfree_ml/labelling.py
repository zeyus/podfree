"""Listening checks: short clips around candidate ads, judged in a local web page.

``label-prepare --source <dai|adlib> --set <name> -n 30`` samples candidate segments
and cuts a clip for each: the whole segment plus 10 s either side, or, for
segments over ``LONG_S``, the first and last 25 s around each boundary.
``label-serve --set <name>`` serves the page on 127.0.0.1. For each clip you
answer *ad*, *not ad*, *partly* (some of it is an ad, but the edges are off) or
*self-promo* (the creator's own plugs: Patreon, tours, merch, other shows, "like and
subscribe"; a separate category from sponsor reads and inserted ads), and can mark where
the ad really starts or ends, and separately where self-promo does (a clip can hold both).
``?only=0001,0048`` in the page URL limits the queue to those item ids. Answers are appended to
``data/labelling/<set>/answers.jsonl``. The latest answer per item counts, so
changing your mind is fine.

Sources:
* ``dai``: inserted ads found by the two-download diff. Checks the diff labels;
* ``adlib``: fingerprint-library hits. Checks the library;
* ``model``: a checkpoint's confident detections on val and test that the labels call
  content (``--ckpt``). Tells unlabelled ads (label gaps) apart from real false skips.
"""

from __future__ import annotations

import json
import random
import subprocess
import time
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

import polars as pl

from . import paths

LABEL_DIR = paths.DATA / "labelling"
CONTEXT_S = 10.0  # audio before and after a segment
LONG_S = 90.0  # longer segments get two boundary clips instead of one
EDGE_CLIP_S = 25.0  # inside the segment, per boundary clip


def _audio_path(eid: str) -> Path | None:
    p = paths.AUDIO_DIR / f"{eid}.opus"
    if p.exists():
        return p
    if "~" in eid:
        vid, which = eid.split("~", 1)
        p = paths.DATA / "dai" / vid / f"{which}.opus"
        if p.exists():
            return p
    return None


def _titles() -> dict[str, tuple[str, str]]:
    """videoID -> (show name, episode title), from the feed data."""
    from .rss import DISCOVER_LOG, RSS_MANIFEST_PQ

    shows = {}
    if DISCOVER_LOG.exists():
        for line in DISCOVER_LOG.read_text().splitlines():
            r = json.loads(line)
            if r.get("status") == "ok":
                shows[r["channelID"]] = r.get("name", "")
    out = {}
    if RSS_MANIFEST_PQ.exists():
        m = pl.read_parquet(RSS_MANIFEST_PQ, columns=["videoID", "channelID", "item_title"])
        for vid, ch, title in m.iter_rows():
            out[vid] = (shows.get(ch, ""), title)
    return out


MODEL_HI = 0.9  # start threshold for model candidates
MODEL_MIN_S = 10.0  # shorter disagreements are mostly boundary jitter


def _model_candidates(ckpt: Path, splits: tuple[str, ...] = ("val", "test")) -> list[dict]:
    """Spans a checkpoint skips (at ``MODEL_HI``) that the labels call content."""
    import torch

    from .dataset import load_episodes
    from .evaluate import false_spans
    from .model import load_checkpoint

    device = "cuda" if torch.cuda.is_available() else "cpu"
    model, _ = load_checkpoint(ckpt, map_location=device)
    model.to(device)
    step = model.cfg.frontend.step_seconds
    out = []
    for split in splits:
        eps = load_episodes(split, model.cfg.frontend)
        for f in false_spans(model, eps, device, MODEL_HI, MODEL_MIN_S):
            out.append(
                {
                    "episode_id": f.episode_id,
                    "start": f.start * step,
                    "end": f.end * step,
                    "info": f"{split}, {'overrun' if f.overrun else 'standalone'}, "
                    f"p(ad) {f.p_ad:.2f}",
                }
            )
    print(f"{len(out)} model candidates (>= {MODEL_MIN_S:.0f} s, labelled content)")
    return out


def _languages() -> dict[str, str]:
    """videoID -> two-letter language of the show (see ``rss.feed_languages``)."""
    from .rss import feed_languages

    return feed_languages()


def _candidates(source: str, ckpt: Path | None = None) -> list[dict]:
    if source == "model":
        if ckpt is None:
            raise SystemExit("--source model needs --ckpt")
        return _model_candidates(ckpt)
    if source == "dai":
        from .dai import DAI_LABELS_PQ

        df = pl.read_parquet(DAI_LABELS_PQ).filter(pl.col("origin") == "dai")
        # each inserted ad once: variant a and b carry different ads, so both count
        return [
            {"episode_id": r["episode_id"], "start": r["seg_start"], "end": r["seg_end"]}
            for r in df.iter_rows(named=True)
        ]
    if source == "adlib":
        from .adlib import ADLIB_MATCHES_PQ

        df = pl.read_parquet(ADLIB_MATCHES_PQ)
        return [
            {
                "episode_id": r["target"],
                "start": r["start"],
                "end": r["end"],
                "info": f"score {r['score']:.2f}, {'trusted' if r['trusted'] else 'untrusted'}",
            }
            for r in df.iter_rows(named=True)
        ]
    raise SystemExit(f"unknown source {source!r} (dai, adlib, model)")


def _cut(src: Path, start: float, end: float, dst: Path) -> None:
    subprocess.run(
        [
            "ffmpeg",
            "-nostdin",
            "-v",
            "error",
            "-y",
            "-ss",
            f"{max(0.0, start):.3f}",
            "-i",
            str(src),
            "-t",
            f"{end - max(0.0, start):.3f}",
            "-c:a",
            "libopus",
            "-b:a",
            "32k",
            str(dst),
        ],
        check=True,
    )


def prepare(
    source: str,
    name: str,
    n: int,
    seed: int = 0,
    ckpt: Path | None = None,
    langs: set[str] | None = None,
) -> None:
    """``langs``: keep only shows whose feed declares one of these languages (the
    listener must understand the speech to tell a host-read ad from the show)."""
    d = LABEL_DIR / name
    (d / "clips").mkdir(parents=True, exist_ok=True)
    items_path = d / "items.jsonl"
    existing = []
    if items_path.exists():
        existing = [json.loads(x) for x in items_path.read_text().splitlines() if x.strip()]
    have = {(it["episode_id"], round(it["start"], 1)) for it in existing}
    cands = [
        c
        for c in _candidates(source, ckpt)
        if (c["episode_id"], round(c["start"], 1)) not in have and _audio_path(c["episode_id"])
    ]
    if langs:
        lang = _languages()
        cands = [c for c in cands if lang.get(c["episode_id"].split("~")[0]) in langs]
    random.Random(seed).shuffle(cands)
    titles = _titles()
    new = []
    for c in cands[:n]:
        src = _audio_path(c["episode_id"])
        vid = c["episode_id"].split("~")[0]
        show, title = titles.get(vid, ("", ""))
        iid = f"{len(existing) + len(new):04d}"
        s, e = c["start"], c["end"]
        if e - s <= LONG_S:
            spans = [(s - CONTEXT_S, e + CONTEXT_S)]
        else:
            spans = [(s - CONTEXT_S, s + EDGE_CLIP_S), (e - EDGE_CLIP_S, e + CONTEXT_S)]
        clips = []
        for k, (a, b) in enumerate(spans):
            a = max(0.0, a)
            fname = f"{iid}_{k}.ogg"
            _cut(src, a, b, d / "clips" / fname)
            clips.append({"file": fname, "t0": a, "t1": b})
        new.append(
            {
                "id": iid,
                "source": source,
                "episode_id": c["episode_id"],
                "show": show,
                "title": title,
                "start": s,
                "end": e,
                "info": c.get("info", ""),
                "clips": clips,
            }
        )
        print(f"{iid}  {c['episode_id']}  {s:7.1f}-{e:7.1f}  {show[:40]}")
    with items_path.open("a") as f:
        for it in new:
            f.write(json.dumps(it) + "\n")
    print(f"{len(new)} new items ({len(existing) + len(new)} in set {name!r}) -> {d}")


def answers(name: str) -> dict[str, dict]:
    p = LABEL_DIR / name / "answers.jsonl"
    out: dict[str, dict] = {}
    if p.exists():
        for line in p.read_text().splitlines():
            if line.strip():
                r = json.loads(line)
                out[r["id"]] = r
    return out


def summary(name: str) -> None:
    items = [
        json.loads(x) for x in (LABEL_DIR / name / "items.jsonl").read_text().splitlines() if x
    ]
    ans = answers(name)
    counts: dict[str, int] = {}
    for it in items:
        a = ans.get(it["id"], {}).get("verdict", "unanswered")
        counts[a] = counts.get(a, 0) + 1
    print(f"set {name!r}: {len(items)} items:", counts)


def serve(name: str, port: int = 8765) -> None:
    d = LABEL_DIR / name
    if not (d / "items.jsonl").exists():
        raise SystemExit(f"no set {name!r}; run label-prepare first")

    class Handler(BaseHTTPRequestHandler):
        def _send(self, code: int, body: bytes, ctype: str) -> None:
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            self.path = urlsplit(self.path).path  # the page reads its query (?only=) itself
            if self.path in ("/", "/index.html"):
                return self._send(200, PAGE.encode(), "text/html; charset=utf-8")
            if self.path == "/items":
                items = [json.loads(x) for x in (d / "items.jsonl").read_text().splitlines() if x]
                body = json.dumps({"set": name, "items": items, "answers": answers(name)})
                return self._send(200, body.encode(), "application/json")
            if self.path.startswith("/clips/"):
                f = (d / "clips" / Path(self.path).name).resolve()
                if f.parent == (d / "clips").resolve() and f.exists():
                    return self._send(200, f.read_bytes(), "audio/ogg")
            self._send(HTTPStatus.NOT_FOUND, b"not found", "text/plain")

        def do_POST(self):
            if self.path != "/answer":
                return self._send(HTTPStatus.NOT_FOUND, b"not found", "text/plain")
            rec = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            keys = ("id", "verdict", "start", "end", "promo_start", "promo_end", "note")
            rec = {k: rec.get(k) for k in keys}
            rec["t"] = time.time()
            with (d / "answers.jsonl").open("a") as f:
                f.write(json.dumps(rec) + "\n")
            self._send(200, b"{}", "application/json")

        def log_message(self, *args):
            pass

    srv = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    print(f"labelling set {name!r}: open http://127.0.0.1:{port}/  (Ctrl+C to stop)")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    summary(name)


PAGE = r"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>podfree: is this an ad?</title>
<style>
:root { color-scheme: light dark; --ad: #d9822b; --ok: #2b8a3e; --no: #c92a2a; --sp: #5f3dc4; }
body { font: 16px/1.5 system-ui, sans-serif; max-width: 52rem; margin: 2rem auto; padding: 0 1rem; }
h1 { font-size: 1.2rem; margin: 0 0 .25rem; }
.meta { opacity: .75; font-size: .9rem; }
.clip { margin: 1.25rem 0; }
.bar { position: relative; height: 2.5rem; background: #8883; border-radius: 6px; cursor: pointer; }
.seg { position: absolute; top: 0; bottom: 0; background: color-mix(in srgb, var(--ad) 45%, transparent); }
.mark { position: absolute; top: -4px; bottom: -4px; width: 3px; background: currentColor; }
.mark.promo { background: var(--sp); }
.head { position: absolute; top: 0; bottom: 0; width: 2px; background: #3b82f6; }
.times { display: flex; justify-content: space-between; font-size: .8rem; opacity: .7; }
button { font: inherit; padding: .5rem 1rem; border-radius: 6px; border: 1px solid #8886; background: none; cursor: pointer; }
button.v-ad { border-color: var(--ok); } button.v-not_ad { border-color: var(--no); } button.v-partly { border-color: var(--ad); } button.v-selfpromo { border-color: var(--sp); }
button.sel { color: white; } button.v-ad.sel { background: var(--ok); } button.v-not_ad.sel { background: var(--no); } button.v-partly.sel { background: var(--ad); } button.v-selfpromo.sel { background: var(--sp); }
.row { display: flex; gap: .5rem; flex-wrap: wrap; align-items: center; margin: .75rem 0; }
input[type=text] { flex: 1; font: inherit; padding: .4rem; }
kbd { border: 1px solid #8886; border-radius: 3px; padding: 0 .3rem; font-size: .8rem; }
.progress { font-size: .9rem; }
</style></head><body>
<div class="row"><span class="progress" id="progress"></span>
  <button id="prev">&larr; Prev</button><button id="next">Next &rarr;</button>
  <button id="todo">Next unanswered</button></div>
<h1 id="title"></h1><div class="meta" id="meta"></div>
<div id="clips"></div>
<div class="row">
  <button class="v-ad" data-v="ad">Ad <kbd>Y</kbd></button>
  <button class="v-not_ad" data-v="not_ad">Not an ad <kbd>N</kbd></button>
  <button class="v-partly" data-v="partly">Partly / edges off <kbd>P</kbd></button>
  <button class="v-selfpromo" data-v="selfpromo">Self-promo <kbd>S</kbd></button>
</div>
<div class="row">
  <button id="mstart">Ad starts here <kbd>[</kbd></button>
  <button id="mend">Ad ends here <kbd>]</kbd></button>
  <button id="pstart">Self-promo starts <kbd>{</kbd></button>
  <button id="pend">Self-promo ends <kbd>}</kbd></button>
  <span id="marks" class="meta"></span>
</div>
<div class="row"><input type="text" id="note" placeholder="Note (optional)"></div>
<p class="meta">The shaded part is the candidate. <kbd>Space</kbd> plays or pauses the first clip;
<kbd>Tab</kbd> then <kbd>Space</kbd> the next. Click the bar to seek. Marks use the playing clip's
position. Answers save at once.</p>
<script>
let items = [], answers = {}, i = 0, marks = {};
const $ = (id) => document.getElementById(id);
const fmt = (t) => { t = Math.max(0, t); const m = Math.floor(t / 60), s = (t % 60).toFixed(1); return `${m}:${s.padStart(4, "0")}`; };
let audios = [], active = null;

async function load() {
  const r = await (await fetch("/items")).json();
  items = r.items; answers = r.answers;
  const only = new URLSearchParams(location.search).get("only");
  if (only) { const ids = new Set(only.split(",").map((x) => x.trim())); items = items.filter((it) => ids.has(it.id)); }
  document.title = `podfree labelling: ${r.set}`;
  i = items.findIndex((it) => !answers[it.id]); if (i < 0) i = 0;
  show();
}
function show() {
  audios.forEach((a) => a.pause());
  const it = items[i], ans = answers[it.id] || {};
  marks = { start: ans.start ?? null, end: ans.end ?? null, promo_start: ans.promo_start ?? null, promo_end: ans.promo_end ?? null };
  const done = items.filter((x) => answers[x.id]).length;
  $("progress").textContent = `${i + 1} / ${items.length} (${done} answered) · clip ${it.id}`;
  $("title").textContent = it.show ? `${it.show}: ${it.title}` : it.episode_id;
  $("meta").textContent = `${it.source} candidate ${fmt(it.start)} to ${fmt(it.end)} (${(it.end - it.start).toFixed(0)} s)` + (it.info ? ` | ${it.info}` : "") + ` | ${it.episode_id}`;
  $("note").value = ans.note || "";
  document.querySelectorAll("[data-v]").forEach((b) => b.classList.toggle("sel", b.dataset.v === ans.verdict));
  const box = $("clips"); box.innerHTML = ""; audios = [];
  it.clips.forEach((c, k) => {
    const d = document.createElement("div"); d.className = "clip";
    const label = it.clips.length > 1 ? (k === 0 ? "Start of the candidate" : "End of the candidate") : "Candidate with context";
    d.innerHTML = `<div class="meta">${label}</div><audio controls preload="auto" src="/clips/${c.file}" style="width:100%"></audio>
      <div class="bar"><div class="seg"></div><div class="head"></div></div>
      <div class="times"><span>${fmt(c.t0)}</span><span>${fmt(c.t1)}</span></div>`;
    box.appendChild(d);
    const a = d.querySelector("audio"), bar = d.querySelector(".bar"), len = c.t1 - c.t0;
    const pct = (t) => `${(100 * (t - c.t0) / len).toFixed(2)}%`;
    const seg = d.querySelector(".seg");
    seg.style.left = pct(Math.max(c.t0, it.start)); seg.style.right = `${(100 - 100 * (Math.min(c.t1, it.end) - c.t0) / len).toFixed(2)}%`;
    for (const key of ["start", "end", "promo_start", "promo_end"]) {
      const m = document.createElement("div"); m.className = key.startsWith("promo") ? "mark promo" : "mark"; m.dataset.mark = key; bar.appendChild(m);
    }
    bar.onclick = (e) => { const r = bar.getBoundingClientRect(); a.currentTime = len * (e.clientX - r.left) / r.width; a.play(); };
    a.ontimeupdate = () => { d.querySelector(".head").style.left = pct(c.t0 + a.currentTime); };
    a.onplay = () => { active = { a, c }; audios.forEach((o) => o !== a && o.pause()); };
    a.dataset.t0 = c.t0; audios.push(a);
    d.drawMarks = () => d.querySelectorAll(".mark").forEach((m) => {
      const t = marks[m.dataset.mark]; m.style.display = t != null && t >= c.t0 && t <= c.t1 ? "" : "none"; if (t != null) m.style.left = pct(t);
    });
  });
  active = audios.length ? { a: audios[0], c: it.clips[0] } : null;
  drawMarks();
}
function drawMarks() {
  document.querySelectorAll(".clip").forEach((d) => d.drawMarks());
  const f = (k, label) => (marks[k] != null ? `${label} ${fmt(marks[k])}` : "");
  $("marks").textContent = [f("start", "ad start"), f("end", "ad end"), f("promo_start", "self-promo start"), f("promo_end", "self-promo end")].filter(Boolean).join(", ");
}
async function save(verdict) {
  const it = items[i];
  verdict = verdict || (answers[it.id] || {}).verdict || null;
  const rec = { id: it.id, verdict, start: marks.start, end: marks.end, promo_start: marks.promo_start, promo_end: marks.promo_end, note: $("note").value };
  answers[it.id] = rec;
  await fetch("/answer", { method: "POST", body: JSON.stringify(rec) });
}
function mark(key) { if (!active) return; marks[key] = +active.a.dataset.t0 + active.a.currentTime; drawMarks(); save(); }
async function verdict(v) { await save(v); if (i < items.length - 1) { i++; show(); } else show(); }
document.querySelectorAll("[data-v]").forEach((b) => (b.onclick = () => verdict(b.dataset.v)));
$("prev").onclick = () => { if (i > 0) { i--; show(); } };
$("next").onclick = () => { if (i < items.length - 1) { i++; show(); } };
$("todo").onclick = () => { const j = items.findIndex((it) => !answers[it.id]); if (j >= 0) { i = j; show(); } };
$("mstart").onclick = () => mark("start"); $("mend").onclick = () => mark("end");
$("pstart").onclick = () => mark("promo_start"); $("pend").onclick = () => mark("promo_end");
$("note").onchange = () => save();
document.addEventListener("keydown", (e) => {
  if (e.target.tagName === "INPUT") return;
  const k = e.key.toLowerCase();
  if (k === "y") verdict("ad"); else if (k === "n") verdict("not_ad"); else if (k === "p") verdict("partly");
  else if (k === "s") verdict("selfpromo");
  else if (k === "[") mark("start"); else if (k === "]") mark("end");
  else if (k === "{") mark("promo_start"); else if (k === "}") mark("promo_end");
  else if (k === " " && active && e.target.tagName !== "BUTTON") { e.preventDefault(); active.a.paused ? active.a.play() : active.a.pause(); }
  else if (k === "arrowright") $("next").click(); else if (k === "arrowleft") $("prev").click();
});
load();
</script></body></html>
"""
