"""MENU-AUDIT-1 (AC-UX-001, FR-DOC-002): finds menu shortcuts that clash or take a key the system owns.

It reads the Swift source text only. A `.keyboardShortcut(KEY, modifiers: MODS)` is one shortcut; `.cancelAction` and
`.defaultAction` (Escape and Return inside a sheet) are not menu shortcuts and are ignored. Two commands with the same
key and modifiers are a clash, and a few keys always belong to the system (Quit, Hide, Preferences, Minimize, Close).
"""
from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path

# (key, modifiers) that the system owns on a Mac; the app must not take them for another command.
RESERVED = {
    ("q", frozenset({"command"})): "Quit",
    ("h", frozenset({"command"})): "Hide",
    ("h", frozenset({"command", "option"})): "Hide Others",
    (",", frozenset({"command"})): "Settings",
    ("m", frozenset({"command"})): "Minimize",
}

_CALL = re.compile(r"\.keyboardShortcut\(\s*(?P<key>\"(?:\\.|[^\"\\])*\"|\.[A-Za-z]+)\s*(?:,\s*modifiers:\s*(?P<mods>\[[^\]]*\]|\.[A-Za-z]+))?\s*\)")
_NOT_A_MENU_KEY = {".cancelAction", ".defaultAction"}
_MOD_NAMES = {"command", "option", "shift", "control"}


@dataclass(frozen=True)
class Shortcut:
    key: str
    modifiers: frozenset
    file: str
    line: int

    @property
    def combo(self):
        return (self.key, self.modifiers)

    def label(self) -> str:
        names = [m for m in ("control", "option", "shift", "command") if m in self.modifiers]
        return "+".join(names + [self.key])


def parse_modifiers(text: str | None) -> frozenset:
    if text is None:
        return frozenset({"command"})  # SwiftUI's default
    found = frozenset(re.findall(r"\.([a-z]+)", text)) & _MOD_NAMES
    return found


def shortcuts_in(source: str, file: str = "") -> list[Shortcut]:
    found = []
    for m in _CALL.finditer(source):
        key = m.group("key")
        if key in _NOT_A_MENU_KEY:
            continue
        key = key[1:-1] if key.startswith('"') else key[1:]
        line = source.count("\n", 0, m.start()) + 1
        found.append(Shortcut(key.lower() if len(key) == 1 else key, parse_modifiers(m.group("mods")), file, line))
    return found


def unreadable(source: str, file: str = "") -> list[str]:
    """`.keyboardShortcut(` calls the audit could not read (so a clash could hide in them)."""
    total = source.count(".keyboardShortcut(")
    if total == len(_CALL.findall(source)):
        return []
    out = []
    for m in re.finditer(r"\.keyboardShortcut\(", source):
        if not _CALL.match(source, m.start()):
            out.append(f"{file}:{source.count(chr(10), 0, m.start()) + 1}: shortcut written in a form the audit cannot read")
    return out


def collect(root: Path) -> list[Shortcut]:
    found = []
    for path in sorted(Path(root).glob("*.swift")):
        found += shortcuts_in(path.read_text(encoding="utf-8"), path.name)
    return found


def audit_tree(root: Path) -> list[str]:
    """Every problem of the Swift files directly in `root`."""
    out = []
    for path in sorted(Path(root).glob("*.swift")):
        out += unreadable(path.read_text(encoding="utf-8"), path.name)
    return out + problems(collect(root))


def problems(shortcuts: list[Shortcut]) -> list[str]:
    out = []
    seen: dict = {}
    for s in shortcuts:
        if s.combo in RESERVED:
            out.append(f"{s.file}:{s.line}: {s.label()} is the system's {RESERVED[s.combo]} shortcut")
        if s.combo in seen:
            first = seen[s.combo]
            out.append(f"{s.file}:{s.line}: {s.label()} is also used at {first.file}:{first.line}")
        else:
            seen[s.combo] = s
    return out
