"""Black-box negative tests: G-4, G-5, G-6, G-7 (M0-09T, Iniya). Contract: M0-09F-GATE-FIX-PLAN.md.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-006
# covers: ENG-BOOT-007
"""
import unittest

from gate_harness import GateCase, MARK, PY_TEST_OK, default_tests_toml, test_entry

DECISIONS_ACCEPTED = '[[decision]]\nid = "D-1"\nstatus = "ACCEPTED"\n'
DECISIONS_PROPOSED = '[[decision]]\nid = "D-1"\nstatus = "PROPOSED"\n'
BOOTSTRAP = '[bootstrap]\nzero_tests_allowed = true\ndecision_ref = "D-1"\n\n'
BAD_TOML = "[[criterion]\nid = \n"


def result_for(p, rid):
    return [r for r in (p.report or {}).get("results", []) if r["id"] == rid]


class TestG4IndexSnapshot(GateCase):
    def test_valid_staged_catalogue_allows_commit(self):
        sb = self.sandbox()
        sb.write("spec/acceptance.toml", sb.read("spec/acceptance.toml") + "\n# harmless comment\n")
        sb.stage("spec/acceptance.toml")
        self.assertAllow(sb.run(["commit"]), not_codes=("V-CAT-001",))

    def test_invalid_staged_catalogue_blocks_even_if_working_copy_valid(self):
        sb = self.sandbox()
        good = sb.read("spec/acceptance.toml")
        sb.write("spec/acceptance.toml", BAD_TOML)
        sb.stage("spec/acceptance.toml")
        sb.write("spec/acceptance.toml", good)  # working copy valid again, index still broken
        self.assertEqual(sb.git("diff", "--name-only").strip(), "spec/acceptance.toml")
        p = sb.run(["commit"])
        self.assertBlock(p, 10, "V-CAT-001")
        self.assertEqual(p.report["decision"], "BLOCK")

    def test_valid_staged_catalogue_allows_even_if_working_copy_invalid(self):
        sb = self.sandbox()
        good = sb.read("spec/acceptance.toml")
        sb.write("spec/acceptance.toml", good + "\n# staged\n")
        sb.stage("spec/acceptance.toml")
        sb.write("spec/acceptance.toml", BAD_TOML)  # unstaged garbage must be ignored in commit mode
        self.assertAllow(sb.run(["commit"]), not_codes=("V-CAT-001",))

    def test_invalid_staged_tests_toml_blocks(self):
        sb = self.sandbox()
        good = sb.read("spec/tests.toml")
        sb.write("spec/tests.toml", BAD_TOML)
        sb.stage("spec/tests.toml")
        sb.write("spec/tests.toml", good)
        self.assertBlock(sb.run(["commit"]), 10, "V-CAT-001")


class TestSnapshotSymlinks(GateCase):
    def test_staged_symlink_inside_repo_is_fine(self):
        sb = self.sandbox()
        import os
        (sb.repo / "docs").mkdir()
        sb.write("docs/real.md", "# real\n")
        os.symlink("real.md", sb.repo / "docs" / "alias.md")
        sb.stage("docs")
        self.assertAllow(sb.run(["commit"]), not_codes=("V-GATE-000",))

    def test_staged_symlink_leaving_the_repo_is_exit_16(self):
        sb = self.sandbox()
        import os
        os.symlink("../../../../etc/passwd", sb.repo / "evil-link")
        sb.stage("evil-link")
        p = sb.run(["commit"])
        self.assertBlock(p, 16, "V-GATE-000")
        self.assertEqual(p.report["decision"], "BLOCK")

    def test_staged_symlink_leaving_via_subdir_is_exit_16(self):
        sb = self.sandbox()
        import os
        (sb.repo / "docs").mkdir()
        os.symlink("../../outside", sb.repo / "docs" / "evil")
        sb.stage("docs")
        self.assertBlock(sb.run(["commit"]), 16, "V-GATE-000")


