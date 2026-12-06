"""IYAL canonical quality gate (M0-09). Entry point: ./scripts/quality-gate <mode>.

Standard library only (Python 3.11+). Design: implementation/QUALITY_GATE_DESIGN.md.
Contract clarifications A1–A20: recorded by Iniya in Tests/Gate/CONTRACT_QUESTIONS.md.

Principles enforced here:
  * fail closed: missing tool/catalogue/schema/runner -> exit 16, never a pass
  * NOT_RUN / DEFERRED_TO_CI are never PASS
  * reports are written outside the repository; git status must be identical
    before and after the gate (ENG-BOOT-008)
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import time
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import catalog  # noqa: E402
import static_checks  # noqa: E402
import validate  # noqa: E402

SCHEMA_VERSION = "1.0"
MODES = ("spec", "static", "unit", "acceptance", "impacted", "commit", "pr", "release", "selftest")
BASELINEABLE = {"V-REQ-001", "V-REQ-002", "V-PRI-001"}
EXIT = {"ok": 0, "usage": 2, "spec": 10, "static": 11, "unit": 12, "acceptance": 13, "skip": 14,
        "spec_change": 15, "env": 16, "report": 17}
STATUSES = ("PASS", "FAIL", "BLOCKED", "NOT_RUN", "DEFERRED_TO_CI", "SKIPPED", "QUARANTINED", "WAIVED",
            "KNOWN_GAP")


class Usage(Exception):
    pass


class EnvMissing(Exception):
    pass


# --------------------------------------------------------------------------- git
class Git:
    def __init__(self, repo: Path):
        self.repo = repo

    def run(self, *args: str, check: bool = True) -> subprocess.CompletedProcess:
        res = subprocess.run(["git", "-C", str(self.repo), *args], capture_output=True)
        if check and res.returncode != 0:
            raise EnvMissing(f"git {' '.join(args)} failed: {res.stderr.decode(errors='replace').strip()}")
        return res

    def out(self, *args: str) -> str:
        return self.run(*args).stdout.decode("utf-8", errors="replace")

    def lines(self, *args: str) -> list[str]:
        return [l for l in self.out(*args).split("\n") if l]

    def paths(self, *args: str) -> list[str]:
        """Path listings with -z, so non-ASCII and special names are never quoted (M0-06d B1)."""
        cmd = [args[0], "-z", *args[1:]]
        raw = self.run(*cmd).stdout
        return [p.decode("utf-8", errors="surrogateescape") for p in raw.split(b"\0") if p]

    def show_bytes(self, ref: str, path: str) -> bytes | None:
        spec = f"{ref}:{path}" if ref != ":0" else f":0:{path}"
        res = self.run("show", spec, check=False)
        return res.stdout if res.returncode == 0 else None

    def head(self) -> str | None:
        res = self.run("rev-parse", "--verify", "-q", "HEAD", check=False)
        return res.stdout.decode().strip() or None

    def status(self) -> str:
        return self.out("status", "--porcelain=v1", "--ignored", "--untracked-files=all")


def find_repo() -> Path:
    try:
        res = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    except FileNotFoundError as exc:
        raise EnvMissing("git is not installed") from exc
    if res.returncode != 0:
        raise EnvMissing("not inside a git repository")
    return Path(res.stdout.strip())


# --------------------------------------------------------------------------- environment
def detect_environment() -> dict:
    system = platform.system()
    ci = os.environ.get("CI") == "true"
    if system == "Darwin" and ci and os.environ.get("RUNNER_OS") == "macOS":
        profile = "macos-hosted"
    elif system == "Darwin":
        profile = "macos-local"
    else:
        profile = "linux-portable"

    def ver(cmd: list[str]) -> str | None:
        if not shutil.which(cmd[0]):
            return None
        try:
            r = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
            return (r.stdout or r.stderr).strip().split("\n")[0] or None
        except (OSError, subprocess.SubprocessError):
            return None

    return {
        "profile": profile,
        "os": system,
        "os_version": platform.release(),
        "arch": platform.machine(),
        "python": platform.python_version(),
        "swift": ver(["swift", "--version"]),
        "xcode": ver(["xcodebuild", "-version"]) if system == "Darwin" else None,
        "runner_label": os.environ.get("RUNNER_LABEL") or os.environ.get("ImageOS"),
        "hardware_class": "github-hosted" if ci else "local",
        "ci": ci,
    }


# --------------------------------------------------------------------------- report location
def worktree_fingerprint(git: Git) -> str:
    h = hashlib.sha256()
    h.update(git.run("diff", "HEAD", "--binary", check=False).stdout)
    h.update(git.run("diff", "--cached", "--binary", check=False).stdout)
    for f in git.paths("ls-files", "--others", "--exclude-standard"):
        h.update(f.encode())
        p = git.repo / f
        if p.is_file():
            h.update(catalog.file_sha256(p).encode())
    return h.hexdigest()[:12]


def report_dir(git: Git, env: dict, status_before: str) -> tuple[Path, str]:
    head = git.head() or "nohead"
    dirty = any(not l.startswith("!!") for l in status_before.split("\n") if l)
    rid = head if not dirty else f"{head}-wt{worktree_fingerprint(git)}"
    if os.environ.get("IYAL_GATE_REPORT_DIR"):
        base = Path(os.environ["IYAL_GATE_REPORT_DIR"])
        return base, rid
    if env["ci"] and os.environ.get("RUNNER_TEMP"):
        base = Path(os.environ["RUNNER_TEMP"]) / "iyal-quality"
    elif platform.system() == "Darwin" and not os.environ.get("XDG_CACHE_HOME"):
        base = Path.home() / "Library" / "Caches" / "iyal-dev" / "quality"
    else:
        base = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "iyal-dev" / "quality"
    return base / rid, rid


# --------------------------------------------------------------------------- minimal JSON-schema check
def schema_errors(value, schema: dict, path: str = "$") -> list[str]:
    errs: list[str] = []
    t = schema.get("type")
    types = {"object": dict, "array": list, "string": str, "integer": int, "number": (int, float),
             "boolean": bool, "null": type(None)}
    if t:
        allowed = t if isinstance(t, list) else [t]
        if not any(isinstance(value, types[x]) and not (x in ("integer", "number") and isinstance(value, bool))
                   for x in allowed):
            return [f"{path}: expected {t}"]
    if "enum" in schema and value not in schema["enum"]:
        errs.append(f"{path}: {value!r} not in enum")
    if isinstance(value, dict):
        for k in schema.get("required", []):
            if k not in value:
                errs.append(f"{path}: missing required field {k!r}")
        for k, sub in (schema.get("properties") or {}).items():
            if k in value:
                errs += schema_errors(value[k], sub, f"{path}.{k}")
    if isinstance(value, list) and "items" in schema:
        for i, item in enumerate(value):
            errs += schema_errors(item, schema["items"], f"{path}[{i}]")
    return errs


# --------------------------------------------------------------------------- the run
class Run:
    def __init__(self, mode: str, args, repo: Path, git: Git, env: dict):
        self.mode, self.args, self.repo, self.git, self.env = mode, args, repo, git, env
        self.findings: list[dict] = []
        self.results: list[dict] = []
        self.stage_codes: list[int] = []
        self.counts: dict = {}
        self.coverage: dict = {"ac_total": 0, "ac_with_required_tests": 0, "unmapped": []}
        self.skipped: list = []
        self.quarantined: list = []
        self.deferred: list = []
        self.security_scan: dict = {"status": "NOT_RUN"}
        self.spec_change_check: dict = {"status": "NOT_RUN"}
        self.env_missing: list[str] = []

    # findings ---------------------------------------------------------------
    def finding(self, stage: str, code: str, message: str, ref: str = "", status: str = "FAIL") -> None:
        self.findings.append({"code": code, "message": message, "ref": ref, "stage": stage, "status": status})
        if status == "FAIL":
            print(f"{code}: {message}", file=sys.stderr)

    def result(self, rid: str, kind: str, status: str, test_ids=None, evidence=None) -> None:
        assert status in STATUSES
        self.results.append({"id": rid, "kind": kind, "status": status, "test_ids": test_ids or [],
                             "evidence": evidence or []})

    def fail_stage(self, code: int) -> None:
        self.stage_codes.append(code)

    # stage: spec -------------------------------------------------------------
    def stage_spec(self) -> None:
        base_ref = self.args.base or "HEAD"
        if self.git.run("rev-parse", "--verify", "-q", f"{base_ref}^{{commit}}", check=False).returncode != 0:
            if self.args.base or self.git.head():
                raise EnvMissing(f"base ref {base_ref!r} does not resolve to a commit")
            base_ref = None
        try:
            cat = catalog.load_catalog(self.repo)
        except catalog.MissingInput as exc:
            self.finding("spec", "V-GATE-000", str(exc))
            raise EnvMissing(str(exc)) from exc
        except catalog.CatalogError as exc:
            self.finding("spec", "V-CAT-001", str(exc))
            self.result("spec", "spec", "FAIL")
            self.fail_stage(EXIT["spec"])
            return
        base = catalog.load_catalog_at_ref(self.repo, base_ref, self.git) if base_ref else None
        res = validate.validate(self.repo, cat, base)
        self.counts.update(res.counts)
        self.coverage = res.coverage
        failing = self._apply_baseline(cat, res.findings)
        spc = [f for f in failing if f.code.startswith("V-SPC-")]
        self.spec_change_check = {"status": "FAIL" if spc else "PASS", "base_ref": base_ref,
                                  "changes": [f.as_dict() for f in spc]}
        for q in cat.entries("quarantine.toml", "quarantine"):
            self.quarantined.append({k: q.get(k) for k in ("id", "test_id", "owner", "expiry", "affected_ac")})
        if failing:
            codes = {f.code for f in failing}
            if codes <= validate.SPEC_CHANGE_CODES:
                code = EXIT["spec_change"]
            elif all(c.startswith("V-QUA-") for c in codes):
                code = EXIT["skip"]
            else:
                code = EXIT["spec"]
            self.result("spec", "spec", "FAIL")
            self.fail_stage(code)
        else:
            self.result("spec", "spec", "PASS")

    def _apply_baseline(self, cat: catalog.Catalog, findings: list) -> list:
        path = self.repo / "spec" / "baseline.toml"
        known: dict[tuple[str, str], dict] = {}
        if path.is_file():
            try:
                data = catalog.load_toml_bytes(path.read_bytes(), "spec/baseline.toml")
            except catalog.CatalogError as exc:
                self.finding("spec", "V-CAT-001", str(exc))
                data = {}
            for k in data.get("known", []):
                code, ref = k.get("code"), k.get("ref")
                if code not in BASELINEABLE:
                    self.finding("spec", "V-GATE-002", f"baseline entry {code} {ref}: code may not be baselined "
                                                       f"(allowed: {', '.join(sorted(BASELINEABLE))})", str(ref))
                    continue
                if not k.get("reason") or not k.get("decision_ref"):
                    self.finding("spec", "V-GATE-002", f"baseline entry {code} {ref} lacks reason or decision_ref",
                                 str(ref))
                    continue
                known[(code, ref)] = k
        used = set()
        failing = []
        for f in findings:
            key = (f.code, f.ref)
            if key in known:
                used.add(key)
                self.finding("spec", f.code, f.message + " [known gap: " + known[key]["decision_ref"] + "]", f.ref,
                             status="KNOWN_GAP")
            else:
                self.finding("spec", f.code, f.message, f.ref)
                failing.append(f)
        for key in known:
            if key not in used:
                self.finding("spec", "V-GATE-003", f"stale baseline entry {key[0]} {key[1]}: no longer found; remove it",
                             key[1])
        if any(x["code"] in ("V-GATE-002", "V-GATE-003", "V-CAT-001") and x["stage"] == "spec"
               and x["status"] == "FAIL" for x in self.findings):
            failing.append(validate.Finding("V-GATE-002", "baseline invalid"))
        self.counts["known_gaps"] = len(used)
        return failing

    # stage: static -----------------------------------------------------------
    def stage_static(self, staged_only: bool) -> None:
        bad = False
        hits = static_checks.secret_scan(self.repo, self.git, staged_only)
        self.security_scan = {"status": "FAIL" if hits else "PASS", "scanner": "stdlib-regex",
                              "scope": "staged" if staged_only else "tracked+untracked",
                              "hits": [{"path": p, "pattern": n} for p, n in hits]}
        for p, n in hits:
            self.finding("static", "S-SEC-001", f"possible secret ({n}) in {p}", p)
            bad = True
        self.result("S-SEC", "static", "FAIL" if hits else "PASS")
        wf = static_checks.workflow_lint(self.repo)
        for code, ref, msg in wf:
            self.finding("static", code, msg, ref)
        self.result("S-WF", "static", "FAIL" if wf else "PASS")
        bad |= bool(wf)
        outs = static_checks.tracked_build_outputs(self.git)
        for p in outs:
            self.finding("static", "S-OUT-001", f"build output is tracked: {p}", p)
        self.result("S-OUT", "static", "FAIL" if outs else "PASS")
        bad |= bool(outs)
        syn = static_checks.syntax_check(self.repo, self.git)
        for p, msg in syn:
            self.finding("static", "S-SYN-001", f"{p}: {msg}", p)
        self.result("S-SYN", "static", "FAIL" if syn else "PASS")
        bad |= bool(syn)
        base_ref = self.args.base or "HEAD"
        if self.git.head():
            changed = static_checks.changed_paths(self.git, base_ref)
            prot = static_checks.protected_changes(changed)
            self.counts["protected_paths_changed"] = prot
            # Informational: CODEOWNERS + ruleset enforce human review; the gate only reports.
            self.result("S-PP", "static", "PASS", evidence=[f"protected path changed: {p}" for p in prot])
        if self.mode == "commit" and not self.env["ci"]:
            hooks = self.git.run("config", "--get", "core.hooksPath", check=False).stdout.decode().strip()
            if hooks != ".githooks":
                self.finding("static", "S-HOOK-001",
                             f"pre-commit hook not installed (core.hooksPath={hooks or 'unset'}); run ./scripts/install-hooks")
                self.result("S-HOOK", "static", "FAIL")
                bad = True
            else:
                self.result("S-HOOK", "static", "PASS")
        if self.env["profile"] == "linux-portable":
            for d in ("xcodebuild-build", "macos-static-analysis"):
                self.result(d, "static", "DEFERRED_TO_CI")
                self.deferred.append(d)
        if bad:
            self.fail_stage(EXIT["static"])

    # stage: unit -------------------------------------------------------------
    def _tests_for(self, ids: set[str] | None = None, profile: str | None = None) -> list[dict]:
        try:
            cat = catalog.load_catalog(self.repo)
        except catalog.MissingInput as exc:
            raise EnvMissing(str(exc)) from exc
        except catalog.CatalogError:
            return []
        out = []
        for t in cat.tests:
            covers = {catalog.normalize_id(c) for c in t.get("covers") or []}
            if ids is not None and not covers & ids:
                continue
            if profile and profile not in (t.get("profiles") or ["unit"]):
                continue
            out.append(t)
        self._quarantined_ids = {q.get("test_id") for q in cat.entries("quarantine.toml", "quarantine")}
        return out

    def _run_python_test(self, t: dict) -> tuple[str, str]:
        path = self.repo / t["path"]
        res = subprocess.run([sys.executable, "-B", "-m", "unittest", "-v", str(path)], cwd=self.repo,
                             capture_output=True, text=True, env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"})
        text = res.stdout + res.stderr
        if "skipped" in text and res.returncode == 0:
            return "SKIPPED", text[-2000:]
        if res.returncode == 0 and "Ran 0 tests" in text:
            return "NOT_RUN", text[-2000:]
        return ("PASS" if res.returncode == 0 else "FAIL"), text[-2000:]

    def _run_swift_package(self, pkg: Path) -> tuple[str, str]:
        if not shutil.which("swift"):
            raise EnvMissing("swift toolchain not installed (required for portable Swift tests)")
        scratch = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "iyal-dev" / "swiftpm" / \
            hashlib.sha256(str(pkg).encode()).hexdigest()[:16]
        res = subprocess.run(["swift", "test", "--scratch-path", str(scratch)], cwd=pkg, capture_output=True,
                             text=True)
        text = res.stdout + res.stderr
        if "skipped" in text.lower() and res.returncode == 0:
            return "SKIPPED", text[-2000:]
        return ("PASS" if res.returncode == 0 else "FAIL"), text[-2000:]

    def run_tests(self, tests: list[dict], stage: str, fail_code: int) -> None:
        bad = skip_bad = False
        swift_done: dict[Path, tuple[str, str]] = {}
        for t in tests:
            tid, env_req = t.get("test_id", "?"), t.get("environment", "linux-portable")
            required = t.get("required", True)
            if tid in getattr(self, "_quarantined_ids", set()):
                self.result(tid, stage, "QUARANTINED", [tid])
                continue
            if env_req != "linux-portable" and self.env["profile"] == "linux-portable":
                self.result(tid, stage, "DEFERRED_TO_CI", [tid])
                self.deferred.append(tid)
                continue
            fw = t.get("framework", "")
            if fw in ("python", "gate-selftest"):
                status, log = self._run_python_test(t)
            elif fw in ("swift-testing", "xctest") and env_req == "linux-portable":
                pkg = (self.repo / t["path"]).resolve()
                while pkg != self.repo and not (pkg / "Package.swift").is_file():
                    pkg = pkg.parent
                if not (pkg / "Package.swift").is_file():
                    self.finding(stage, "V-TST-003", f"{tid}: no Swift package found for {t['path']}", tid)
                    bad = True
                    continue
                if pkg not in swift_done:
                    swift_done[pkg] = self._run_swift_package(pkg)
                status, log = swift_done[pkg]
            else:
                self.result(tid, stage, "NOT_RUN", [tid], [f"no runner for framework {fw!r} in {self.env['profile']}"])
                if required:
                    self.finding(stage, "V-SKP-001", f"required test {tid} could not run (framework {fw!r})", tid)
                    skip_bad = True
                continue
            self.result(tid, stage, status, [tid], [log[-400:]] if status != "PASS" else [])
            if status == "FAIL":
                self.finding(stage, "T-FAIL", f"test {tid} failed", tid)
                bad = True
            elif status in ("SKIPPED", "NOT_RUN") and required:
                self.skipped.append(tid)
                self.finding(stage, "V-SKP-002" if status == "SKIPPED" else "V-SKP-001",
                             f"required test {tid} was {status.lower()}", tid)
                skip_bad = True
        if bad:
            self.fail_stage(fail_code)
        elif skip_bad:
            self.fail_stage(EXIT["skip"])

    def stage_unit(self) -> None:
        tests = self._tests_for(profile=None)
        tests = [t for t in tests if t.get("kind", "unit") in ("unit", "component", "selftest")]
        self.counts["unit_tests_selected"] = len(tests)
        self.run_tests(tests, "unit", EXIT["unit"])
        if not tests:
            self.result("unit", "unit", "PASS", evidence=["no unit tests are mapped in spec/tests.toml"])

    def stage_acceptance(self, ids: set[str]) -> None:
        cat = catalog.load_catalog(self.repo)
        known = {c.get("id") for c in cat.criteria}
        unknown = sorted(ids - known)
        for u in unknown:
            self.finding("acceptance", "V-ACC-001", f"unknown criterion ID {u}", u)
        tests = self._tests_for(ids=ids)
        mapped = {catalog.normalize_id(c) for t in tests for c in t.get("covers") or []}
        for i in sorted(ids & known):
            if i not in mapped:
                self.finding("acceptance", "V-TST-001", f"{i} has no mapped test", i)
                self.result(i, "acceptance", "BLOCKED")
        self.run_tests(tests, "acceptance", EXIT["acceptance"])
        if unknown or any(r["status"] != "PASS" for r in self.results if r["kind"] == "acceptance"):
            self.fail_stage(EXIT["acceptance"])

    def stage_selftest(self) -> None:
        tdir = self.repo / "Tests" / "Gate"
        if not tdir.is_dir():
            raise EnvMissing("Tests/Gate is missing; gate self-tests cannot run")
        env = {**os.environ, "PYTHONDONTWRITEBYTECODE": "1",
               "IYAL_GATE": str(self.repo / "scripts" / "quality-gate")}
        res = subprocess.run([sys.executable, "-B", "-m", "unittest", "discover", "-s", str(tdir), "-p", "test_*.py"],
                             cwd=self.repo, capture_output=True, text=True, env=env)
        text = res.stdout + res.stderr
        status = "PASS" if res.returncode == 0 else "FAIL"
        if res.returncode == 0 and "skipped" in text:
            status = "SKIPPED"
        self.result("selftest", "selftest", status, evidence=[text[-1500:]])
        if status != "PASS":
            self.finding("selftest", "T-FAIL" if status == "FAIL" else "V-SKP-002", "gate self-tests did not pass")
            self.fail_stage(EXIT["unit"] if status == "FAIL" else EXIT["skip"])

    def stage_xcode(self) -> None:
        if self.env["profile"] == "linux-portable":
            for d in ("xcodebuild-test", "xcuitest"):
                self.result(d, "unit", "DEFERRED_TO_CI")
                self.deferred.append(d)
            return
        projects = list(self.repo.glob("*.xcodeproj")) + list(self.repo.glob("Apps/*/*.xcodeproj"))
        if not projects:
            raise EnvMissing("no Xcode project found; the macOS profile cannot run (M0-17 not done)")
        raise EnvMissing("xcodebuild stage not implemented yet (M0-17/M0-10); failing closed")


# --------------------------------------------------------------------------- report
def write_report(run: Run, started: float, status_before: str, status_after: str, rdir: Path, rid: str,
                 decision: str, exit_code: int) -> int:
    schema_path = run.repo / "spec" / "schema" / "quality-report.schema.json"
    report = {
        "schema_version": SCHEMA_VERSION,
        "mode": run.mode,
        "decision": decision,
        "exit_code": exit_code,
        "commit_sha": run.git.head(),
        "worktree_fingerprint": rid if "-wt" in rid else None,
        "base_ref": run.args.base or "HEAD",
        "environment": run.env,
        "started_at": dt.datetime.fromtimestamp(started, dt.timezone.utc).isoformat(),
        "duration_s": round(time.time() - started, 3),
        "results": run.results,
        "findings": run.findings,
        "counts": {**run.counts,
                   "results": {s: sum(1 for r in run.results if r["status"] == s) for s in STATUSES},
                   "findings_blocking": sum(1 for f in run.findings if f["status"] == "FAIL"),
                   "findings_known_gap": sum(1 for f in run.findings if f["status"] == "KNOWN_GAP")},
        "skipped": run.skipped,
        "quarantined": run.quarantined,
        "deferred": run.deferred,
        "coverage": run.coverage,
        "spec_change_check": run.spec_change_check,
        "git_status_before": status_before.split("\n") if status_before else [],
        "git_status_after": status_after.split("\n") if status_after else [],
        "security_scan": run.security_scan,
        "human_review": {"status": "NOT_EVALUATED",
                         "note": "CODEOWNERS + ruleset enforce human review on protected paths (REVIEW-001)",
                         "protected_paths_changed": run.counts.get("protected_paths_changed", [])},
        "artifacts": [],
    }
    rdir.mkdir(parents=True, exist_ok=True)
    md = render_markdown(report)
    (rdir / "quality-report.md").write_text(md, encoding="utf-8")
    report["artifacts"].append({"path": str(rdir / "quality-report.md"),
                                "sha256": hashlib.sha256(md.encode()).hexdigest()})
    if not schema_path.is_file():
        (rdir / "quality-report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        print("V-GATE-000: spec/schema/quality-report.schema.json is missing", file=sys.stderr)
        return EXIT["env"]
    schema = json.loads(schema_path.read_text(encoding="utf-8"))
    errs = schema_errors(report, schema)
    if errs:
        report["decision"], report["exit_code"] = "BLOCK", EXIT["report"]
        report["findings"].append({"code": "V-RPT-001", "message": "; ".join(errs[:5]), "ref": "", "stage": "report",
                                   "status": "FAIL"})
        print("V-RPT-001: report fails its schema: " + "; ".join(errs[:5]), file=sys.stderr)
    (rdir / "quality-report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"quality report: {rdir / 'quality-report.json'}", file=sys.stderr)
    return EXIT["report"] if errs else exit_code


def render_markdown(r: dict) -> str:
    lines = [f"# IYAL quality gate — {r['mode']} — {r['decision']} (exit {r['exit_code']})", "",
             f"- commit: `{r['commit_sha']}`  base: `{r['base_ref']}`  profile: `{r['environment']['profile']}`",
             f"- started: {r['started_at']}  duration: {r['duration_s']} s", "",
             "## Results", "", "| id | kind | status |", "|---|---|---|"]
    lines += [f"| {x['id']} | {x['kind']} | {x['status']} |" for x in r["results"]]
    blocking = [f for f in r["findings"] if f["status"] == "FAIL"]
    known = [f for f in r["findings"] if f["status"] == "KNOWN_GAP"]
    lines += ["", f"## Blocking findings ({len(blocking)})", ""]
    lines += [f"- `{f['code']}` {f['message']}" for f in blocking[:300]]
    lines += ["", f"## Known gaps — baselined, NOT passing ({len(known)})", ""]
    lines += [f"- `{f['code']}` {f['ref']}" for f in known[:300]]
    if r["deferred"]:
        lines += ["", "## Deferred to CI (not a pass)", ""] + [f"- {d}" for d in r["deferred"]]
    return "\n".join(lines) + "\n"


# --------------------------------------------------------------------------- main
def parse(argv: list[str]):
    p = argparse.ArgumentParser(prog="quality-gate", add_help=True)
    p.add_argument("mode", choices=MODES)
    p.add_argument("--base")
    p.add_argument("--ids")
    try:
        args = p.parse_args(argv)
    except SystemExit as exc:
        raise Usage(str(exc)) from exc
    if args.mode == "acceptance" and not args.ids:
        raise Usage("acceptance mode requires --ids")
    if args.mode in ("pr", "impacted") and not args.base:
        # M0-09R G-1: comparing HEAD with itself silently disables V-SPC-001/002.
        raise Usage(f"{args.mode} mode requires --base (the merge-base with the target branch)")
    return args


def main(argv: list[str]) -> int:
    try:
        args = parse(argv)
    except Usage:
        return EXIT["usage"]
    started = time.time()
    try:
        repo = find_repo()
    except EnvMissing as exc:
        print(f"V-GATE-000: {exc}", file=sys.stderr)
        return EXIT["env"]
    git = Git(repo)
    env = detect_environment()
    status_before = git.status()
    rdir, rid = report_dir(git, env, status_before)
    run = Run(args.mode, args, repo, git, env)
    env_fail = False
    try:
        m = args.mode
        if m == "release":
            if env["profile"] != "macos-hosted":
                raise EnvMissing("release mode runs only on the macos-hosted protected environment")
            raise EnvMissing("release mode is not implemented yet; failing closed")
        if m in ("spec", "commit", "pr", "impacted"):
            run.stage_spec()
        if m == "static":
            run.stage_static(staged_only=False)
        if m in ("commit", "pr"):
            run.stage_static(staged_only=(m == "commit"))
        if m in ("unit", "commit", "pr", "impacted"):
            run.stage_unit()
        if m == "impacted":
            run.result("impact-analysis", "impacted", "PASS",
                       evidence=["no module map yet: fell back to the full unit family (pipeline §4)"])
        if m == "pr":
            run.stage_xcode()
        if m == "acceptance":
            ids = {catalog.normalize_id(x.strip()) for x in args.ids.split(",") if x.strip()}
            run.stage_acceptance(ids)
        if m == "selftest":
            run.stage_selftest()
    except EnvMissing as exc:
        env_fail = True
        if not any(f["code"] == "V-GATE-000" for f in run.findings):
            run.finding(args.mode, "V-GATE-000", str(exc))
        run.result("environment", "environment", "BLOCKED")
    status_after = git.status()
    if status_after != status_before:
        run.finding("hygiene", "V-GATE-005", "the gate changed `git status --porcelain --ignored` (ENG-BOOT-008)")
        run.fail_stage(EXIT["static"])
    if env_fail:
        exit_code = EXIT["env"]
    elif run.stage_codes:
        exit_code = run.stage_codes[0]
    else:
        exit_code = 0
    if exit_code == 0 and any(r["status"] in ("FAIL", "BLOCKED", "NOT_RUN", "SKIPPED") for r in run.results):
        exit_code = EXIT["skip"]  # never ALLOW with an unexplained non-pass result
    decision = "ALLOW" if exit_code == 0 else "BLOCK"
    final = write_report(run, started, status_before, status_after, rdir, rid, decision, exit_code)
    blocking = sum(1 for f in run.findings if f["status"] == "FAIL")
    known = sum(1 for f in run.findings if f["status"] == "KNOWN_GAP")
    deferred = len(run.deferred)
    print(f"quality-gate {args.mode}: {'ALLOW' if final == 0 else 'BLOCK'} (exit {final}); "
          f"blocking findings {blocking}, known gaps {known}, deferred to CI {deferred}", file=sys.stderr)
    return final


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
