"""Black-box tests: the gate's macOS profile reads the macOS job's xcresult (M0-17-Q1b, Iniya).

# covers: ENG-BOOT-004
# covers: ENG-BOOT-006

The sandbox runs on any OS. To reach the macOS profile on Linux, the child gate process gets a `sitecustomize.py`
that makes `platform.system()` return "Darwin". Only the xcresult JSON path is tested this way. Reading a real
`.xcresult` bundle needs `xcrun` and is a macOS-runner check.

Layout: the real shape comes from Xcode 26.6 on macos-26 (run 47672009909): testNodes -> Test Plan -> bundle ->
Test Suite -> Test Case, id "Suite/test()", result "Passed". Result strings "Failed", "Skipped" and
"Expected Failure" have not been seen in real output yet. Those tests say "layout UNVERIFIED for this result string".
"""
import json
import os
import sys
import unittest
from pathlib import Path

from gate_harness import GateCase, MARK, PY_TEST_OK, default_tests_toml, q, arr

DROP = ("IYAL_GATE_FORCE_PROFILE",)
SHIM = "import platform\nplatform.system = lambda: 'Darwin'\n"


def case(suite, method, result="Passed"):
    return {"name": f"{method}()", "nodeIdentifier": f"{suite}/{method}()", "nodeType": "Test Case", "result": result,
            "durationInSeconds": 0.01}


def sample(unit_cases=(("IYALTests", "testBundleIdentifier"),), ui_cases=(("IYALUITests", "testLaunchShowsWindow"),),
           results=None):
    """The real tree shape: Test Plan -> bundle -> Test Suite -> Test Case."""
    results = results or {}

    def bundle(name, kind, cases):
        suites = {}
        for s, m in cases:
            suites.setdefault(s, []).append(case(s, m, results.get(f"{s}.{m}", "Passed")))
        return {"name": name, "nodeType": kind, "result": "Passed", "children": [
            {"name": s, "nodeType": "Test Suite", "result": "Passed", "children": cs} for s, cs in suites.items()]}
    kids = []
    if unit_cases:
        kids.append(bundle("IYALTests", "Unit test bundle", unit_cases))
    if ui_cases:
        kids.append(bundle("IYALUITests", "UI test bundle", ui_cases))
    return {"devices": [{"platform": "macOS", "osVersion": "26.7.2", "architecture": "arm64"}],
            "testNodes": [{"name": "IYAL", "nodeType": "Test Plan", "result": "Passed", "children": kids}],
            "testPlanConfigurations": [{"configurationId": "1", "configurationName": "Test Scheme Action"}]}


def mac_entry(tid, covers, cases, path="Tests/Sample/SampleTests.swift", fw="xctest"):
    return (f"[[test]]\ntest_id = {q(tid)}\nname = {q(tid)}\npath = {q(path)}\nframework = {q(fw)}\nkind = \"unit\"\n"
            f"environment = \"macos-hosted\"\ncovers = {arr(covers)}\nfixtures = []\nrequired = true\n"
            f"profiles = [\"pr\"]\nowner = \"iniya\"\nexpected_runtime_s = 1\nevidence = \"xcresult\"\n"
            f"cases = {arr(cases)}\n\n")


class XcCase(GateCase):
    def setup_xc(self, data=None, stamp="head", raw=None, tests_toml=None, swift=False):
        sb = self.sandbox(tests_toml=tests_toml)
        if swift:
            sb.write("Tests/Sample/SampleTests.swift", "// " + MARK[2:] + "AC-DOC-002\n// test-id: T-MAC-1\n")
            sb.commit_all("swift")
        shim = sb.tmp / "shim"
        shim.mkdir()
        (shim / "sitecustomize.py").write_text(SHIM)
        xc = sb.tmp / "xc"
        xc.mkdir()
        if raw is not None:
            (xc / "xcresult-tests.json").write_bytes(raw)
        elif data is not None:
            (xc / "xcresult-tests.json").write_text(json.dumps(data))
        if stamp == "head":
            (xc / "xcresult-commit.txt").write_text(sb.git("rev-parse", "HEAD"))
        elif stamp:
            (xc / "xcresult-commit.txt").write_text(stamp + "\n")
        return sb, xc, str(shim)

    def pr(self, sb, xc, shim, extra_env=None, args=None, drop=DROP):
        env = {"PYTHONPATH": shim}
        env.update(extra_env or {})
        return sb.run(["pr", "--base", "HEAD", *(args if args is not None else ["--xcresult", str(xc)])],
                      env=env, drop=drop)


