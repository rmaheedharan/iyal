"""Docs-only rule for pr mode (owner decision CI-DOCS-SKIP-001, task CI-RUNNER-01).

A PR whose diff touches only the paths below may skip the macOS build/test job. The gate does not trust CI for
this: it reads the diff itself and fails closed on anything else. Strict allow-list, case-sensitive:

  * a Markdown file (`*.md`) at the top level of the repository;
  * a Markdown file anywhere under one of DOC_DIRS;
  * exactly `spec/decisions.toml` (decision records).

Every changed entry must also be an ordinary file on both sides (mode 100644, 100755 or absent): a symlink
(120000) or submodule (160000) is never docs-only. An empty diff is not docs-only (nothing to vouch for).
Never extend this list without an owner decision: Swift, Xcode, workflow, tooling, spec, test and fixture files
must always get the Mac build and tests.
"""
from __future__ import annotations

DOC_DIRS = frozenset({
    "acceptance", "agents", "architecture", "automation", "design-system", "execution", "implementation",
    "product", "project", "qa", "team", "ux",
})
DECISION_FILES = frozenset({"spec/decisions.toml"})
_OK_MODES = frozenset({"000000", "100644", "100755"})
RULE = "CI-DOCS-SKIP-001"


def path_allowed(path: str) -> bool:
    """True only for a path on the allow-list. Case-sensitive; no normalisation (git paths are already clean)."""
    if path in DECISION_FILES:
        return True
    if not path.endswith(".md") or "\\" in path or "//" in path:
        return False
    parts = path.split("/")
    if any(p in ("", ".", "..") or p.startswith(".") for p in parts):
        return False
    return len(parts) == 1 or parts[0] in DOC_DIRS


def parse_raw_z(raw: bytes) -> list[tuple[str, str, str]] | None:
    """Parse `git diff --raw -z --no-renames` output into (old_mode, new_mode, path). None if malformed."""
    out: list[tuple[str, str, str]] = []
    fields = raw.split(b"\0")
    if fields and fields[-1] == b"":
        fields.pop()
    i = 0
    while i < len(fields):
        meta = fields[i]
        if not meta.startswith(b":") or i + 1 >= len(fields):
            return None
        bits = meta[1:].split(b" ")
        if len(bits) != 5 or bits[4][:1] not in (b"A", b"D", b"M", b"T"):
            return None  # renames/copies are disabled; anything else is unexpected
        try:
            path = fields[i + 1].decode("utf-8")
            old_mode, new_mode = bits[0].decode("ascii"), bits[1].decode("ascii")
        except UnicodeDecodeError:
            return None
        out.append((old_mode, new_mode, path))
        i += 2
    return out


def offending(entries: list[tuple[str, str, str]]) -> list[str]:
    """Paths that break the rule (empty list = docs-only). An empty diff is reported as one offence."""
    if not entries:
        return ["<empty diff>"]
    bad = []
    for old_mode, new_mode, path in entries:
        if old_mode not in _OK_MODES or new_mode not in _OK_MODES or not path_allowed(path):
            bad.append(path)
    return bad
