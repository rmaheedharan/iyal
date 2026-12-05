#!/usr/bin/env python3
"""Canonical text hash for acceptance/requirement prose (stdlib only).

Rule (normative; lead ruling of 2026-12-06, shared with the requirements catalogue):
  text = lines `source.line` .. `source.line_end` (1-based, inclusive; line_end
  defaults to line) of `source.file`, read as UTF-8 bytes; strip trailing
  whitespace (spaces, tabs, \\r) from each line; join with "\\n"; no trailing
  newline; SHA-256, lowercase hex. No Unicode normalisation, no blank-line trimming.

Usage:
  hash_acceptance.py hash FILE LINE LINE_END
  hash_acceptance.py check [--catalogue spec/acceptance.toml] [--root DIR]
Exit codes: 0 ok, 1 mismatch/missing, 2 usage.
"""
import hashlib
import sys
import tomllib
from pathlib import Path


def normalised_block(path, line, line_end=None):
    if line_end is None:
        line_end = line
    text = Path(path).read_bytes().decode("utf-8")
    lines = text.split("\n")
    if line < 1 or line_end < line or line_end > len(lines):
        raise ValueError(f"{path}: bad range {line}..{line_end} (file has {len(lines)} lines)")
    return "\n".join(l.rstrip(" \t\r") for l in lines[line - 1:line_end])


def text_sha256(path, line, line_end=None):
    return hashlib.sha256(normalised_block(path, line, line_end).encode("utf-8")).hexdigest()


def check(catalogue, root):
    data = tomllib.loads(Path(catalogue).read_text(encoding="utf-8"))
    bad = 0
    for c in data.get("criterion", []):
        s = c["source"]
        try:
            h = text_sha256(Path(root) / s["file"], s["line"], s.get("line_end", s["line"]))
        except (OSError, ValueError) as e:
            print(f"{c['id']}: {e}")
            bad += 1
            continue
        if h != c["text_sha256"]:
            print(f"{c['id']}: hash mismatch (catalogue {c['text_sha256'][:12]}, computed {h[:12]})")
            bad += 1
    print(f"checked {len(data.get('criterion', []))} criteria, {bad} problem(s)")
    return 1 if bad else 0


def main(argv):
    if len(argv) == 5 and argv[1] == "hash":
        print(text_sha256(argv[2], int(argv[3]), int(argv[4])))
        return 0
    if len(argv) >= 2 and argv[1] == "check":
        cat, root = "spec/acceptance.toml", "."
        a = argv[2:]
        while a:
            if a[0] == "--catalogue" and len(a) > 1:
                cat, a = a[1], a[2:]
            elif a[0] == "--root" and len(a) > 1:
                root, a = a[1], a[2:]
            else:
                print(__doc__)
                return 2
        return check(cat, root)
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
