"""Shared helpers for test_neg_commit and its split parts (no tests here)."""
import unittest

from gate_harness import GateCase, MARK, PY_TEST_OK, default_tests_toml, test_entry

DECISIONS_ACCEPTED = '[[decision]]\nid = "D-1"\nstatus = "ACCEPTED"\n'
DECISIONS_PROPOSED = '[[decision]]\nid = "D-1"\nstatus = "PROPOSED"\n'
BOOTSTRAP = '[bootstrap]\nzero_tests_allowed = true\ndecision_ref = "D-1"\n\n'
BAD_TOML = "[[criterion]\nid = \n"


def result_for(p, rid):
    return [r for r in (p.report or {}).get("results", []) if r["id"] == rid]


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