class TestG5Catalogue(GateCase):
    def test_valid_tests_toml_unit_allows(self):
        self.assertAllow(self.sandbox().run(["unit"]), not_codes=("V-CAT-001", "V-TST-006"))

    def test_corrupt_tests_toml_fails_unit_stage(self):
        sb = self.sandbox(tests_toml=BAD_TOML)
        self.assertBlock(sb.run(["unit"]), 10, "V-CAT-001")

    def test_corrupt_tests_toml_fails_acceptance_stage(self):
        sb = self.sandbox(tests_toml=BAD_TOML)
        self.assertBlock(sb.run(["acceptance", "--ids", "AC-DOC-001"]), 10, "V-CAT-001")

    def test_zero_tests_is_NOT_RUN_exit_14(self):
        sb = self.sandbox(tests_toml="# no tests\n")
        sb.drop_all_test_files()
        p = sb.run(["unit"])
        self.assertBlock(p, 14, "V-TST-006")
        self.assertTrue(any(r["status"] == "NOT_RUN" for r in p.report["results"]), p.report["results"])
        self.assertEqual(p.report["decision"], "BLOCK")

    def test_zero_tests_allowed_only_with_accepted_bootstrap_decision(self):
        sb = self.sandbox(tests_toml=BOOTSTRAP + "# no tests\n")
        sb.write("spec/decisions.toml", DECISIONS_ACCEPTED)
        # N5: the log is read at the base, so the base commit also holds the ACCEPTED row.
        sb.write("project/DECISION_LOG.md", self.LOG_HEAD + "| D-1 | zero tests | ACCEPTED | Human | n/a |\n")
        sb.drop_all_test_files()
        self.assertAllow(sb.run(["unit"]), not_codes=("V-TST-006",))

    def test_zero_tests_bootstrap_with_accepted_toml_but_no_log_at_all_is_blocked(self):
        sb = self.sandbox(tests_toml=BOOTSTRAP + "# no tests\n")
        sb.write("spec/decisions.toml", DECISIONS_ACCEPTED)
        sb.drop_all_test_files()
        self.assertBlock(sb.run(["unit"]), 14, "V-TST-006")

    def test_zero_tests_bootstrap_with_unaccepted_decision_still_blocks(self):
        sb = self.sandbox(tests_toml=BOOTSTRAP + "# no tests\n")
        sb.write("spec/decisions.toml", DECISIONS_PROPOSED)
        sb.drop_all_test_files()
        self.assertBlock(sb.run(["unit"]), 14, "V-TST-006")

    def test_zero_tests_bootstrap_without_decision_file_still_blocks(self):
        sb = self.sandbox(tests_toml=BOOTSTRAP + "# no tests\n")
        sb.drop_all_test_files()
        self.assertBlock(sb.run(["unit"]), 14, "V-TST-006")

    # ---- DECISION_LOG row rule: a decision counts only if ACCEPTED in decisions.toml at the base AND
    # present as an ACCEPTED row in project/DECISION_LOG.md. Observed through the zero-tests bootstrap. ----
    LOG_HEAD = "# Team Decision Log\n\n| ID | Decision | Status | Owner | Evidence / Notes |\n|---|---|---|---|---|\n"

    def _zero_tests_with_log(self, log_text):
        sb = self.sandbox(tests_toml=BOOTSTRAP + "# no tests\n")
        sb.write("spec/decisions.toml", DECISIONS_ACCEPTED)
        if log_text is not None:
            sb.write("project/DECISION_LOG.md", log_text)
        sb.drop_all_test_files()
        return sb

    def test_decision_accepted_in_toml_but_row_missing_from_log_is_not_accepted(self):
        log = self.LOG_HEAD + "| D-2 | other | ACCEPTED | Human | n/a |\n"
        self.assertBlock(self._zero_tests_with_log(log).run(["unit"]), 14, "V-TST-006")

    def test_decision_accepted_in_toml_but_log_row_is_PROPOSED_is_not_accepted(self):
        log = self.LOG_HEAD + "| D-1 | zero tests at bootstrap | PROPOSED | Human | n/a |\n"
        self.assertBlock(self._zero_tests_with_log(log).run(["unit"]), 14, "V-TST-006")

    def test_decision_accepted_in_toml_and_log_row_AWAITING_HUMAN_APPROVAL_is_not_accepted(self):
        log = self.LOG_HEAD + "| D-1 | zero tests at bootstrap | AWAITING HUMAN APPROVAL | Human | n/a |\n"
        self.assertBlock(self._zero_tests_with_log(log).run(["unit"]), 14, "V-TST-006")

    def test_decision_accepted_in_toml_and_accepted_row_in_log_is_accepted(self):
        log = self.LOG_HEAD + "| D-1 | zero tests at bootstrap | ACCEPTED | Human | n/a |\n"
        self.assertAllow(self._zero_tests_with_log(log).run(["unit"]), not_codes=("V-TST-006",))

    def test_decision_accepted_in_log_but_PROPOSED_in_toml_is_not_accepted(self):
        sb = self.sandbox(tests_toml=BOOTSTRAP + "# no tests\n")
        sb.write("spec/decisions.toml", DECISIONS_PROPOSED)
        sb.write("project/DECISION_LOG.md", self.LOG_HEAD + "| D-1 | zero tests | ACCEPTED | Human | n/a |\n")
        sb.drop_all_test_files()
        self.assertBlock(sb.run(["unit"]), 14, "V-TST-006")

    def test_decision_accepted_in_toml_only_at_head_not_at_base_is_not_accepted_even_with_log_row(self):
        sb = self.sandbox(tests_toml=BOOTSTRAP + "# no tests\n", commit=False)
        sb.write("spec/decisions.toml", DECISIONS_PROPOSED)
        sb.write("project/DECISION_LOG.md", self.LOG_HEAD + "| D-1 | zero tests | ACCEPTED | Human | n/a |\n")
        sb.drop_all_test_files()
        base = sb.git("rev-parse", "HEAD").strip()
        sb.write("spec/decisions.toml", DECISIONS_ACCEPTED)  # a change must not accept its own decision
        sb.commit_all("self-accept")
        self.assertBlock(sb.run(["unit", "--base", base]), 14, "V-TST-006")

    def test_unmapped_test_file_is_V_TST_007(self):
        sb = self.sandbox()
        sb.write("Tests/Sample/test_extra.py", PY_TEST_OK)
        sb.commit_all("extra test file")  # the gate lists tracked files only
        self.assertBlock(sb.run(["unit"]), 12, "V-TST-007")

    def test_unmapped_tamil_named_test_file_is_V_TST_007(self):
        sb = self.sandbox()
        sb.write("Tests/Sample/test_ஆவணம்.py", PY_TEST_OK)
        sb.commit_all("extra test file")
        self.assertBlock(sb.run(["unit"]), 12, "V-TST-007")

    def test_mapped_test_file_is_not_V_TST_007(self):
        sb = self.sandbox(tests_toml=default_tests_toml(
            test_entry("T-DOC-3", "Tests/Sample/test_extra.py", ["AC-DOC-001"])))
        sb.write("Tests/Sample/test_extra.py", PY_TEST_OK + f"\n{MARK}AC-DOC-001\n")
        sb.commit_all("extra test file")
        self.assertAllow(sb.run(["unit"]), not_codes=("V-TST-007",))


