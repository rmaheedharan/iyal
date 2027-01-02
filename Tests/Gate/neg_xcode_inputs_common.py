"""Shared helpers for test_neg_xcode_inputs and its split parts (no tests here)."""
import plistlib
import re
import subprocess
import unittest

from test_neg_xcode import (ENT, GOOD_ENT, PBX, SB_KEY, SCHEME, SCRIPT_ID, XcodeCase, H, app_scope,
                            approval_entry, entitlements, oid, pbx, script_obj, text_sha)

APP_BASE = (("ENABLE_HARDENED_RUNTIME", "YES"), ("CODE_SIGN_ENTITLEMENTS", "App/App.entitlements"))
BS = "\\"  # one backslash, so the escapes below are built rather than written as literals
TASK = "com.apple.security.get-task-allow"
RISKY_MANIFEST = ("import PackageDescription\nlet package = Package(name: \"x\", dependencies: "
                  "[.package(url: \"https://example.invalid/d\", from: \"1.0.0\")])\n")


# ---------------------------------------------------------------- text helpers
def insert_objects(text, objs):
    return text.replace("\t};\n\trootObject", objs + "\t};\n\trootObject", 1)


def span(text, suffix):
    a = text.index(f"\t\t{oid(suffix)} /*")
    return a, text.index("\n\t\t};\n", a)


def add_setting(text, suffix, key, value):
    a, b = span(text, suffix)
    seg = text[a:b]
    seg = seg.replace("buildSettings = {\n", f"buildSettings = {{\n\t\t\t\t{key} = {value};\n", 1)
    return text[:a] + seg + text[b:]


def drop_setting(text, suffix, key):
    a, b = span(text, suffix)
    seg = re.sub(rf"\t\t\t\t{re.escape(key)} = [^\n]*;\n", "", text[a:b], count=1)
    return text[:a] + seg + text[b:]


def add_config_attr(text, suffix, line):
    a, b = span(text, suffix)
    seg = text[a:b].replace("isa = XCBuildConfiguration;\n", f"isa = XCBuildConfiguration;\n\t\t\t{line}\n", 1)
    return text[:a] + seg + text[b:]


def swap(text, old, new):
    assert old in text, old
    return text.replace(old, new, 1)


def script_with(body=None, **replace):
    """script_obj with pieces replaced, e.g. script_with(shellPath='/bin/zsh') (key -> new raw value)."""
    t = script_obj() if body is None else script_obj(body)
    for k, v in replace.items():
        t = re.sub(rf"({k} = )[^\n]*;", lambda m: m.group(1) + v + ";", t, count=1)
    return t


def ent_raw(body):
    return ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
            "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<dict>\n"
            f"\t<key>{SB_KEY}</key>\n\t<true/>\n{body}</dict>\n</plist>\n")


def ent_kv(key, value_xml):
    return f"\t<key>{key}</key>\n\t{value_xml}\n"


def needed(p, code):
    return re.findall(rf"^  approval line: type=xcode_setting code={code} file=\S+ sha256=([0-9a-f]{{64}})(?: \(.*\))?$", p.stderr, re.M)


class InputCase(XcodeCase):
    def expect(self, text, *codes, path=PBX, base_text=None, exit_code=11):
        sb, base = self.project(base_text)
        p = self.change(sb, base, path, text)
        self.assertEqual(p.returncode, exit_code, f"{p.stderr}\n{sorted(p.codes)}")
        for c in codes:
            self.assertIn(c, p.codes, p.stderr)
        return p

    def clean(self, text, path=PBX, base_text=None, also=None):
        sb, base = self.project(base_text, **(also or {}))
        p = self.change(sb, base, path, text)
        self.assertAllow(p)
        self.assertNoXC(p)
        return p

    def approve_every(self, sb, base, p, code, path, first=1):
        entries = "".join(approval_entry(code, path, h, n=first + i) for i, h in enumerate(needed(p, code)))
        sb.write("spec/approvals.toml", entries)
        sb.commit_all("approvals")
        return sb.run(["static", "--base", base])


# ---------------------------------------------------------------- scheme XML
def action(title="Run Script", text="echo pre"):
    return ("<ExecutionAction ActionType = \"Xcode.IDEStandardExecutionActionsCore.ExecutionActionType.ShellScriptAction\">"
            f"<ActionContent title = \"{title}\" scriptText = \"{text}\"></ActionContent></ExecutionAction>")


def xs(build_pre="", test_post="", launch="", head="<Scheme version = \"1.7\">", doctype=""):
    return ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" + doctype + head +
            f"<BuildAction>{'<PreActions>' + build_pre + '</PreActions>' if build_pre else ''}</BuildAction>"
            f"<TestAction>{'<PostActions>' + test_post + '</PostActions>' if test_post else ''}</TestAction>"
            f"<LaunchAction>{launch}</LaunchAction></Scheme>\n")
