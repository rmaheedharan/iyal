"""Static checks for dangerous Xcode settings (GATE-OD-001). Standard library only.

Codes (all BLOCKING in every mode, unless the owner adds an `xcode_setting` approval):
  S-XC-000  a *.pbxproj / *.xcscheme / *.entitlements file cannot be parsed (fail closed)
  S-XC-001  new or changed build script (script phase, build rule script, legacy target tool)
  S-XC-002  new or changed scheme pre/post ExecutionAction
  S-XC-003  hardened runtime off, or not ON for an app/tool target configuration
  S-XC-004  weakened sandbox/runtime entitlement, or changed CODE_SIGN_ENTITLEMENTS

The functions here are pure: they take file contents and return findings. gate.py reads the files
(staged blobs, working files or a pushed commit) and applies the owner approvals.
See implementation/audit/GATE-OD-001-XCODE-CHECK.md.
"""
from __future__ import annotations

import copy
import fnmatch
import hashlib
import plistlib
import re
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field

XCODE_FILE_GLOBS = ("*.pbxproj", "*.xcscheme", "*.entitlements")
CODES = {
    "S-XC-000": "Xcode file cannot be parsed (fail closed)",
    "S-XC-001": "new or changed build script",
    "S-XC-002": "new or changed scheme pre/post action",
    "S-XC-003": "hardened runtime is off or not enabled",
    "S-XC-004": "weakened sandbox/runtime entitlement or changed CODE_SIGN_ENTITLEMENTS",
}
APP_PRODUCT_TYPES = ("com.apple.product-type.application", "com.apple.product-type.tool")
HR_KEY = "ENABLE_HARDENED_RUNTIME"
HR_OFF = ("NO", "FALSE", "0")
ENT_TRUE_BAD = (
    "com.apple.security.get-task-allow",
    "com.apple.security.cs.disable-library-validation",
    "com.apple.security.cs.allow-unsigned-executable-memory",
    "com.apple.security.cs.allow-jit",
    "com.apple.security.cs.allow-dyld-environment-variables",
    "com.apple.security.cs.disable-executable-page-protection",
)
ENT_SANDBOX = "com.apple.security.app-sandbox"
MAX_DEPTH = 200


def is_xcode_file(path: str) -> bool:
    name = path.rsplit("/", 1)[-1]
    return any(fnmatch.fnmatch(name, g) for g in XCODE_FILE_GLOBS)