class TestG5SelftestInCommitAndPr(GateCase):
    FAILING = "import unittest\n\n\nclass T(unittest.TestCase):\n    def test_x(self):\n        self.assertTrue(False)\n"

    def test_commit_runs_selftest_and_passes(self):
        p = self.sandbox().run(["commit"])
        self.assertAllow(p)
        self.assertEqual([r["status"] for r in result_for(p, "selftest")], ["PASS"])

    def test_commit_blocks_when_selftest_fails(self):
        sb = self.sandbox(commit=False)
        sb.write("Tests/Gate/test_trivial.py", self.FAILING + f"\n{MARK}AC-DOC-001\n")
        sb.commit_all()
        p = sb.run(["commit"])
        self.assertNotEqual(p.returncode, 0, p.stderr)
        self.assertEqual(p.report["decision"], "BLOCK")
        self.assertTrue(result_for(p, "selftest"), "commit mode did not run selftest")

    def test_pr_runs_selftest(self):
        p = self.sandbox().run(["pr", "--base", "HEAD"])
        self.assertTrue(result_for(p, "selftest"), "pr mode did not run selftest")

    def test_pr_blocks_when_selftest_fails(self):
        sb = self.sandbox(commit=False)
        sb.write("Tests/Gate/test_trivial.py", self.FAILING + f"\n{MARK}AC-DOC-001\n")
        sb.commit_all()
        p = sb.run(["pr", "--base", "HEAD"])
        self.assertNotEqual(p.returncode, 0)
        self.assertEqual([r["status"] for r in result_for(p, "selftest")], ["FAIL"])