class TestXcresultOutcomes(XcCase):
    def test_pass_case_real_layout_is_allowed(self):
        sb, xc, shim = self.setup_xc(sample())
        p = self.pr(sb, xc, shim)
        self.assertAllow(p, not_codes=("V-GATE-008", "V-GATE-009", "V-TST-006"))
        self.assertEqual(p.report["decision"], "ALLOW")
        self.assertEqual([r["status"] for r in p.report["results"] if r["id"] == "xcodebuild-test"], ["PASS"])
        self.assertFalse(p.report["deferred"])

    def test_pass_case_directory_input_is_read(self):
        sb, xc, shim = self.setup_xc(sample())
        self.assertAllow(self.pr(sb, xc, shim, args=["--xcresult", str(xc)]))

    def test_failed_case_is_exit_12(self):
        """layout UNVERIFIED for this result string ("Failed")."""
        sb, xc, shim = self.setup_xc(sample(results={"IYALTests.testBundleIdentifier": "Failed"}))
        p = self.pr(sb, xc, shim)
        self.assertBlock(p, 12, "T-FAIL")

    def test_skipped_case_is_exit_14(self):
        """layout UNVERIFIED for this result string ("Skipped")."""
        sb, xc, shim = self.setup_xc(sample(results={"IYALUITests.testLaunchShowsWindow": "Skipped"}))
        p = self.pr(sb, xc, shim)
        self.assertBlock(p, 14, "V-SKP-002")

    def test_expected_failure_is_exit_14_known_issue(self):
        """layout UNVERIFIED for this result string ("Expected Failure")."""
        sb, xc, shim = self.setup_xc(sample(results={"IYALTests.testBundleIdentifier": "Expected Failure"}))
        p = self.pr(sb, xc, shim)
        self.assertBlock(p, 14, "V-SKP-003")

    def test_unknown_result_string_is_never_a_pass(self):
        """layout UNVERIFIED for this result string (an unseen string such as "Mixed")."""
        sb, xc, shim = self.setup_xc(sample(results={"IYALTests.testBundleIdentifier": "Mixed"}))
        p = self.pr(sb, xc, shim)
        self.assertNotEqual(p.returncode, 0, p.all_text)
        self.assertNotEqual(p.report["decision"], "ALLOW")

    def test_zero_test_cases_is_exit_14(self):
        sb, xc, shim = self.setup_xc(sample(unit_cases=(), ui_cases=()))
        p = self.pr(sb, xc, shim)
        self.assertBlock(p, 14, "V-TST-006")

    def test_one_failure_among_passes_still_fails(self):
        """layout UNVERIFIED for this result string ("Failed")."""
        sb, xc, shim = self.setup_xc(sample(unit_cases=(("IYALTests", "testA"), ("IYALTests", "testB")),
                                            results={"IYALTests.testB": "Failed"}))
        self.assertBlock(self.pr(sb, xc, shim), 12, "T-FAIL")


class TestXcresultInput(XcCase):
    def test_malformed_json_is_V_GATE_009_exit_16(self):
        sb, xc, shim = self.setup_xc(raw=b"{ not json")
        self.assertBlock(self.pr(sb, xc, shim), 16, "V-GATE-009")

    def test_empty_file_is_V_GATE_009_exit_16(self):
        sb, xc, shim = self.setup_xc(raw=b"")
        self.assertBlock(self.pr(sb, xc, shim), 16, "V-GATE-009")

    def test_binary_garbage_is_V_GATE_009_exit_16(self):
        sb, xc, shim = self.setup_xc(raw=b"\xff\xfe\x00\x01")
        self.assertBlock(self.pr(sb, xc, shim), 16, "V-GATE-009")

    def test_json_without_testNodes_is_V_GATE_009_exit_16(self):
        sb, xc, shim = self.setup_xc({"devices": []})
        self.assertBlock(self.pr(sb, xc, shim), 16, "V-GATE-009")

    def test_json_list_at_top_is_V_GATE_009_exit_16(self):
        sb, xc, shim = self.setup_xc(raw=b"[]")
        self.assertBlock(self.pr(sb, xc, shim), 16, "V-GATE-009")

    def test_missing_path_is_V_GATE_009_exit_16(self):
        sb, xc, shim = self.setup_xc(sample())
        self.assertBlock(self.pr(sb, xc, shim, args=["--xcresult", str(sb.tmp / "nope")]), 16, "V-GATE-009")

    def test_directory_without_results_is_V_GATE_009_exit_16(self):
        sb, xc, shim = self.setup_xc()
        self.assertBlock(self.pr(sb, xc, shim), 16, "V-GATE-009")

    def test_no_xcresult_flag_on_macos_profile_is_V_GATE_009_exit_16(self):
        sb, xc, shim = self.setup_xc(sample())
        self.assertBlock(self.pr(sb, xc, shim, args=[]), 16, "V-GATE-009")

    def test_unreadable_bundle_is_V_GATE_009_exit_16(self):
        """A .xcresult directory cannot be read when xcrun fails (a stub that always fails): fails closed."""
        sb, xc, shim = self.setup_xc()
        b = sb.tmp / "bundle" / "Run.xcresult"
        b.mkdir(parents=True)
        (b / "Info.plist").write_text("x")
        (b.parent / "xcresult-commit.txt").write_text(sb.git("rev-parse", "HEAD"))
        # Portable PATH: a stub dir first (the running python as python3, and an xcrun that always fails), then the
        # directory of that python and the system dirs. On macOS the real xcrun in /usr/bin is never reached.
        stub = sb.tmp / "stubbin"
        stub.mkdir()
        (stub / "python3").symlink_to(sys.executable)
        (stub / "xcrun").write_text("#!/bin/sh\necho 'xcrun: error: unable to find utility (test stub)' >&2\nexit 1\n")
        (stub / "xcrun").chmod(0o755)
        path = os.pathsep.join([str(stub), str(Path(sys.executable).resolve().parent), "/usr/bin", "/bin"])
        p = self.pr(sb, xc, shim, args=["--xcresult", str(b)], extra_env={"PATH": path})
        self.assertBlock(p, 16, "V-GATE-009")


