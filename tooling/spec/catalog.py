"""Catalogue loading and canonical text hashing for the IYAL quality gate.

Standard library only (Python 3.11+). See implementation/QUALITY_GATE_DESIGN.md.

Canonical text hash rule (shared by spec/requirements.toml and spec/acceptance.toml):
  text = lines source.line .. source.line_end (1-based, inclusive; line_end defaults
  to line) of source.file, decoded as UTF-8; trailing whitespace (space, tab, CR)
  stripped from each line; lines joined with "\\n"; no trailing newline;
  sha256 hex, lowercase.
"""
from __future__ import annotations

import hashlib
import re
import tomllib
from dataclasses import dataclass, field
from pathlib import Path

# Catalogue files. Missing required files are fail-closed (exit 16, V-GATE-000).
REQUIRED_FILES = ("requirements.toml", "acceptance.toml", "tests.toml")
OPTIONAL_FILES = (
    "waivers.toml",
    "quarantine.toml",
    "approvals.toml",
    "approvers.toml",
    "fixtures.toml",
    "gate-profiles.toml",
    "decisions.toml",
)

AC_ID_RE = re.compile(r"^(AC|ENG)-[A-Z]+-\d{3}$")
# Requirement IDs: FR-<AREA>-NNN, or a cross-cutting family PREFIX-NNN / PREFIX-<AREA>-NNN
# (families from M0-01 Appendix A/B as catalogued by Kaviya in M0-14).
REQ_ID_RE = re.compile(
    r"^(?:FR-[A-Z0-9]+|(?:NFR|SEC|TSEC|TINT|REL|PERF|A11Y|PORT|ISO|QM|UXR|COMP|PRIV|GOV)(?:-[A-Z0-9]+)?)-\d{3}$"
)
REQ_PRIORITIES = PRIORITIES_WITH_UNSPECIFIED = ("P0", "P1", "P2", "unspecified")
PROSE_AC_HEADING_RE = re.compile(r"^#{2,4}\s+((?:AC|ENG)-[A-Z]+-\d{3})\b")
PRIORITIES = ("P0", "P1", "P2")


class CatalogError(Exception):
    """A catalogue file exists but cannot be parsed (exit 10, V-CAT-001)."""


class MissingInput(Exception):
    """A required input is missing (exit 16, V-GATE-000)."""


def canonical_text(repo: Path, file: str, line: int, line_end: int | None = None) -> str:
    path = repo / file
    if not path.is_file():
        raise FileNotFoundError(file)
    lines = path.read_bytes().decode("utf-8").split("\n")
    end = line_end if line_end is not None else line
    if line < 1 or end < line or end > len(lines):
        raise IndexError(f"{file}:{line}-{end} out of range (file has {len(lines)} lines)")
    return "\n".join(l.rstrip(" \t\r") for l in lines[line - 1 : end])


def text_sha256(repo: Path, file: str, line: int, line_end: int | None = None) -> str:
    return hashlib.sha256(canonical_text(repo, file, line, line_end).encode("utf-8")).hexdigest()


def file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def normalize_id(token: str) -> str:
    """AC_DOC_006 and AC-DOC-006 are the same ID (M0-07 §5.4)."""
    return token.replace("_", "-")


@dataclass
class Catalog:
    root: Path
    data: dict[str, dict] = field(default_factory=dict)

    def table(self, name: str) -> dict:
        return self.data.get(name, {})

    @property
    def requirements(self) -> list[dict]:
        return self.table("requirements.toml").get("requirement", [])

    @property
    def criteria(self) -> list[dict]:
        return self.table("acceptance.toml").get("criterion", [])

    @property
    def tests(self) -> list[dict]:
        return self.table("tests.toml").get("test", [])

    def entries(self, file: str, key: str) -> list[dict]:
        return self.table(file).get(key, [])


def load_toml_bytes(raw: bytes, label: str) -> dict:
    try:
        return tomllib.loads(raw.decode("utf-8"))
    except (tomllib.TOMLDecodeError, UnicodeDecodeError) as exc:
        raise CatalogError(f"{label}: {exc}") from exc


TESTS_DIR = "spec/tests.d"


