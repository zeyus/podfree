"""Compact cargo-about JSON (stdin) for the app's license page (stdout).

One entry per distinct license text, with the crates under it:
``[{"packages": ["name", ...], "text": "..."}]``. The app registers them with
Flutter's ``LicenseRegistry``. Run via ``melos run app:licenses``.
"""

import json
import re
import sys

about = json.load(sys.stdin)
by_text: dict[str, set[str]] = {}
for lic in about["licenses"]:
    text = lic["text"].strip()
    key = re.sub(r"\s+", " ", text)
    entry = by_text.setdefault(key, set())
    for used in lic["used_by"]:
        c = used["crate"]
        if c["name"] != "podfree_core":
            entry.add(c["name"])
texts = {re.sub(r"\s+", " ", l["text"].strip()): l["text"].strip() for l in about["licenses"]}
out = [
    {"packages": sorted(pkgs), "text": texts[k]}
    for k, pkgs in sorted(by_text.items(), key=lambda kv: sorted(kv[1])[:1])
    if pkgs
]
json.dump(out, sys.stdout, ensure_ascii=False, separators=(",", ":"))
