"""Shared black-box harness for the gate negative tests (M0-09T, Iniya). Python stdlib only.

Builds a throwaway Git repository holding a copy of the gate under test plus a small valid
catalogue, then runs `scripts/quality-gate <mode>` in it. Fake secrets are always built at
runtime by string concatenation (R4); no secret-shaped literal appears in this file.
"""
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
GATE = Path(os.environ.get("IYAL_GATE") or REPO / "scripts" / "quality-gate").resolve()
GATE_ROOT = GATE.parent.parent
GOOD_TREE = REPO / "Tests" / "Fixtures" / "Spec" / "good" / "tree"
COPY = ["scripts", "tooling", "spec/schema", ".githooks"]
TIMEOUT = 120

MARK = "# cov" + "ers: "  # assembled so this file never carries a literal marker line

PROTECTED_GLOBS = [  # the union list of the plan amendments (design s5, M0-09F, SEC-R4)
    "product/**", "acceptance/**", "qa/**", "team/**", "automation/**", "architecture/**",
    "**/*.entitlements", "**/Info.plist", "**/PrivacyInfo.xcprivacy", "**/Package.swift",
    "**/Package@swift-*.swift", "**/Package.resolved", "**/package.json", "**/package-lock.json", "**/Vendor/**",
    "LICENSE*", "NOTICE*", "SECURITY.md",
    "spec/**", "scripts/**", "tooling/**", ".githooks/**", ".github/**", "Tests/Gate/**",
    "Tests/Fixtures/Spec/**", "implementation/QUALITY_GATE_DESIGN.md", "project/DECISION_LOG.md",
    "CODEOWNERS", ".github/CODEOWNERS", "docs/CODEOWNERS", ".mcp.json",
    "**/CLAUDE.md", "**/.claude/**", "**/.gitattributes", "**/.gitignore", ".gitmodules", "**/*.xcconfig", "**/*.pbxproj",
    "Packages/AIOrchestration/**", "Packages/TerminalEngine/**", "Packages/WorkspaceAccess/**",
    "Packages/DiagramEngine/Sources/SVGSanitizer/**", "*Sanitiz*", "*Keychain*", "*Credential*",
    "Tests/Security/**",
    "Packages/DocumentEngine/Sources/CCmarkGFM/**", "Packages/DocumentEngine/tools/**",
    "Packages/DocumentEngine/COPYING", "Packages/DocumentEngine/VENDOR.md"]


def full_path_only():
    """IYAL_GATE_TEST_FULL_PATH=1: the fast paths of the Xcode and workflow tests are off; every case runs the full gate."""
    return os.environ.get("IYAL_GATE_TEST_FULL_PATH") == "1"


def parity():
    """IYAL_GATE_TEST_PARITY=1: every fast answer is also run through the full gate and compared."""
    return os.environ.get("IYAL_GATE_TEST_PARITY") == "1"


PARITY = {"compared": 0, "mismatches": 0}


def _print_parity_evidence():
    import sys
    print(f"gate-parity: {PARITY['compared']} fast answers compared, {PARITY['mismatches']} mismatches", file=sys.stderr)


if parity():
    import atexit
    atexit.register(_print_parity_evidence)  # the log proves that parity ran, and that the count is above 0


def scrubbed_env(*drop):
    """Environment without any GIT_* variable. A git hook exports GIT_DIR / GIT_INDEX_FILE; if they leaked into
    a sandbox, the sandbox's git commands would rewrite the REAL repository. Never inherit them."""
    return {k: v for k, v in os.environ.items()
            if not k.startswith(("GIT_", "IYAL_GATE")) and k not in drop}


# ---- fake secrets, always built at runtime (R4) ----
def fake_github_token():
    return "gh" + "p_" + "A" * 36


def fake_aws_key():
    return "AK" + "IA" + "B" * 16


def sha_text(text):
    return hashlib.sha256(text.encode()).hexdigest()


def line_hash(path, line, line_end=None):
    """Hash rule A1: lines line..line_end, trailing whitespace stripped, LF-joined, no trailing LF."""
    lines = Path(path).read_text(encoding="utf-8").split("\n")
    end = line_end or line
    return sha_text("\n".join(x.rstrip(" \t\r") for x in lines[line - 1:end]))


