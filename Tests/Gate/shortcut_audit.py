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
# A key made from a loop number: `ForEach(1...8, id: \.self) { n in ... .keyboardShortcut(KeyEquivalent(Character("\(n)")), ...) }`.
_LOOP_CALL = re.compile(r"\.keyboardShortcut\(\s*KeyEquivalent\(Character\(\"\\\((?P<var>\w+)\)\"\)\)\s*(?:,\s*modifiers:\s*(?P<mods>\[[^\]]*\]|\.[A-Za-z]+))?\s*\)")
_FOREACH = re.compile(r"ForEach\(\s*(?P<lo>\d+)\s*\.\.\.\s*(?P<hi>\d+)[^{]*\{\s*(?P<var>\w+)\s+in")
_NOT_A_MENU_KEY = {".cancelAction", ".defaultAction"}
_MOD_NAMES = {"command", "option", "shift", "control"}


@dataclass(frozen=True)
class Shortcut:
    key: str
    modifiers: frozenset
    file: str
    line: int
    # `// shortcut-scope: name` after the call: the same key may be used in another scope (one is a menu item that takes the key
    # only while the sidebar has focus, the other a button inside a panel). Without a scope a key clashes with every other use.
    scope: str = ""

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


def _loop_keys(source: str, call: "re.Match") -> list[str] | None:
    """The digits a loop gives to the shortcut at `call`, or None when the loop cannot be read."""
    loops = [m for m in _FOREACH.finditer(source, 0, call.start()) if m.group("var") == call.group("var")]
    if not loops:
        return None
    loop = loops[-1]
    lo, hi = int(loop.group("lo")), int(loop.group("hi"))
    return [str(i) for i in range(lo, hi + 1)] if 0 <= lo <= hi <= 9 else None


_SCOPE = re.compile(r"//\s*shortcut-scope:\s*(?P<name>[^\n]*)")


def _scope_after(source: str, end: int) -> str:
    """The scope named in a comment on the same line as the end of a call, or ""."""
    line_end = source.find("\n", end)
    rest = source[end: len(source) if line_end < 0 else line_end]
    found = _SCOPE.search(rest)
    return found.group("name").strip() if found else ""


def shortcuts_in(source: str, file: str = "") -> list[Shortcut]:
    found = []
    for m in _LOOP_CALL.finditer(source):
        keys = _loop_keys(source, m)
        line = source.count("\n", 0, m.start()) + 1
        for key in keys or []:
            found.append(Shortcut(key, parse_modifiers(m.group("mods")), file, line, _scope_after(source, m.end())))
    for m in _CALL.finditer(source):
        key = m.group("key")
        if key in _NOT_A_MENU_KEY:
            continue
        key = key[1:-1] if key.startswith('"') else key[1:]
        line = source.count("\n", 0, m.start()) + 1
        found.append(Shortcut(key.lower() if len(key) == 1 else key, parse_modifiers(m.group("mods")), file, line, _scope_after(source, m.end())))
    return found


def unreadable(source: str, file: str = "") -> list[str]:
    """`.keyboardShortcut(` calls the audit could not read (so a clash could hide in them)."""
    out = []
    for m in re.finditer(r"\.keyboardShortcut\(", source):
        loop = _LOOP_CALL.match(source, m.start())
        if loop and _loop_keys(source, loop) is not None:
            continue
        if not _CALL.match(source, m.start()):
            out.append(f"{file}:{source.count(chr(10), 0, m.start()) + 1}: shortcut written in a form the audit cannot read")
    return out


def swift_files(root: Path) -> list[Path]:
    """Every Swift file under `root`, subfolders included."""
    return sorted(Path(root).rglob("*.swift"))


def collect(root: Path) -> list[Shortcut]:
    found = []
    for path in swift_files(root):
        found += shortcuts_in(path.read_text(encoding="utf-8"), str(path.relative_to(root)))
    return found


def audit_tree(root: Path) -> list[str]:
    """Every problem of the Swift files under `root` (subfolders included)."""
    out = []
    for path in swift_files(root):
        out += unreadable(path.read_text(encoding="utf-8"), str(path.relative_to(root)))
    return out + problems(collect(root))


def problems(shortcuts: list[Shortcut]) -> list[str]:
    out = []
    seen: dict = {}
    for s in shortcuts:
        if s.combo in RESERVED:
            out.append(f"{s.file}:{s.line}: {s.label()} is the system's {RESERVED[s.combo]} shortcut")
        for first in seen.get(s.combo, []):
            if s.scope and first.scope and s.scope != first.scope:
                continue  # named, different scopes: not at the same time in the same place
            out.append(f"{s.file}:{s.line}: {s.label()} is also used at {first.file}:{first.line}")
            break
        seen.setdefault(s.combo, []).append(s)
    return out
