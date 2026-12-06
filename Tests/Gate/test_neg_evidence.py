"""Tests that a failing test is named in the gate's evidence (GATE-OD-001 follow-up, Karthik item 2).

The failing test names come from the structured runner results, not from the cut-off log tail. They are
redacted, capped, and also present for the self-test stage and for a missing catalogued case.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import json
import sys
import unittest

from gate_harness import GATE_ROOT, MARK, GateCase, default_tests_toml, fake_github_token, test_entry

sys.path.insert(0, str(GATE_ROOT / "tooling" / "spec"))
import gate  # noqa: E402  (the gate under test)

LONG_FAIL = ("import unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n"
             "        self.fail('x' * 5000)\n")
PATH = "Tests/Sample/test_long.py"


class TestFailingNamesFormat(unittest.TestCase):
    def test_failing_tests_are_listed_sorted_before_the_log_tail(self):
        out = gate.failure_evidence("LOG TAIL", [("b", "fail"), ("a", "fail"), ("c", "pass")])
        self.assertEqual(out, ["failing tests (2): a, b", "LOG TAIL"])

    def test_known_issue_tests_get_their_own_line(self):
        out = gate.failing_names_evidence([("a", "fail"), ("k", "known_issue")])
        self.assertEqual(out, ["failing tests (1): a", "known-issue tests (1): k"])

    def test_no_failing_tests_gives_no_names_line(self):
        self.assertEqual(gate.failing_names_evidence([("a", "pass")]), [])
        self.assertEqual(gate.failing_names_evidence([]), [])
        self.assertEqual(gate.failing_names_evidence(None), [])
        self.assertEqual(gate.failure_evidence("TAIL", [("a", "pass")]), ["TAIL"])

    def test_hundred_failing_names_are_capped_at_forty_with_a_count(self):
        outcomes = [(f"t{i:03d}", "fail") for i in range(100)]
        (line,) = gate.failing_names_evidence(outcomes)
        self.assertTrue(line.startswith("failing tests (100): t000, t001"), line[:60])
        self.assertIn("t039", line)
        self.assertNotIn("t040", line)
        self.assertTrue(line.endswith("... and 60 more"), line[-40:])
        self.assertLessEqual(len(line), 1500 + len(" ...(truncated)"))

    def test_very_long_names_are_truncated(self):
        (line,) = gate.failing_names_evidence([("n" * 400 + str(i), "fail") for i in range(10)])
        self.assertLessEqual(len(line), 1500 + len(" ...(truncated)"))
        self.assertTrue(line.endswith("...(truncated)"), line[-30:])

    def test_a_secret_in_a_test_name_is_redacted(self):
        token = fake_github_token()
        (line,) = gate.failing_names_evidence([(f"test_{token}", "fail")])
        self.assertNotIn(token, line)
        self.assertNotIn(token[:20], line)
        self.assertIn("REDACTED", line)

    def test_tests_that_raised_an_error_are_named_like_failed_ones(self):
        # The Python runner reports an exception as "error", an unexpected pass as "unexpected_success".
        out = gate.failing_names_evidence([("a", "error"), ("b", "unexpected_success"), ("c", "fail")])
        self.assertEqual(len(out), 1, out)
        for name in ("a", "b", "c"):
            self.assertIn(name, out[0])

    def test_python_expected_failure_is_named_as_a_known_issue(self):
        out = gate.failing_names_evidence([("x", "expected_failure")])
        self.assertEqual(len(out), 1, out)
        self.assertIn("x", out[0])


class TestFailingNamesEndToEnd(GateCase):
    def _unit(self, src, name="test_present", extra="", cases=None):
        sb = self.sandbox(tests_toml=default_tests_toml(test_entry("T-X-1", PATH, ["AC-DOC-001"], name=name,
                                                                    extra=extra, cases=cases)))
        sb.write(PATH, src + f"\n{MARK}AC-DOC-001\n")
        return sb, sb.run(["unit"])

    def _result(self, p, rid):
        return next(r for r in p.report["results"] if r["id"] == rid)

    def test_name_survives_a_log_tail_that_no_longer_contains_it(self):
        _, p = self._unit(LONG_FAIL)
        self.assertEqual(p.returncode, 12, p.stderr)
        ev = self._result(p, "T-X-1")["evidence"]
        self.assertTrue(ev[0].startswith("failing tests (1): "), ev)
        self.assertIn("test_present", ev[0])
        self.assertNotIn("test_present", ev[-1])  # the 400 character tail holds only the long message

    def test_a_test_that_raises_is_named_in_the_evidence(self):
        src = ("import unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n"
               "        raise RuntimeError('x' * 5000)\n")
        _, p = self._unit(src)
        self.assertEqual(p.returncode, 12, p.stderr)
        self.assertIn("test_present", self._result(p, "T-X-1")["evidence"][0])

    def test_a_catalogued_case_missing_from_the_results_still_names_the_failing_test(self):
        _, p = self._unit(LONG_FAIL, cases=["test_present", "test_never_defined"])
        self.assertNotEqual(p.returncode, 0)
        self.assertIn("V-TST-009", p.codes)
        ev = self._result(p, "T-X-1")["evidence"]
        self.assertTrue(ev[0].startswith("failing tests (1): "), ev)

    def test_timeout_has_only_the_log_tail_and_does_not_crash(self):
        src = ("import time\nimport unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n"
               "        time.sleep(30)\n")
        _, p = self._unit(src, extra="timeout_s = 2\n")
        self.assertNotEqual(p.returncode, 0)
        self.assertIn("V-TST-008", p.codes, p.stderr)
        ev = self._result(p, "T-X-1")["evidence"]
        self.assertFalse(any(str(e).startswith("failing tests") for e in ev), ev)

    def test_selftest_failure_evidence_starts_with_the_names_line(self):
        sb = self.sandbox(commit=False)
        sb.write("Tests/Gate/test_trivial.py", LONG_FAIL.replace("test_present", "test_trivially_broken") +
                 f"\n{MARK}AC-DOC-001\n")
        sb.commit_all("broken self-test")
        p = sb.run(["selftest"])
        self.assertNotEqual(p.returncode, 0, p.stderr)
        ev = self._result(p, "selftest")["evidence"]
        self.assertTrue(ev[0].startswith("failing tests (1): "), ev)
        self.assertIn("test_trivially_broken", ev[0])
        json.dumps(ev)


if __name__ == "__main__":
    unittest.main()