def q(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def arr(xs):
    return "[" + ", ".join(q(x) for x in xs) + "]"


PY_TEST_OK = (
    "import unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n        self.assertTrue(True)\n\n\n"
    "if __name__ == '__main__':\n    unittest.main()\n")


def test_entry(tid, path, covers, name="test_present", framework="python", kind="unit", extra="", cases=None):
    """cases: exact test names the entry must see (round 2 R2-2). Default [name]; pass [] to omit the key."""
    cases = [name] if cases is None else cases
    if cases:
        extra = f"cases = {arr(cases)}\n" + extra
    return (f"[[test]]\ntest_id = {q(tid)}\nname = {q(name)}\npath = {q(path)}\nframework = {q(framework)}\n"
            f"kind = {q(kind)}\nenvironment = \"linux-portable\"\ncovers = {arr(covers)}\nfixtures = []\n"
            f"required = true\nprofiles = [\"commit\"]\nowner = \"iniya\"\nexpected_runtime_s = 1\n"
            f"evidence = \"junit\"\n{extra}\n")


def default_tests_toml(extra_entries=""):
    return (test_entry("T-DOC-1", "Tests/Sample/test_sample.py", ["AC-DOC-001"]) +
            test_entry("T-DOC-2", "Tests/Sample/test_sample.py", ["AC-DOC-002"]) +
            test_entry("T-GATE-1", "Tests/Gate/test_trivial.py", ["AC-DOC-001"]) + extra_entries)


def sample_test_source():
    return PY_TEST_OK + f"\n{MARK}AC-DOC-001\n{MARK}AC-DOC-002\n"


def codeowners_text(skip=()):
    return "".join(f"{g} @rmaheedharan\n" for g in PROTECTED_GLOBS if g not in skip)


class Sandbox:
    def __init__(self, tests_toml=None, codeowners=True, hooks=True, commit=True):
        self.tmp = Path(tempfile.mkdtemp(prefix="iyal-gneg-"))
        self.repo = self.tmp / "repo"
        self.home = self.tmp / "home"
        self.cache = self.tmp / "cache"
        self.nrun = 0
        for d in (self.repo, self.home, self.cache):
            d.mkdir()
        for d in COPY:
            src = GATE_ROOT / d
            if src.exists():
                shutil.copytree(src, self.repo / d, dirs_exist_ok=True, symlinks=True,
                                ignore=shutil.ignore_patterns("__pycache__", "*.pyc"))
        shutil.copytree(GOOD_TREE, self.repo, dirs_exist_ok=True)
        # test fixtures: the good tree maps Swift tests; replace with a runnable Python test
        (self.repo / "Tests" / "Fixture").mkdir(parents=True, exist_ok=True)
        (self.repo / "Tests/Fixture/SampleTests.swift").unlink(missing_ok=True)
        self.write("Tests/Sample/test_sample.py", sample_test_source())
        self.write("spec/tests.toml", tests_toml if tests_toml is not None else default_tests_toml())
        self.write("Tests/Gate/test_trivial.py", PY_TEST_OK + f"\n{MARK}AC-DOC-001\n")  # the sandbox's own selftest
        if codeowners:
            self.write(".github/CODEOWNERS", codeowners_text())
        self.git_raw("init", "-q", "-b", "main")
        assert self.repo.resolve().is_relative_to(Path(tempfile.gettempdir()).resolve()), "sandbox must live in the temp dir"
        top = self.git("rev-parse", "--show-toplevel").strip()
        assert Path(top).resolve() == self.repo.resolve(), f"sandbox git escaped its directory: {top}"
        if hooks:
            self.git_raw("config", "core.hooksPath", ".githooks")
        if commit:
            self.commit_all("base")

    # ---- git ----
    def genv(self):
        e = scrubbed_env()
        e.update(GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_SYSTEM="/dev/null", HOME=str(self.home))
        return e

    def git_raw(self, *a, check=True, binary=False):
        r = subprocess.run(["git", "-C", str(self.repo), "-c", "user.name=t", "-c", "user.email=t@example.invalid",
                            "-c", "commit.gpgsign=false", *a], cwd=self.repo, env=self.genv(),
                           capture_output=True, text=not binary, timeout=TIMEOUT)
        if check and r.returncode != 0:
            raise RuntimeError(f"git {a} failed: {r.stderr}")
        return r

    def git(self, *a):
        return self.git_raw(*a).stdout

    def commit_all(self, msg="c"):
        self.git_raw("add", "-A")
        self.git_raw("-c", "core.hooksPath=/dev/null", "commit", "-q", "--allow-empty", "-m", msg)
        return self.git("rev-parse", "HEAD").strip()

    def stage(self, *paths):
        self.git_raw("add", "-A", *paths)

    def porcelain(self):
        return self.git("status", "--porcelain", "--ignored")

    # ---- files ----
    def write(self, rel, text, binary=False):
        p = self.repo / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        if binary:
            p.write_bytes(text)
        else:
            p.write_text(text, encoding="utf-8")
        return p

    def read(self, rel):
        return (self.repo / rel).read_text(encoding="utf-8")

    def replace(self, rel, old, new):
        t = self.read(rel)
        assert old in t, (rel, old)
        self.write(rel, t.replace(old, new, 1))

    # ---- running ----
    def run(self, args, env=None, drop=()):
        """Runs the gate. By default the child is forced to the linux-portable profile (IYAL_GATE_FORCE_PROFILE), so
        the self-tests behave the same on every OS. Tests of the macOS profile pass drop=("IYAL_GATE_FORCE_PROFILE",)."""
        self.nrun += 1
        rdir = self.tmp / f"reports{self.nrun}"
        e = scrubbed_env("CI", "RUNNER_OS", "GITHUB_ACTIONS", "RUNNER_TEMP", "IYAL_GATE_NESTED")
        e.update(HOME=str(self.home), XDG_CACHE_HOME=str(self.cache), GIT_CONFIG_GLOBAL="/dev/null",
                 GIT_CONFIG_SYSTEM="/dev/null", TMPDIR=str(self.tmp), IYAL_GATE_REPORT_DIR=str(rdir),
                 PYTHONDONTWRITEBYTECODE="1")
        e["IYAL_GATE_FORCE_PROFILE"] = "linux-portable"
        e.update(env or {})
        for k in drop:
            e.pop(k, None)
        p = subprocess.run([str(self.repo / "scripts" / "quality-gate"), *args], cwd=self.repo, env=e,
                           capture_output=True, text=True, timeout=TIMEOUT)
        p.report = None
        found = sorted(rdir.rglob("quality-report.json")) if rdir.exists() else []
        if found:
            p.report = json.loads(found[-1].read_text(encoding="utf-8"))
        p.codes = {f.get("code") for f in (p.report or {}).get("findings", [])}
        p.all_text = p.stdout + "\n" + p.stderr
        return p

    def run_static_xcode_fast(self, base, force=False):
        """GATE-OD-003 speed-up. Runs only the Xcode check of `static --base BASE` (the gate's own Run.xcode_check, in
        this process, on this sandbox) and returns a process-like result when that check FAILS (exit 11, the
        same S-XC-* codes and the same stderr lines). Returns None when the check passes or anything unexpected
        happens: the caller then runs the real gate, so every clean/ALLOW result still comes from the full path.
        os.environ is swapped for the sandbox environment while it runs, so no GIT_* variable of a surrounding
        hook can reach the sandbox's git. SINGLE THREAD ONLY: it changes os.environ, the cwd and sys.path for the
        process while it runs (unittest runs the tests one after the other).
        Switches: IYAL_GATE_TEST_FULL_PATH=1 turns the fast path off (returns None, every case runs the full gate).
        IYAL_GATE_TEST_PARITY=1 also runs the real `quality-gate static --base BASE` after every fast answer and
        asserts the same exit code, the same S-XC code set, the same S-XC and approval stderr lines and no V-GATE-*
        code."""
        import contextlib
        import io
        import argparse
        import sys as _sys
        if full_path_only() and not force:  # force=True: the parity tests of the fast path itself
            return None
        tooling = str(GATE_ROOT / "tooling" / "spec")
        saved_path = list(_sys.path)
        saved_env, saved_cwd = dict(os.environ), os.getcwd()
        err = io.StringIO()
        try:
            if tooling not in _sys.path:
                _sys.path.insert(0, tooling)
            import gate as gate_mod
            # the module must be the copy of the gate under test, not another tree already imported
            if not Path(gate_mod.__file__).resolve().is_relative_to(GATE_ROOT):
                return None
            env = scrubbed_env("CI", "RUNNER_OS", "GITHUB_ACTIONS", "RUNNER_TEMP", "IYAL_GATE_NESTED")
            env.update(HOME=str(self.home), XDG_CACHE_HOME=str(self.cache), GIT_CONFIG_GLOBAL="/dev/null",
                       GIT_CONFIG_SYSTEM="/dev/null", TMPDIR=str(self.tmp), IYAL_GATE_FORCE_PROFILE="linux-portable")
            os.environ.clear()
            os.environ.update(env)
            os.chdir(self.repo)
            args = argparse.Namespace(mode="static", base=base, ids=None, head=None)
            run = gate_mod.Run("static", args, self.repo, gate_mod.Git(self.repo), {"profile": "linux-portable", "ci": False})
            with contextlib.redirect_stderr(err):
                failed = run.xcode_check(False)
        except Exception:  # noqa: BLE001 - any surprise: use the real gate
            return None
        finally:
            os.chdir(saved_cwd)
            os.environ.clear()
            os.environ.update(saved_env)
            _sys.path[:] = saved_path
        if not failed:
            return None
        p = subprocess.CompletedProcess([], 11, "", err.getvalue())
        p.report = {"findings": list(run.findings)}
        p.codes = {f["code"] for f in run.findings}
        p.all_text = p.stdout + "\n" + p.stderr
        p.fast = True
        if parity():
            self.assert_parity(p, self.run(["static", "--base", base]))
        return p

    @staticmethod
    def _xc_lines(p):
        return sorted(l for l in p.stderr.splitlines()
                      if l.startswith(("S-XC-", "  approval line")) or l.startswith("approved by"))

    def assert_parity(self, fast, full):
        """The fast answer and the real gate must agree (IYAL_GATE_TEST_PARITY=1). Raises AssertionError."""
        PARITY["compared"] += 1
        xc = {c for c in fast.codes if c.startswith("S-XC-")}
        msg = f"fast and full gate differ\nfast: {sorted(fast.codes)}\n{fast.stderr}\nfull: {sorted(full.codes)}\n{full.stderr}"
        problems = []
        if full.returncode != fast.returncode:
            problems.append("exit code")
        if xc != {c for c in full.codes if c.startswith("S-XC-")}:
            problems.append("S-XC code set")
        if self._xc_lines(fast) != self._xc_lines(full):
            problems.append("S-XC / approval stderr lines")
        if {c for c in full.codes if c and c.startswith("V-GATE-")}:
            problems.append("V-GATE-* code in the full gate")
        if problems:
            PARITY["mismatches"] += 1
            raise AssertionError(f"parity mismatch ({', '.join(problems)})\n{msg}")

    def drop_all_test_files(self):
        """Remove every sandbox test file (used with an empty tests.toml) and commit."""
        shutil.rmtree(self.repo / "Tests" / "Sample")
        (self.repo / "Tests/Gate/test_trivial.py").unlink()
        self.commit_all("drop tests")

    def close(self):
        shutil.rmtree(self.tmp, ignore_errors=True)


class GateCase(unittest.TestCase):
    maxDiff = None

    def sandbox(self, **kw):
        sb = Sandbox(**kw)
        self.addCleanup(sb.close)
        return sb

    def assertBlock(self, p, exit_code, code=None):
        msg = f"exit={p.returncode}\n{p.stdout}\n{p.stderr}\ncodes={sorted(p.codes)}"
        self.assertEqual(p.returncode, exit_code, msg)
        if code:
            self.assertIn(code, p.codes, msg)
            self.assertIn(code, p.stderr, msg)

    def assertAllow(self, p, not_codes=()):
        msg = f"exit={p.returncode}\n{p.stdout}\n{p.stderr}\ncodes={sorted(p.codes)}"
        self.assertEqual(p.returncode, 0, msg)
        for c in not_codes:
            self.assertNotIn(c, p.codes, msg)

    def assertNoCode(self, p, *codes):
        for c in codes:
            self.assertNotIn(c, p.codes, f"{c} present\n{p.stderr}")


DECISION_LOG_HEAD = ("# Team Decision Log\n\n| ID | Decision | Status | Owner | Evidence / Notes |\n"
                     "|---|---|---|---|---|\n")


def accept_decisions(sb, *ids, toml_status="ACCEPTED", log_status="ACCEPTED", toml=True, log=True):
    """Record decisions the way the gate honours them (GATE-APPR-001): ACCEPTED in spec/decisions.toml and an
    ACCEPTED row in project/DECISION_LOG.md. Appends to existing files. Does not commit."""
    if toml:
        old = sb.read("spec/decisions.toml") if (sb.repo / "spec/decisions.toml").exists() else ""
        sb.write("spec/decisions.toml", old + "".join(
            f'[[decision]]\nid = {q(i)}\nstatus = {q(toml_status)}\ntitle = "t"\n\n' for i in ids))
    if log:
        old = sb.read("project/DECISION_LOG.md") if (sb.repo / "project/DECISION_LOG.md").exists() else DECISION_LOG_HEAD
        sb.write("project/DECISION_LOG.md", old + "".join(
            f"| {i} | decision | {log_status} | Human | test |\n" for i in ids))


class ApprovalCase(GateCase):
    """Sandboxes whose base already holds decision D-96 as ACCEPTED (toml + log row) and the human approver
    `rmaheedharan` (from the fixture tree), so an approval added with a change can reference D-96."""

    def sandbox(self, commit=True, **kw):
        sb = super().sandbox(commit=False, **kw)
        accept_decisions(sb, "D-96")
        if commit:
            sb.commit_all("base")
        return sb