def sleep_source(seconds):
    return f"import time, unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n        time.sleep({seconds})\n"


def barrier_source(me, other):
    """Writes its own marker in TMPDIR, then waits up to 20 s for the other test's marker."""
    return ("import os, tempfile, time, unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n"
            f"        d = tempfile.gettempdir()\n        open(os.path.join(d, 'ship03-{me}'), 'w').close()\n"
            "        end = time.monotonic() + 20\n"
            f"        while not os.path.exists(os.path.join(d, 'ship03-{other}')) and time.monotonic() < end:\n"
            "            time.sleep(0.05)\n"
            f"        self.assertTrue(os.path.exists(os.path.join(d, 'ship03-{other}')))\n")


FAIL_SOURCE = "import time, unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n" \
              "        time.sleep(0.5)\n        self.fail('x')\n"


class TestParallelPythonFiles(GateCase):  # SHIP-03: test files run in parallel; every verdict stays the same
    def _sb(self, files):
        """files: list of (test_id, file name, source, entry extra)."""
        entries = "".join(test_entry(tid, f"Tests/Sample/{name}", ["AC-DOC-001"], extra=extra)
                          for tid, name, _, extra in files)
        sb = self.sandbox(tests_toml=default_tests_toml(entries))
        for _, name, src, _ in files:
            sb.write(f"Tests/Sample/{name}", src + f"\n{MARK}AC-DOC-001\n")
        return sb

    def test_two_files_run_at_the_same_time(self):
        sb = self._sb([("T-P-1", "test_bar_a.py", barrier_source("a", "b"), ""),
                       ("T-P-2", "test_bar_b.py", barrier_source("b", "a"), "")])
        p = sb.run(["unit"], env={"IYAL_GATE_JOBS": "2"})
        self.assertAllow(p)
        self.assertIn("gate-test-workers: 2", p.stderr)

    def _fail_pass(self, jobs):
        sb = self._sb([("T-P-1", "test_fail.py", FAIL_SOURCE, ""), ("T-P-2", "test_ok.py", PY_TEST_OK, "")])
        return sb.run(["unit"], env={"IYAL_GATE_JOBS": jobs})

    def test_failure_blocks_and_results_keep_catalogue_order(self):
        p = self._fail_pass("4")
        self.assertBlock(p, 12, "T-FAIL")
        self.assertEqual([f["ref"] for f in p.report["findings"] if f["code"] == "T-FAIL"], ["T-P-1"])
        units = [(r["id"], r["status"]) for r in p.report["results"] if r["kind"] == "unit"]
        self.assertEqual(units, [("T-DOC-1", "PASS"), ("T-DOC-2", "PASS"), ("T-GATE-1", "PASS"),
                                 ("T-P-1", "FAIL"), ("T-P-2", "PASS")])

    def test_one_worker_gives_the_same_verdict(self):
        one, four = self._fail_pass("1"), self._fail_pass("4")
        self.assertIn("gate-test-workers: 1", one.stderr)
        self.assertEqual(one.returncode, four.returncode)
        self.assertEqual(one.report["decision"], four.report["decision"])
        self.assertEqual([(r["id"], r["status"]) for r in one.report["results"]],
                         [(r["id"], r["status"]) for r in four.report["results"]])
        self.assertEqual(sorted((f["code"], f["ref"]) for f in one.report["findings"]),
                         sorted((f["code"], f["ref"]) for f in four.report["findings"]))

    def test_timeout_still_applies_per_file(self):
        sb = self._sb([("T-P-1", "test_slow.py", sleep_source(6), "timeout_s = 1\n"),
                       ("T-P-2", "test_ok.py", PY_TEST_OK, "")])
        self.assertBlock(sb.run(["unit"], env={"IYAL_GATE_JOBS": "2"}), 12, "V-TST-008")

    def test_invalid_jobs_value_is_ignored(self):
        sb = self._sb([("T-P-1", "test_ok.py", PY_TEST_OK, "")])
        for bad in ("0", "abc", "-3", "65"):
            p = sb.run(["unit"], env={"IYAL_GATE_JOBS": bad})
            self.assertAllow(p)
            self.assertRegex(p.stderr, r"gate-test-workers: [1-9][0-9]*")