def sha(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8", errors="surrogatepass")).hexdigest()


@dataclass
class XFinding:
    code: str
    file: str
    message: str
    shas: list[str] = field(default_factory=list)  # accepted approval hashes; shas[0] is the main one


class ParseError(Exception):
    pass


class Str(str):
    """A parsed plist string that remembers its raw source text (for approval hashes)."""
    raw: str = ""


# ---------------------------------------------------------------- old-style plist (pbxproj)
_ESC = {"n": "\n", "t": "\t", "r": "\r", "a": "\a", "b": "\b", "f": "\f", "v": "\v"}
_UNQ_STOP = set(" \t\r\n;=,(){}<>\"")


class _Plist:
    def __init__(self, text: str):
        self.s, self.i = text, 0

    def err(self, msg: str):
        line = self.s.count("\n", 0, self.i) + 1
        raise ParseError(f"{msg} (line {line})")

    def skip(self) -> None:
        s, n = self.s, len(self.s)
        while self.i < n:
            c = s[self.i]
            if c in " \t\r\n﻿":
                self.i += 1
            elif s.startswith("//", self.i):
                j = s.find("\n", self.i)
                self.i = n if j < 0 else j + 1
            elif s.startswith("/*", self.i):
                j = s.find("*/", self.i + 2)
                if j < 0:
                    self.err("unterminated comment")
                self.i = j + 2
            else:
                break

    def parse(self):
        v = self.value(0)
        self.skip()
        if self.i != len(self.s):
            self.err("trailing data")
        return v

    def value(self, depth: int):
        if depth > MAX_DEPTH:
            self.err("nesting too deep")
        self.skip()
        s = self.s
        if self.i >= len(s):
            self.err("unexpected end")
        c = s[self.i]
        if c == "{":
            self.i += 1
            d: dict = {}
            while True:
                self.skip()
                if self.i >= len(s):
                    self.err("unterminated dictionary")
                if s[self.i] == "}":
                    self.i += 1
                    return d
                k = self.string()
                self.skip()
                if self.i >= len(s) or s[self.i] != "=":
                    self.err("expected '='")
                self.i += 1
                v = self.value(depth + 1)
                self.skip()
                if self.i >= len(s) or s[self.i] != ";":
                    self.err("expected ';'")
                self.i += 1
                if k in d:
                    self.err(f"duplicate key {k!r}")  # fail closed: the reader could pick either
                d[str(k)] = v
        if c == "(":
            self.i += 1
            a: list = []
            while True:
                self.skip()
                if self.i >= len(s):
                    self.err("unterminated array")
                if s[self.i] == ")":
                    self.i += 1
                    return a
                a.append(self.value(depth + 1))
                self.skip()
                if self.i < len(s) and s[self.i] == ",":
                    self.i += 1
                elif self.i < len(s) and s[self.i] == ")":
                    continue
                else:
                    self.err("expected ',' or ')'")
        if c == "<":
            j = s.find(">", self.i)
            if j < 0:
                self.err("unterminated data")
            body = s[self.i + 1:j]
            if not re.fullmatch(r"[0-9A-Fa-f\s]*", body):
                self.err("bad data literal")
            self.i = j + 1
            return Str("<" + body + ">")
        return self.string()

    def string(self) -> Str:
        s = self.s
        self.skip()
        if self.i >= len(s):
            self.err("unexpected end")
        if s[self.i] == '"':
            start = self.i + 1
            j, out = start, []
            while True:
                if j >= len(s):
                    self.err("unterminated string")
                c = s[j]
                if c == '"':
                    break
                if c == "\\":
                    j += 1
                    if j >= len(s):
                        self.err("unterminated string")
                    e = s[j]
                    if e in _ESC:
                        out.append(_ESC[e])
                    elif e in "Uu" and re.fullmatch(r"[0-9A-Fa-f]{4}", s[j + 1:j + 5] or ""):
                        out.append(chr(int(s[j + 1:j + 5], 16)))
                        j += 4
                    elif e in "01234567":
                        m = re.match(r"[0-7]{1,3}", s[j:])
                        out.append(chr(int(m.group(0), 8)))
                        j += len(m.group(0)) - 1
                    elif e == "\n":
                        pass
                    else:
                        out.append(e)
                else:
                    out.append(c)
                j += 1
            r = Str("".join(out))
            r.raw = s[start:j]
            self.i = j + 1
            return r
        j = self.i
        while j < len(s) and s[j] not in _UNQ_STOP:
            if s.startswith("/*", j) or s.startswith("//", j):
                break
            j += 1
        if j == self.i:
            self.err(f"unexpected character {s[self.i]!r}")
        r = Str(s[self.i:j])
        r.raw = str(r)
        self.i = j
        return r


def parse_pbxproj(raw: bytes) -> dict:
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError as exc:
        raise ParseError(f"not UTF-8: {exc}") from exc
    try:
        root = _Plist(text).parse()
    except RecursionError as exc:
        raise ParseError("nesting too deep") from exc
    if not isinstance(root, dict) or not isinstance(root.get("objects"), dict):
        raise ParseError("no top-level objects dictionary")
    return root


def _objects(root: dict) -> dict[str, dict]:
    out = {}
    for k, v in root["objects"].items():
        if not isinstance(v, dict):
            raise ParseError(f"object {k} is not a dictionary")
        out[k] = v
    return out


def _s(v) -> str:
    return str(v) if isinstance(v, str) else ""


# ---------------------------------------------------------------- pbxproj facts
def pbx_scripts(root: dict) -> list[tuple[str, str, str, list[str]]]:
    """Script-bearing objects: [(kind, object id, content text, approval hashes)]."""
    out = []
    for oid, o in sorted(_objects(root).items()):
        isa = _s(o.get("isa"))
        if isa == "PBXShellScriptBuildPhase":
            sv = o.get("shellScript", Str(""))
            text = _s(sv)
            raw = getattr(sv, "raw", text)
            # content includes the shell path: changing /bin/sh to another interpreter is a change
            out.append(("script phase", oid, _s(o.get("shellPath")) + "\n" + text,
                        [sha(text), sha(raw)]))
        elif isa == "PBXBuildRule" and ("script" in o or _s(o.get("compilerSpec")) == "com.apple.compilers.proxy.script"):
            sv = o.get("script", Str(""))
            text = _s(sv)
            out.append(("build rule script", oid, text, [sha(text), sha(getattr(sv, "raw", text))]))
        elif isa == "PBXLegacyTarget":
            text = f"{_s(o.get('buildToolPath'))} {_s(o.get('buildArgumentsString'))}".strip()
            full = text + "\n" + _s(o.get("buildWorkingDirectory"))
            out.append(("legacy target tool", oid, full, [sha(text), sha(full)]))
    return out


def pbx_settings(root: dict) -> dict[str, tuple[str, dict]]:
    """Build configurations: {object id: (name, buildSettings)}."""
    out = {}
    for oid, o in _objects(root).items():
        if _s(o.get("isa")) == "XCBuildConfiguration":
            bs = o.get("buildSettings", {})
            if not isinstance(bs, dict):
                raise ParseError(f"buildSettings of {oid} is not a dictionary")
            out[oid] = (_s(o.get("name")), bs)
    return out


def _config_ids(objs: dict, list_id) -> list[str]:
    lst = objs.get(_s(list_id))
    if not lst:
        return []
    ids = lst.get("buildConfigurations", [])
    return [_s(i) for i in ids] if isinstance(ids, list) else []


def _line(key: str, value) -> str:
    return f"{key} = {value};"


def code_sign_entitlements(root: dict) -> set[str]:
    return {_s(bs[k]) for _, bs in pbx_settings(root).values() for k in bs if k.split("[")[0] == "CODE_SIGN_ENTITLEMENTS"}


# ---------------------------------------------------------------- per-file scans
def scan_pbxproj(path: str, raw: bytes, base_raw: bytes | None) -> list[XFinding]:
    out: list[XFinding] = []
    try:
        root = parse_pbxproj(raw)
        scripts = pbx_scripts(root)
        settings = pbx_settings(root)
        objs = _objects(root)
    except ParseError as exc:
        return [XFinding("S-XC-000", path, f"{path}: cannot parse project file: {exc}")]
    # base facts; an unparseable or absent base counts as "nothing was there" (fail closed)
    base_scripts: set[str] = set()
    base_ents: set[str] = set()
    if base_raw is not None:
        try:
            b = parse_pbxproj(base_raw)
            base_scripts = {c for _, _, c, _ in pbx_scripts(b)}
            base_ents = code_sign_entitlements(b)
        except ParseError:
            pass
    for kind, oid, content, shas in scripts:
        if content not in base_scripts:
            out.append(XFinding("S-XC-001", path,
                                f"{path}: new or changed {kind} (object {oid}); owner approval needed: "
                                f"type=xcode_setting code=S-XC-001 file={path} sha256={shas[0]}", shas))
    # hardened runtime
    project_cfg: dict[str, str] = {}
    for oid, o in objs.items():
        if _s(o.get("isa")) == "PBXProject":
            for cid in _config_ids(objs, o.get("buildConfigurationList")):
                if cid in settings:
                    name, bs = settings[cid]
                    if HR_KEY in bs:
                        project_cfg[name] = _s(bs[HR_KEY])
    flagged_off: set[str] = set()
    for cid, (name, bs) in sorted(settings.items()):
        for k, v in bs.items():
            if k.split("[")[0] == HR_KEY and _s(v).strip().upper() in HR_OFF:
                ln = _line(k, _s(v))
                flagged_off.add(cid)
                out.append(XFinding("S-XC-003", path,
                                    f"{path}: hardened runtime is off in configuration {name!r} ({cid}): {ln} "
                                    f"(sha256={sha(ln)})", [sha(ln)]))
    for tid, t in sorted(objs.items()):
        if _s(t.get("isa")) != "PBXNativeTarget" or _s(t.get("productType")) not in APP_PRODUCT_TYPES:
            continue
        for cid in _config_ids(objs, t.get("buildConfigurationList")):
            if cid not in settings or cid in flagged_off:
                continue
            name, bs = settings[cid]
            value = _s(bs[HR_KEY]) if HR_KEY in bs else project_cfg.get(name)
            if value is None or value.strip().upper() != "YES":
                ln = _line(HR_KEY, "<missing>" if value is None else value)
                out.append(XFinding("S-XC-003", path,
                                    f"{path}: target {_s(t.get('name'))!r} configuration {name!r} ({cid}) does "
                                    f"not set {HR_KEY} = YES; flagged line: {ln} (sha256={sha(ln)})", [sha(ln)]))
    for v in sorted(code_sign_entitlements(root) - base_ents):
        ln = _line("CODE_SIGN_ENTITLEMENTS", v)
        out.append(XFinding("S-XC-004", path,
                            f"{path}: CODE_SIGN_ENTITLEMENTS is new or changed versus the base: {ln} "
                            f"(sha256={sha(ln)})", [sha(ln)]))
    return out


def _canon_action(e: ET.Element) -> str:
    c = copy.copy(e)
    c.tail = None
    return ET.tostring(c, encoding="unicode")


def _actions(raw: bytes) -> list[str]:
    if b"<!ENTITY" in raw:
        raise ParseError("XML entity declarations are not allowed")
    try:
        root = ET.fromstring(raw)
    except ET.ParseError as exc:
        raise ParseError(str(exc)) from exc
    out = []
    for e in root.iter():
        if e.tag in ("PreActions", "PostActions"):
            out += [_canon_action(a) for a in e.iter("ExecutionAction")]
    return out


def scan_scheme(path: str, raw: bytes, base_raw: bytes | None) -> list[XFinding]:
    try:
        acts = _actions(raw)
    except ParseError as exc:
        return [XFinding("S-XC-000", path, f"{path}: cannot parse scheme file: {exc}")]
    base: set[str] = set()
    if base_raw is not None:
        try:
            base = set(_actions(base_raw))
        except ParseError:
            pass
    return [XFinding("S-XC-002", path,
                     f"{path}: new or changed scheme pre/post ExecutionAction; owner approval needed: "
                     f"type=xcode_setting code=S-XC-002 file={path} sha256={sha(a)}", [sha(a)])
            for a in acts if a not in base]


def scan_entitlements(path: str, raw: bytes) -> list[XFinding]:
    if b"<!ENTITY" in raw:
        return [XFinding("S-XC-000", path, f"{path}: XML entity declarations are not allowed")]
    try:
        d = plistlib.loads(raw)
        if not isinstance(d, dict):
            raise ValueError("top level is not a dictionary")
    except Exception as exc:  # noqa: BLE001 - any parser failure is fail-closed
        return [XFinding("S-XC-000", path, f"{path}: cannot parse entitlements: {type(exc).__name__}: {exc}")]
    out = []
    for k, v in d.items():
        bad = (k == ENT_SANDBOX and v is False) or (k in ENT_TRUE_BAD and v is True)
        if bad:
            ln = _line(k, "true" if v else "false")
            out.append(XFinding("S-XC-004", path, f"{path}: weakening entitlement: {ln} (sha256={sha(ln)})",
                                [sha(ln)]))
    return out


def scan(files: dict[str, bytes | None], base_files: dict[str, bytes | None]) -> list[XFinding]:
    """files: head content per path (None = unreadable, fail closed). base_files: content at the base."""
    out: list[XFinding] = []
    for path in sorted(files):
        raw = files[path]
        if raw is None:
            out.append(XFinding("S-XC-000", path, f"{path}: content unreadable (fail closed)"))
        elif path.endswith(".pbxproj"):
            out += scan_pbxproj(path, raw, base_files.get(path))
        elif path.endswith(".xcscheme"):
            out += scan_scheme(path, raw, base_files.get(path))
        elif path.endswith(".entitlements"):
            out += scan_entitlements(path, raw)
    return out
