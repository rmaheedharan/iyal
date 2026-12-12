#!/usr/bin/env python3
"""Black-box tests for `scripts/quality-gate spec` (M0-09T, Iniya).

Written from the contract only: implementation/QUALITY_GATE_DESIGN.md s3 (modes, exit
codes), s8 (report fields), M0-07 s5.5 (V-* codes) and the lead clarifications of
2026-12-06. The gate implementation was NOT read. Gaps are in CONTRACT_QUESTIONS.md.

Run:  IYAL_GATE=/path/to/scripts/quality-gate python3 -m unittest discover -s Tests/Gate -p 'test_*.py' -v
Default gate: <repo root>/scripts/quality-gate. A missing gate is a FAILURE, never a skip.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import tomllib
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
FIXROOT = REPO / "Tests" / "Fixtures" / "Spec"
GATE = Path(os.environ.get("IYAL_GATE") or REPO / "scripts" / "quality-gate").resolve()
GATE_ROOT = GATE.parent.parent  # repo that owns the gate under test
COPY_DIRS = ["scripts", "tooling", "spec/schema"]  # CONTRACT_QUESTIONS Q1
TIMEOUT = 120

REQUIRED_TOP = ["schema_version", "mode", "decision", "exit_code", "base_ref", "environment", "started_at",
                "duration_s", "results", "counts", "skipped", "quarantined", "deferred", "coverage",
                "findings", "spec_change_check", "git_status_before", "git_status_after", "security_scan", "human_review",
                "artifacts"]
ENV_KEYS = ["os", "arch", "xcode", "swift", "runner_label", "hardware_class"]
RESULT_STATUS = {"PASS", "FAIL", "BLOCKED", "NOT_RUN", "DEFERRED_TO_CI", "SKIPPED", "QUARANTINED", "WAIVED"}
COVERAGE_KEYS = ["ac_total", "ac_with_required_tests", "unmapped"]
RESULT_KEYS = ["id", "kind", "status", "test_ids", "evidence"]


def sh(cmd, cwd, env=None, check=True):
    r = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True, timeout=TIMEOUT)
    if check and r.returncode != 0:
        raise RuntimeError(f"{cmd} failed: {r.stderr}")
    return r


class Sandbox:
    """A throwaway Git repo holding the gate files plus a fixture tree; reports go to a temp cache dir."""

    def __init__(self, fixture="good"):
        self.tmp = Path(tempfile.mkdtemp(prefix="iyal-gate-test-"))
        self.repo = self.tmp / "repo"
        self.home = self.tmp / "home"
        self.cache = self.tmp / "cache"
        for d in (self.repo, self.home, self.cache):
            d.mkdir()
        self.fixture = FIXROOT / fixture
        self.expected = tomllib.loads((self.fixture / "expected.toml").read_text())
        if not (GATE_ROOT / "scripts" / "quality-gate").is_file():
            raise AssertionError(f"gate not found at {GATE} (set IYAL_GATE)")
        self._build()

    def git(self, *a):
        return sh(["git", "-C", str(self.repo), "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false",
                   "-c", "core.hooksPath=/dev/null", *a], self.repo, env=self.env_git())

    def env_git(self):
        e = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "IYAL_GATE"))}  # hooks export GIT_DIR etc.
        e.update(GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_SYSTEM="/dev/null", HOME=str(self.home))
        return e

    def _build(self):
        for d in COPY_DIRS:
            src = GATE_ROOT / d
            if src.exists():
                shutil.copytree(src, self.repo / d, dirs_exist_ok=True, symlinks=True)
        shutil.copytree(FIXROOT / "good" / "tree", self.repo, dirs_exist_ok=True)
        self.git("init", "-q", "-b", "main")
        if self.expected.get("base") == "good":
            self.git("add", "-A"); self.git("commit", "-q", "-m", "base")
            self._overlay()
        else:
            self._overlay()
            self.git("add", "-A"); self.git("commit", "-q", "-m", "base")

    def _overlay(self):
        ov = self.fixture / "overlay"
        if ov.exists():
            shutil.copytree(ov, self.repo, dirs_exist_ok=True)
        for rel in self.expected.get("delete", []):
            (self.repo / rel).unlink()
        readme = self.repo / "README.txt"
        if readme.exists() and self.fixture.name == "bad-V-GATE-000":
            readme.unlink()

    def env(self, extra=None):
        e = {k: v for k, v in os.environ.items()
             if k not in ("CI", "RUNNER_OS", "GITHUB_ACTIONS") and not k.startswith(("GIT_", "IYAL_GATE"))}
        e.update(HOME=str(self.home), XDG_CACHE_HOME=str(self.cache), GIT_CONFIG_GLOBAL="/dev/null",
                 GIT_CONFIG_SYSTEM="/dev/null", TMPDIR=str(self.tmp))
        e.update(extra or {})
        return e

    def run(self, args=None, env=None):
        args = args if args is not None else self.expected.get("args", ["spec"])
        gate = self.repo / "scripts" / "quality-gate"
        return subprocess.run([str(gate), *args], cwd=self.repo, env=self.env(env), capture_output=True,
                              text=True, timeout=TIMEOUT)

    def reports(self):
        return sorted(self.cache.rglob("quality-report.json"), key=lambda p: p.stat().st_mtime)

    def report(self):
        r = self.reports()
        return json.loads(r[-1].read_text()) if r else None

    def porcelain(self):
        return self.git("status", "--porcelain", "--ignored").stdout

    def close(self):
        shutil.rmtree(self.tmp, ignore_errors=True)


def findings(sb):
    rep = sb.report()
    return (rep or {}).get("findings", [])


def codes(sb):
    return {f.get("code") for f in findings(sb)}


def text_of(proc, sb):
    rep = sb.reports()
    return proc.stdout + "\n" + proc.stderr + "\n" + (rep[-1].read_text() if rep else "")


class GateCase(unittest.TestCase):
    def sandbox(self, fixture="good"):
        sb = Sandbox(fixture)
        self.addCleanup(sb.close)
        return sb


class TestGatePresent(GateCase):
    def test_gate_exists_and_is_executable(self):  # ENG-BOOT-002
        self.assertTrue(GATE.is_file(), f"gate not found at {GATE} (set IYAL_GATE)")
        self.assertTrue(os.access(GATE, os.X_OK), "gate is not executable")


class TestExitCodes(GateCase):
    def test_exit_0_on_valid_catalogue(self):
        sb = self.sandbox("good")
        before = sb.porcelain()
        p = sb.run()
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        rep = sb.report()
        self.assertIsNotNone(rep, "no quality-report.json written under XDG_CACHE_HOME")
        self.assertEqual(rep["decision"], "ALLOW")
        self.assertEqual(rep["exit_code"], 0)
        self.assertEqual(rep["mode"], "spec")
        self.assertEqual(before, "")

    def test_exit_2_unknown_mode(self):
        p = self.sandbox().run(["no-such-mode"])
        self.assertEqual(p.returncode, 2, p.stdout + p.stderr)

    def test_exit_2_no_arguments(self):
        p = self.sandbox().run([])
        self.assertEqual(p.returncode, 2, p.stdout + p.stderr)

    def test_exit_15_unapproved_spec_change(self):
        sb = self.sandbox("bad-V-SPC-001")
        p = sb.run()
        self.assertEqual(p.returncode, 15, p.stdout + p.stderr)
        self.assertIn("V-SPC-001", codes(sb))
        self.assertIn("V-SPC-001:", p.stderr)

    def test_exit_16_required_catalogue_missing(self):
        sb = self.sandbox("bad-V-GATE-000")
        p = sb.run()
        self.assertEqual(p.returncode, 16, p.stdout + p.stderr)
        self.assertIn("V-GATE-000", codes(sb))
        self.assertIn("V-GATE-000:", p.stderr)

    def test_exit_16_tool_missing_fails_closed(self):
        """No python3 on PATH: the gate must fail closed (16), never ALLOW."""
        sb = self.sandbox("good")
        bindir = sb.tmp / "bin"
        bindir.mkdir()
        for tool in ("bash", "sh", "env", "git", "uname", "dirname", "basename", "cat", "mkdir", "date", "sed",
                     "grep", "awk", "tr", "head", "tail", "readlink", "realpath", "mktemp", "rm", "cp", "mv",
                     "sort", "id", "wc", "cut", "ls", "find", "xargs", "tee", "printf", "true", "false", "sleep"):
            w = shutil.which(tool)
            if w:
                (bindir / tool).symlink_to(w)
        p = sb.run(env={"PATH": str(bindir)})
        self.assertEqual(p.returncode, 16, p.stdout + p.stderr)

    def test_exit_17_report_fails_own_schema(self):
        """Induced by tightening spec/schema/quality-report.schema.json (Q5)."""
        sb = self.sandbox("good")
        sp = sb.repo / "spec" / "schema" / "quality-report.schema.json"
        self.assertTrue(sp.exists(), "gate repo has no spec/schema/quality-report.schema.json (s8)")
        schema = json.loads(sp.read_text())
        schema.setdefault("required", []).append("zz_field_that_no_report_has")
        sp.write_text(json.dumps(schema))
        p = sb.run()
        self.assertEqual(p.returncode, 17, p.stdout + p.stderr)

    def test_exit_10_parse_error_is_V_CAT_001(self):
        sb = self.sandbox("bad-V-CAT-001")
        p = sb.run()
        self.assertEqual(p.returncode, 10, p.stdout + p.stderr)
        self.assertIn("V-CAT-001", codes(sb))


class TestMoreContract(GateCase):
    def test_exit_16_not_a_git_repo(self):
        sb = self.sandbox("good")
        shutil.rmtree(sb.repo / ".git")
        p = sb.run()
        self.assertEqual(p.returncode, 16, p.stdout + p.stderr)

    def test_exit_16_schema_file_missing(self):
        sb = self.sandbox("good")
        sp = sb.repo / "spec" / "schema" / "quality-report.schema.json"
        self.assertTrue(sp.exists())
        sp.unlink()
        sb.git("add", "-A")
        p = sb.run()
        self.assertEqual(p.returncode, 16, p.stdout + p.stderr)

    def test_exit_16_unknown_base_ref(self):
        p = self.sandbox("good").run(["spec", "--base", "no-such-ref-xyz"])
        self.assertEqual(p.returncode, 16, p.stdout + p.stderr)

    def test_exit_2_acceptance_without_ids(self):
        p = self.sandbox("good").run(["acceptance"])
        self.assertEqual(p.returncode, 2, p.stdout + p.stderr)

    def test_exit_13_acceptance_unknown_id(self):
        p = self.sandbox("good").run(["acceptance", "--ids", "AC-NOPE-999"])
        self.assertEqual(p.returncode, 13, p.stdout + p.stderr)

    def test_report_dir_override(self):
        sb = self.sandbox("good")
        d = sb.tmp / "custom-reports"
        p = sb.run(env={"IYAL_GATE_REPORT_DIR": str(d)})
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertTrue((d / "quality-report.json").exists() or list(d.rglob("quality-report.json")))

    def test_dirty_tree_report_dir_has_fingerprint_suffix(self):
        sb = self.sandbox("bad-V-SPC-001")  # working tree differs from HEAD
        sb.run()
        names = [r.parent.name for r in sb.reports()]
        self.assertTrue(names and all("-wt" in n for n in names), names)

    def test_clean_tree_report_dir_is_head_sha(self):
        sb = self.sandbox("good")
        sb.run()
        head = sb.git("rev-parse", "HEAD").stdout.strip()
        self.assertEqual([r.parent.name for r in sb.reports()], [head])

    def test_baselined_gap_is_known_gap_not_pass_and_does_not_block(self):
        sb = self.sandbox("ok-known-gap-V-PRI-001")
        # The decision log is read at the base: put the ACCEPTED row into the base commit.
        (sb.repo / "project").mkdir(exist_ok=True)
        (sb.repo / "project/DECISION_LOG.md").write_text(
            "# Team Decision Log\n\n| ID | Decision | Status | Owner | Evidence / Notes |\n|---|---|---|---|---|\n"
            "| D-97 | decision | ACCEPTED | Human | test |\n", encoding="utf-8")
        sb.git("add", "-A")
        sb.git("commit", "-q", "--amend", "--no-edit")
        p = sb.run()
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        hits = [f for f in findings(sb) if f.get("code") == "V-PRI-001"]
        self.assertTrue(hits, "baselined finding must still be reported")
        for f in hits:
            self.assertEqual(f.get("status"), "KNOWN_GAP")

    def test_ac_priority_gap_without_baseline_blocks(self):
        sb = self.sandbox("bad-V-PRI-001")
        self.assertEqual(sb.run().returncode, 10)

    def test_baseline_of_forbidden_code_is_V_GATE_002(self):
        sb = self.sandbox("bad-V-GATE-002")
        p = sb.run()
        self.assertEqual(p.returncode, 10, p.stdout + p.stderr)
        self.assertIn("V-GATE-002", codes(sb))

    def test_stale_baseline_is_V_GATE_003(self):
        sb = self.sandbox("bad-V-GATE-003")
        p = sb.run()
        self.assertEqual(p.returncode, 10, p.stdout + p.stderr)
        self.assertIn("V-GATE-003", codes(sb))


class TestReport(GateCase):
    def setUp(self):
        self.sb = self.sandbox("good")
        self.p = self.sb.run()
        self.rep = self.sb.report()
        self.assertIsNotNone(self.rep, "no report written")

    def test_required_top_level_fields(self):
        missing = [k for k in REQUIRED_TOP if k not in self.rep]
        self.assertEqual(missing, [])

    def test_commit_identity_present(self):
        self.assertTrue(self.rep.get("commit_sha") or self.rep.get("worktree_fingerprint"))

    def test_commit_sha_matches_head_if_given(self):
        if self.rep.get("commit_sha"):
            head = self.sb.git("rev-parse", "HEAD").stdout.strip()
            self.assertEqual(self.rep["commit_sha"], head)

    def test_decision_and_exit_code_consistent(self):
        self.assertIn(self.rep["decision"], ("ALLOW", "BLOCK"))
        self.assertEqual(self.rep["exit_code"], self.p.returncode)
        self.assertEqual(self.rep["decision"] == "ALLOW", self.p.returncode == 0)

    def test_environment_fields(self):
        env = self.rep["environment"]
        self.assertEqual([k for k in ENV_KEYS if k not in env], [])
        self.assertEqual(env["os"].lower() in ("linux", "darwin", "macos"), True, env["os"])

    def test_results_shape(self):
        self.assertIsInstance(self.rep["results"], list)
        for r in self.rep["results"]:
            self.assertEqual([k for k in RESULT_KEYS if k not in r], [], r)
            self.assertIn(r["status"], RESULT_STATUS, r)
            self.assertIsInstance(r["test_ids"], list)
            self.assertIsInstance(r["evidence"], list)

    def test_coverage_counts_match_fixture(self):
        cov = self.rep["coverage"]
        self.assertEqual([k for k in COVERAGE_KEYS if k not in cov], [])
        self.assertEqual(cov["ac_total"], 2)
        self.assertEqual(cov["ac_with_required_tests"], 2)
        self.assertEqual(cov["unmapped"], [])

    def test_lists_are_lists_and_empty_for_clean_run(self):
        for k in ("skipped", "quarantined", "deferred", "artifacts"):
            self.assertIsInstance(self.rep[k], list, k)
        self.assertEqual(self.rep["skipped"], [])
        self.assertEqual(self.rep["quarantined"], [])

    def test_artifacts_have_path_and_sha256(self):
        for a in self.rep["artifacts"]:
            self.assertIn("path", a)
            self.assertRegex(a["sha256"], r"^[0-9a-f]{64}$")

    def test_timing_fields(self):
        self.assertIsInstance(self.rep["duration_s"], (int, float))
        self.assertRegex(self.rep["started_at"], r"^\d{4}-\d{2}-\d{2}T")

    def test_markdown_report_written_next_to_json(self):
        js = self.sb.reports()[-1]
        self.assertTrue(list(js.parent.glob("*.md")), "no .md report beside quality-report.json (s8)")


class TestHygiene(GateCase):
    """ENG-BOOT-008: gate output must not dirty the repository."""

    def _check(self, fixture):
        sb = self.sandbox(fixture)
        before = sb.porcelain()
        p = sb.run()
        after = sb.porcelain()
        self.assertEqual(before, "", "precondition: repo clean")
        self.assertEqual(after, "", f"gate dirtied the repo:\n{after}\n{p.stdout}{p.stderr}")
        reps = sb.reports()
        if p.returncode not in (2, 16):
            self.assertTrue(reps, "report must be written outside the repo")
        for r in reps:
            self.assertNotIn(sb.repo, r.parents)
        return sb

    def test_clean_on_allow(self):
        self._check("good")

    def test_clean_on_block(self):
        self._check("bad-V-PRI-001")

    def test_report_records_clean_git_status(self):
        sb = self._check("good")
        rep = sb.report()
        self.assertEqual(rep["git_status_before"] in ("", [], None) or not rep["git_status_before"], True)
        self.assertEqual(not rep["git_status_after"], True)

    def test_stage_times_are_reported_and_do_not_change_the_decision(self):
        # GATE-OD-002 item 1: per-stage elapsed time in stderr, the JSON report and the Markdown report.
        sb = self.sandbox("good")
        p = sb.run(["spec"])
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertRegex(p.stderr, r"gate-stage-time spec: [0-9.]+ s")
        rep = sb.report()
        timings = rep["stage_timings"]
        self.assertEqual([t["stage"] for t in timings], ["spec"])
        self.assertTrue(all(isinstance(t["elapsed_s"], (int, float)) and t["elapsed_s"] >= 0 for t in timings))
        self.assertEqual(rep["decision"], "ALLOW")
        md = sb.reports()[0].with_name("quality-report.md")
        self.assertIn("## Stage times", md.read_text(encoding="utf-8"))

    def test_no_ignore_rules_or_hidden_files_in_repo(self):
        sb = self._check("good")
        names = {p.name for p in sb.repo.rglob("*") if ".git" not in p.relative_to(sb.repo).parts}
        self.assertNotIn(".gitignore", names)
        self.assertEqual(sb.git("ls-files", "--others", "--ignored", "--exclude-standard").stdout, "")


class TestNegativeFixtures(GateCase):
    """One broken catalogue per V-* code (ENG-BOOT-003). Extra codes are tolerated; the expected one is required."""

    CODES = ["V-ID-001", "V-ID-002", "V-ID-003", "V-ID-004", "V-REQ-001", "V-REQ-002", "V-REQ-003",
             "V-PRI-001", "V-TST-001", "V-TST-002", "V-TST-005", "V-SPC-001", "V-WVR-001",
             "V-QUA-001", "V-QUA-003", "V-QUA-005", "V-FIX-001", "V-GATE-000", "V-CAT-001", "V-GATE-002", "V-GATE-003"]

    def test_every_code_has_a_fixture(self):
        have = {p.name[4:] for p in FIXROOT.glob("bad-*")}
        self.assertTrue((FIXROOT / "ok-known-gap-V-PRI-001").is_dir())
        self.assertEqual(sorted(set(self.CODES) - have), [])
        self.assertEqual(sorted(have - set(self.CODES)), [])

    def test_fixtures_detect_their_code(self):
        for code in self.CODES:
            with self.subTest(code=code):
                sb = Sandbox("bad-" + code)
                try:
                    exp = sb.expected
                    p = sb.run()
                    self.assertEqual(p.returncode, exp["exit_code"], p.stdout + p.stderr)
                    self.assertIn(exp["code"], codes(sb), text_of(p, sb))
                    self.assertIn(exp["code"] + ":", p.stderr)
                    for f in findings(sb):
                        self.assertEqual([k for k in ("code", "message", "ref", "stage") if k not in f], [], f)
                finally:
                    sb.close()

    def test_good_fixture_reports_no_v_codes(self):
        import re
        sb = self.sandbox("good")
        p = sb.run()
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual(findings(sb), [])
        self.assertEqual(re.findall(r"V-[A-Z]+-\d{3}", p.stderr), [])


if __name__ == "__main__":
    unittest.main()

# covers: ENG-BOOT-002
# covers: ENG-BOOT-003
# covers: ENG-BOOT-007
# covers: ENG-BOOT-008
# covers: ENG-BOOT-010