class TestG6Runner(GateCase):
    def _with(self, name, source, entry_extra="", test_name="test_present"):
        path = f"Tests/Sample/{name}"
        tt = default_tests_toml(test_entry("T-X-1", path, ["AC-DOC-001"], name=test_name, extra=entry_extra))
        sb = self.sandbox(tests_toml=tt)
        sb.write(path, source + f"\n{MARK}AC-DOC-001\n")
        return sb

    def test_slow_test_within_timeout_passes(self):
        sb = self._with("test_slow_ok.py", sleep_source(0.2), "timeout_s = 5\n")
        self.assertAllow(sb.run(["unit"]), not_codes=("V-TST-008",))

    def test_test_exceeding_timeout_is_V_TST_008(self):
        sb = self._with("test_slow.py", sleep_source(6), "timeout_s = 1\n")
        p = sb.run(["unit"])
        self.assertBlock(p, 12, "V-TST-008")

    def test_catalogued_test_present_in_results_passes(self):
        sb = self._with("test_named.py", PY_TEST_OK, test_name="test_present")
        self.assertAllow(sb.run(["unit"]), not_codes=("V-TST-009",))

    def test_missing_catalogued_test_id_is_V_TST_009(self):
        # the catalogue names a test method that no longer exists in the file
        sb = self._with("test_renamed.py", PY_TEST_OK, test_name="test_deleted_method")
        self.assertBlock(sb.run(["unit"]), 12, "V-TST-009")

    def test_python_expected_failure_is_V_SKP_003(self):
        src = ("import unittest\n\n\nclass T(unittest.TestCase):\n    @unittest.expectedFailure\n"
               "    def test_present(self):\n        self.assertTrue(False)\n")
        sb = self._with("test_xfail.py", src)
        p = sb.run(["unit"])
        self.assertBlock(p, 14, "V-SKP-003")
        self.assertEqual(p.report["decision"], "BLOCK")

    def test_python_plain_skip_is_not_pass(self):
        src = ("import unittest\n\n\nclass T(unittest.TestCase):\n    @unittest.skip('x')\n"
               "    def test_present(self):\n        pass\n")
        sb = self._with("test_skip.py", src)
        p = sb.run(["unit"])
        self.assertEqual(p.returncode, 14, p.stderr)
        self.assertTrue(p.report["skipped"])

    def test_failing_test_is_exit_12(self):
        src = "import unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n        self.fail('x')\n"
        sb = self._with("test_fail.py", src)
        self.assertEqual(sb.run(["unit"]).returncode, 12)


