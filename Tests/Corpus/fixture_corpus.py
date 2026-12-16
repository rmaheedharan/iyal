"""M0-18 fixture corpus helpers (owner: Iniya). Standard library only.

Two kinds of fixtures are not stored as plain files, so every test (Python or Swift) builds them the same way:
- FX-MD-07 size ladder: `build_ladder` repeats `ladder-block.md`, replacing `{n}` with 1, 2, 3, ...
- FX-WS-09 links: `build_link_workspace` makes the folders and links listed in `links.toml`.
"""
from __future__ import annotations

import os
import tomllib
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
FIXTURES = REPO / "Tests" / "Fixtures"
MARKDOWN = FIXTURES / "Markdown"
LADDER_DIR = MARKDOWN / "FX-MD-07"
LINKS_RECIPE = FIXTURES / "Workspace" / "FX-WS-09" / "links.toml"


def load_toml(path: Path) -> dict:
    with path.open("rb") as f:
        return tomllib.load(f)


def build_ladder(count: int, block: bytes | None = None) -> bytes:
    """The ladder document with `count` blocks: block i is `ladder-block.md` with every `{n}` replaced by i."""
    if block is None:
        block = (LADDER_DIR / "ladder-block.md").read_bytes()
    return b"".join(block.replace(b"{n}", str(i).encode("ascii")) for i in range(1, count + 1))


def _fill(text: str, names: dict[str, str]) -> str:
    for key, value in names.items():
        text = text.replace("{" + key + "}", value)
    return text


def build_link_workspace(top: Path, recipe: dict | None = None) -> dict[str, Path]:
    """Make the FX-WS-09 folders, files and links under the empty folder `top`. Returns root, outside, evil."""
    recipe = recipe or load_toml(LINKS_RECIPE)
    top = top.resolve()
    names = {"root": str(top / "workspace"), "outside": str(top / "outside"), "evil": str(top / "workspace-evil")}
    for key in names:
        Path(names[key]).mkdir(parents=True)
    for item in recipe.get("make", []):
        p = Path(_fill(item["path"], names))
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(item["content"].encode("utf-8"))
    for link in recipe.get("link", []):
        p = Path(_fill(link["path"], names))
        p.parent.mkdir(parents=True, exist_ok=True)
        os.symlink(_fill(link["target"], names), p)
    return {k: Path(v) for k, v in names.items()}


def classify(root: Path, check: str) -> tuple[str, str]:
    """Reference rule for FX-WS-09: ("follow", relative path inside root) or ("refuse", outside|dangling|loop)."""
    root = root.resolve(strict=True)
    try:
        real = (root / check).resolve(strict=True)
    except FileNotFoundError:
        return "refuse", "dangling"
    except (RuntimeError, OSError):  # symlink loop: RuntimeError before Python 3.13, OSError (ELOOP) after
        return "refuse", "loop"
    if real != root and root not in real.parents:
        return "refuse", "outside"
    return "follow", real.relative_to(root).as_posix()