class TestXcresultStamp(XcCase):
    def test_wrong_commit_stamp_is_V_GATE_009_exit_16(self):
        sb, xc, shim = self.setup_xc(sample(), stamp="0" * 40)
        self.assertBlock(self.pr(sb, xc, shim), 16, "V-GATE-009")

    def test_wrong_commit_stamp_fails_in_ci_too(self):
        sb, xc, shim = self.setup_xc(sample(), stamp="0" * 40)
        self.assertBlock(self.pr(sb, xc, shim, {"GITHUB_ACTIONS": "true"}), 16, "V-GATE-009")

    def test_missing_stamp_fails_in_ci(self):
        sb, xc, shim = self.setup_xc(sample(), stamp=None)
        p = self.pr(sb, xc, shim, {"GITHUB_ACTIONS": "true"})
        self.assertBlock(p, 16, "V-GATE-009")
        self.assertIn("xcresult-commit.txt", p.all_text)

    def test_missing_stamp_is_allowed_locally(self):
        sb, xc, shim = self.setup_xc(sample(), stamp=None)
        self.assertAllow(self.pr(sb, xc, shim), not_codes=("V-GATE-009",))

    def test_correct_stamp_in_ci_is_allowed(self):
        sb, xc, shim = self.setup_xc(sample())
        p = self.pr(sb, xc, shim, {"GITHUB_ACTIONS": "true", "RUNNER_OS": "macOS", "CI": "true"})
        self.assertAllow(p, not_codes=("V-GATE-009",))


class TestXcresultProfile(XcCase):
    def test_force_linux_portable_defers_xcode(self):
        sb, xc, shim = self.setup_xc(sample(results={"IYALTests.testBundleIdentifier": "Failed"}))
        p = self.pr(sb, xc, shim, {"IYAL_GATE_FORCE_PROFILE": "linux-portable"}, drop=())
        self.assertBlock(p, 16, "V-GATE-008")  # deferred in pr mode; the failing xcresult was never read
        self.assertNoCode(p, "T-FAIL")

    def test_force_profile_other_values_are_ignored(self):
        for v in ("macos-hosted", "macos-local", "", "Linux-Portable", "linux-portable "):
            with self.subTest(value=v):
                sb, xc, shim = self.setup_xc(sample(results={"IYALTests.testBundleIdentifier": "Failed"}))
                p = self.pr(sb, xc, shim, {"IYAL_GATE_FORCE_PROFILE": v}, drop=())
                self.assertBlock(p, 12, "T-FAIL")  # macOS profile still active

    def test_harness_forces_linux_profile_by_default(self):
        sb, xc, shim = self.setup_xc(sample())
        p = self.pr(sb, xc, shim, drop=())
        self.assertBlock(p, 16, "V-GATE-008")


