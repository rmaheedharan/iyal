"""Read structured Xcode test results for the gate's macOS profile (M0-17-Q1b). Standard library only.

Input is what the macOS build/test job produces and uploads:
  - `xcresult-tests.json`: the output of `xcrun xcresulttool get test-results tests --path X.xcresult`, or
  - the `.xcresult` bundle itself (read with xcresulttool; only possible on macOS).
The JSON layout (UNVERIFIED against a real run; first macOS run must confirm): a tree under `testNodes`; a node
with `nodeType == "Test Case"` has `name`, optional `nodeIdentifier` ("Suite/testName()") and `result`
("Passed", "Failed", "Skipped", "Expected Failure"). The walker accepts nodes at any depth.
Anything it cannot read is an error: the caller fails closed (V-GATE-009), never PASS.
"""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

JSON_NAME = "xcresult-tests.json"
COMMIT_NAME = "xcresult-commit.txt"
_KIND = {"passed": "pass", "failed": "fail", "skipped": "skip", "expected failure": "expected_failure"}


class XcresultError(Exception):
    pass


def _walk(node, out: list) -> None:
    if isinstance(node, dict):
        if node.get("nodeType") == "Test Case":
            ident = str(node.get("nodeIdentifier") or node.get("name") or "")
            if ident.endswith("()"):
                ident = ident[:-2]
            name = ident.replace("/", ".")
            kind = _KIND.get(str(node.get("result", "")).strip().lower(), "error")
            out.append((name, kind))
        for v in node.values():
            if isinstance(v, (dict, list)):
                _walk(v, out)
    elif isinstance(node, list):
        for v in node:
            _walk(v, out)


def parse_tests_json(raw: bytes) -> list[tuple[str, str]]:
    try:
        data = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, ValueError) as exc:
        raise XcresultError(f"xcresult test results are not valid JSON: {exc}") from exc
    if not isinstance(data, dict) or "testNodes" not in data:
        raise XcresultError("xcresult test results have no testNodes")
    out: list[tuple[str, str]] = []
    _walk(data["testNodes"], out)
    return out


def load(path: Path, is_darwin: bool) -> tuple[list[tuple[str, str]], Path | None]:
    """Return (outcomes, directory that should hold xcresult-commit.txt)."""
    p = Path(path)
    if p.is_file():
        return parse_tests_json(p.read_bytes()), p.parent
    if not p.is_dir():
        raise XcresultError(f"xcresult input {p} does not exist")
    if p.name.endswith(".xcresult"):
        return _from_bundle(p, is_darwin), p.parent
    j = p / JSON_NAME
    if j.is_file():
        return parse_tests_json(j.read_bytes()), p
    bundles = sorted(b for b in p.glob("*.xcresult") if b.is_dir())
    if len(bundles) == 1:
        return _from_bundle(bundles[0], is_darwin), p
    raise XcresultError(f"{p} holds neither {JSON_NAME} nor exactly one .xcresult bundle")


def _from_bundle(bundle: Path, is_darwin: bool) -> list[tuple[str, str]]:
    if not is_darwin:
        raise XcresultError("an .xcresult bundle can only be read on macOS; pass xcresult-tests.json")
    try:
        res = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(bundle)],
                             capture_output=True, timeout=180)
    except (OSError, subprocess.SubprocessError) as exc:
        raise XcresultError(f"xcresulttool failed: {exc}") from exc
    if res.returncode != 0:
        raise XcresultError(f"xcresulttool exit {res.returncode}: {res.stderr.decode(errors='replace')[:300]}")
    return parse_tests_json(res.stdout)


def matches(case: str, name: str) -> bool:
    return case == name or name.endswith("." + case) or case.endswith("." + name)
