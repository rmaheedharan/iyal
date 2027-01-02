"""Black-box negative tests: G-4, G-5, G-6, G-7 (M0-09T, Iniya). Contract: M0-09F-GATE-FIX-PLAN.md.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-006
# covers: ENG-BOOT-007
"""

import unittest  # noqa: F401
from neg_commit_common import *  # noqa: F401,F403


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


if __name__ == "__main__":
    unittest.main()
