#!/usr/bin/env python3
"""HELPER (M0-14, Kaviya) -- Arul may replace this with the real spec validator.

Recomputes `text_sha256` for every [[requirement]] in spec/requirements.toml and
checks the PRD priority-tag scan (rule V-REQ-003) and ID uniqueness (V-ID-001).
Canonical hash rule: see spec/README.md, section "Requirement text hash".

  python3 tooling/spec/hash_requirements.py            # check; exit 1 on any problem
  python3 tooling/spec/hash_requirements.py --write    # rewrite text_sha256 values in place

Python 3.11+ stdlib only (tomllib).
"""
import hashlib, re, sys, tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOGUE = ROOT / "spec" / "requirements.toml"
PRD = "product/PRODUCT_REQUIREMENTS.md"
TAG = re.compile(r"^- P[012]:")


def source_text(file, line, line_end=None):
    """Canonical text: lines line..line_end (1-based, inclusive), each with trailing
    whitespace (spaces, tabs, CR) stripped, joined with LF, no trailing newline."""
    lines = (ROOT / file).read_bytes().decode("utf-8").split("\n")
    end = line_end or line
    chunk = [l.rstrip(" \t\r") for l in lines[line - 1:end]]
    return "\n".join(chunk)


def sha(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def main():
    write = "--write" in sys.argv
    data = tomllib.loads(CATALOGUE.read_text(encoding="utf-8"))
    reqs = data["requirement"]
    problems, computed = [], {}
    seen = set()
    for r in reqs:
        if r["id"] in seen:
            problems.append(f"V-ID-001 duplicate id {r['id']}")
        seen.add(r["id"])
        s = r["source"]
        h = sha(source_text(s["file"], s["line"], s.get("line_end")))
        computed[r["id"]] = h
        if h != r["text_sha256"]:
            problems.append(f"V-SPC-001 hash mismatch {r['id']}")
    # V-REQ-003: every tagged PRD bullet must be the first source line of some requirement
    covered = {s["source"]["line"] for s in reqs if s["source"]["file"] == PRD}
    prd = (ROOT / PRD).read_text(encoding="utf-8").split("\n")
    tagged = [i + 1 for i, l in enumerate(prd) if TAG.match(l)]
    for n in tagged:
        if n not in covered:
            problems.append(f"V-REQ-003 PRD line {n} tagged but has no ID")
    print(f"requirements: {len(reqs)}; tagged PRD bullets: {len(tagged)}; "
          f"tagged bullets with ID: {len([n for n in tagged if n in covered])}")
    if write:
        text = CATALOGUE.read_text(encoding="utf-8")
        for rid, h in computed.items():
            text = re.sub(r'(id = "%s"\n(?:(?!\[\[requirement\]\]).*\n)*?text_sha256 = )"[0-9a-f]*"' % re.escape(rid),
                          lambda m: m.group(1) + '"%s"' % h, text, count=1)
        CATALOGUE.write_text(text, encoding="utf-8")
        print("hashes written")
        return 0
    for p in problems:
        print(p)
    print("OK" if not problems else f"{len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