class TestXcresultCasesMapping(XcCase):
    def toml(self, *entries):
        return default_tests_toml("".join(entries))

    def run_with(self, results_map, *entries, **kw):
        sb, xc, shim = self.setup_xc(sample(results=results_map), tests_toml=self.toml(*entries), swift=True)
        return self.pr(sb, xc, shim, **kw)

    def test_catalogued_cases_found_and_passed_is_allowed(self):
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier", "IYALUITests.testLaunchShowsWindow"])
        p = self.run_with({}, e)
        self.assertAllow(p)
        self.assertEqual([r["status"] for r in p.report["results"] if r["id"] == "T-MAC-1"], ["PASS"])

    def test_swift_testing_framework_also_maps(self):
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier"], fw="swift-testing")
        p = self.run_with({}, e)
        self.assertAllow(p)
        self.assertEqual([r["status"] for r in p.report["results"] if r["id"] == "T-MAC-1"], ["PASS"])

    def test_missing_catalogued_case_blocks(self):
        """No catalogued case matches any xcresult case: V-TST-009 (not V-SKP-001), with the exit of V-TST-009."""
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testDoesNotExist"])
        p = self.run_with({}, e)
        self.assertIn("V-TST-009", p.codes, p.all_text)
        self.assertNotIn("V-SKP-001", p.codes, p.all_text)
        self.assertNotEqual(p.report["decision"], "ALLOW")
        e2 = mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier", "IYALTests.testGone"])
        p2 = self.run_with({}, e2)
        self.assertEqual(p.returncode, p2.returncode, "all-missing and one-missing must end with the same exit code")
        self.assertNotIn(p.returncode, (0, 14), p.all_text)

    def test_one_missing_case_of_two_is_V_TST_009(self):
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier", "IYALTests.testGone"])
        p = self.run_with({}, e)
        self.assertIn("V-TST-009", p.codes, p.all_text)
        self.assertNotIn("V-SKP-001", p.codes, p.all_text)
        self.assertNotEqual(p.returncode, 0)

    def test_entry_result_comes_from_its_own_cases_only(self):
        """layout UNVERIFIED for this result string ("Failed"). A failure elsewhere must not fail this entry."""
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier"])
        p = self.run_with({"IYALUITests.testLaunchShowsWindow": "Failed"}, e)
        self.assertEqual([r["status"] for r in p.report["results"] if r["id"] == "T-MAC-1"], ["PASS"])
        self.assertBlock(p, 12, "T-FAIL")  # the stage still fails on the other failing case

    def test_entry_whose_case_failed_is_FAIL(self):
        """layout UNVERIFIED for this result string ("Failed")."""
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier"])
        p = self.run_with({"IYALTests.testBundleIdentifier": "Failed"}, e)
        self.assertEqual([r["status"] for r in p.report["results"] if r["id"] == "T-MAC-1"], ["FAIL"])
        self.assertIn("T-FAIL", p.codes)
        self.assertNotEqual(p.returncode, 0)

    def test_entry_whose_case_is_skipped_is_not_a_pass(self):
        """layout UNVERIFIED for this result string ("Skipped")."""
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier"])
        p = self.run_with({"IYALTests.testBundleIdentifier": "Skipped"}, e)
        self.assertNotEqual([r["status"] for r in p.report["results"] if r["id"] == "T-MAC-1"], ["PASS"])
        self.assertIn("V-SKP-002", p.codes, p.all_text)
        self.assertEqual(p.returncode, 14, p.all_text)

    def test_entry_whose_case_is_expected_failure_is_V_SKP_003(self):
        """layout UNVERIFIED for this result string ("Expected Failure")."""
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier"])
        p = self.run_with({"IYALTests.testBundleIdentifier": "Expected Failure"}, e)
        self.assertIn("V-SKP-003", p.codes, p.all_text)
        self.assertEqual(p.returncode, 14, p.all_text)

    def test_macos_hosted_entry_with_no_cases_key_is_V_TST_009_or_blocked(self):
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], [])
        p = self.run_with({}, e)
        self.assertNotEqual(p.returncode, 0, p.all_text)
        self.assertNotEqual(p.report["decision"], "ALLOW")

    def test_macos_hosted_entry_is_deferred_on_linux_profile(self):
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier"])
        sb, xc, shim = self.setup_xc(sample(), tests_toml=self.toml(e), swift=True)
        p = self.pr(sb, xc, shim, {"IYAL_GATE_FORCE_PROFILE": "linux-portable"}, drop=())
        self.assertEqual([r["status"] for r in p.report["results"] if r["id"] == "T-MAC-1"], ["DEFERRED_TO_CI"])


if __name__ == "__main__":
    unittest.main()