class TestCasesRequired(GateCase):  # round 2 R2-2: every entry lists exact cases
    def _sb(self, source, name="test_present", cases=None, framework="python", kind="unit"):
        path = "Tests/Sample/test_cases.py"
        sb = self.sandbox(tests_toml=default_tests_toml(
            test_entry("T-X-1", path, ["AC-DOC-001"], name=name, cases=cases, framework=framework, kind=kind)))
        sb.write(path, source + f"\n{MARK}AC-DOC-001\n")
        return sb

    def test_python_entry_without_cases_is_V_TST_009(self):
        p = self._sb(PY_TEST_OK, cases=[]).run(["unit"])
        self.assertIn("V-TST-009", p.codes, p.stderr)
        self.assertNotEqual(p.returncode, 0)
        self.assertEqual(p.report["decision"], "BLOCK")

    def test_python_entry_with_cases_passes(self):
        self.assertAllow(self._sb(PY_TEST_OK).run(["unit"]), not_codes=("V-TST-009",))

    def test_gate_selftest_entry_without_cases_is_V_TST_009(self):
        p = self._sb(PY_TEST_OK, cases=[], framework="gate-selftest", kind="selftest").run(["unit"])
        self.assertIn("V-TST-009", p.codes, p.stderr)
        self.assertNotEqual(p.returncode, 0)

    SRC_AB = "import unittest\n\n\nclass T(unittest.TestCase):\n    def test_ab(self):\n        pass\n"
    SRC_A = SRC_AB.replace("test_ab", "test_a")

    def test_test_a_is_not_satisfied_by_test_ab(self):
        p = self._sb(self.SRC_AB, name="test_a").run(["unit"])
        self.assertBlock(p, 12, "V-TST-009")

    def test_test_a_is_satisfied_by_test_a(self):
        self.assertAllow(self._sb(self.SRC_A, name="test_a").run(["unit"]), not_codes=("V-TST-009",))

    def test_class_qualified_case_matches(self):
        sb = self._sb(self.SRC_A, name="T.test_a")
        self.assertAllow(sb.run(["unit"]), not_codes=("V-TST-009",))


class TestNestedTokenReachOnlySelftests(GateCase):
    ABSENT = ("import os, unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n"
              "        self.assertNotIn('IYAL_GATE_NESTED_TOKEN', os.environ)\n"
              "        self.assertFalse([k for k in os.environ if k.startswith('GIT_') or k == 'IYAL_GATE_NESTED'])\n")
    PRESENT = ("import os, unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n"
               "        self.assertIn('IYAL_GATE_NESTED_TOKEN', os.environ)\n")

    def _sb(self, source, framework, kind):
        path = "Tests/Sample/test_env.py"
        sb = self.sandbox(tests_toml=default_tests_toml(
            test_entry("T-X-1", path, ["AC-DOC-001"], framework=framework, kind=kind)))
        sb.write(path, source + f"\n{MARK}AC-DOC-001\n")
        return sb

    def test_plain_python_test_gets_no_gate_or_git_variables(self):
        self.assertAllow(self._sb(self.ABSENT, "python", "unit").run(["unit"]))

    def test_gate_selftest_entry_gets_the_nested_token(self):
        self.assertAllow(self._sb(self.PRESENT, "gate-selftest", "selftest").run(["unit"]))


class TestG7Deferred(GateCase):
    def test_pr_mode_with_deferred_is_V_GATE_008_exit_16(self):
        p = self.sandbox().run(["pr", "--base", "HEAD"])
        self.assertBlock(p, 16, "V-GATE-008")
        self.assertEqual(p.report["decision"], "BLOCK")
        self.assertTrue(p.report["deferred"])

    def test_commit_mode_locally_allows_local_deferred(self):
        p = self.sandbox().run(["commit"])
        self.assertAllow(p, not_codes=("V-GATE-008",))
        self.assertTrue(p.report["deferred"], "linux-portable run must list deferred checks")
        self.assertEqual(p.report["decision"], "ALLOW_LOCAL_DEFERRED")
        self.assertIs(p.report["complete"], False)

    def test_commit_mode_on_github_actions_blocks_deferred(self):
        p = self.sandbox().run(["commit"], env={"GITHUB_ACTIONS": "true"})
        self.assertBlock(p, 16, "V-GATE-008")

    def test_static_mode_locally_is_incomplete_not_complete(self):
        p = self.sandbox().run(["static"])
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIs(p.report["complete"], False)

    def test_nothing_deferred_means_complete_true(self):
        p = self.sandbox().run(["spec"])
        self.assertAllow(p)
        self.assertEqual(p.report["decision"], "ALLOW")
        self.assertIs(p.report["complete"], True)


if __name__ == "__main__":
    unittest.main()