def _merge_test_parts(cat: Catalog, parts: list[tuple[str, bytes]]) -> None:
    """Append `[[test]]` entries from spec/tests.d/*.toml to spec/tests.toml's list.

    A part file may only hold `[[test]]` tables (anything else is a CatalogError), so a
    PR can add its test blocks in its own file instead of editing the shared tests.toml.
    Duplicate test IDs across all files are still found by the V-ID-001 check.
    """
    if not parts:
        return
    table = cat.data.setdefault("tests.toml", {})
    merged = list(table.get("test", []))
    for label, raw in parts:
        data = load_toml_bytes(raw, label)
        extra = sorted(set(data) - {"test"})
        if extra:
            raise CatalogError(f"{label}: only [[test]] tables are allowed here, found {', '.join(extra)}")
        merged.extend(data.get("test", []))
    table["test"] = merged


def load_catalog(repo: Path) -> Catalog:
    spec = repo / "spec"
    missing = [f"spec/{n}" for n in REQUIRED_FILES if not (spec / n).is_file()]
    if missing:
        raise MissingInput("required catalogue file(s) missing: " + ", ".join(missing))
    cat = Catalog(root=repo)
    for name in REQUIRED_FILES + OPTIONAL_FILES:
        p = spec / name
        if p.is_file():
            cat.data[name] = load_toml_bytes(p.read_bytes(), f"spec/{name}")
    parts_dir = repo / TESTS_DIR
    if parts_dir.is_dir():
        parts = []
        for f in sorted(parts_dir.glob("*.toml")):
            if f.is_symlink() or not f.is_file():
                raise CatalogError(f"{TESTS_DIR}/{f.name}: a test part file must be a regular file, not a link")
            parts.append((f"{TESTS_DIR}/{f.name}", f.read_bytes()))
        _merge_test_parts(cat, parts)
    return cat


def load_catalog_at_ref(repo: Path, ref: str, git) -> Catalog | None:
    """Load the catalogue as it was at a git ref (for V-SPC checks). None if absent."""
    cat = Catalog(root=repo)
    found = False
    for name in REQUIRED_FILES + OPTIONAL_FILES:
        raw = git.show_bytes(ref, f"spec/{name}")
        if raw is not None:
            found = True
            try:
                cat.data[name] = load_toml_bytes(raw, f"{ref}:spec/{name}")
            except CatalogError:
                cat.data[name] = {}
    if found:
        # Fail closed: a base part file that cannot be read, a link, or a failing listing is an error
        # (CatalogError / EnvMissing), never an empty list that would hide a removed test.
        parts = []
        for mode, rel in git.list_entries(ref, TESTS_DIR):
            if not rel.endswith(".toml"):
                continue
            if mode == "120000":
                raise CatalogError(f"{ref}:{rel}: a test part file must be a regular file, not a link")
            raw = git.show_bytes(ref, rel)
            if raw is None:
                raise CatalogError(f"{ref}:{rel}: the part file cannot be read")
            parts.append((f"{ref}:{rel}", raw))
        _merge_test_parts(cat, parts)
    return cat if found else None


def prose_criterion_ids(repo: Path) -> dict[str, tuple[str, int]]:
    """Criterion IDs defined as headings in acceptance/*.md -> (file, line)."""
    out: dict[str, tuple[str, int]] = {}
    for md in sorted((repo / "acceptance").glob("*.md")):
        for n, line in enumerate(md.read_text(encoding="utf-8").split("\n"), start=1):
            m = PROSE_AC_HEADING_RE.match(line)
            if m:
                out.setdefault(m.group(1), (str(md.relative_to(repo)), n))
    return out


PRD_TAG_RE = re.compile(r"^\s*[-*]\s+(P[012])\s*:")


def prd_tagged_lines(repo: Path, file: str = "product/PRODUCT_REQUIREMENTS.md") -> list[tuple[int, str]]:
    path = repo / file
    if not path.is_file():
        return []
    out = []
    for n, line in enumerate(path.read_text(encoding="utf-8").split("\n"), start=1):
        m = PRD_TAG_RE.match(line)
        if m:
            out.append((n, m.group(1)))
    return out
