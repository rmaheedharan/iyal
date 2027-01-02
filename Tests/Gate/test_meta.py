"""Gate-independent self checks of the test assets (run with the plain stdlib; no gate needed)."""
import subprocess
import sys
import tomllib
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
FIX = REPO / "Tests" / "Fixtures" / "Spec"


def discovered_cases(module_name):
    import importlib
    mod = importlib.import_module(module_name)
    out = []

    def walk(s):
        for t in s:
            if isinstance(t, unittest.TestSuite):
                walk(t)
            else:
                out.append(t.id().split(".", 1)[1])
    walk(unittest.TestLoader().loadTestsFromModule(mod))
    return sorted(out)


class TestCataloguedCasesAreComplete(unittest.TestCase):
    """Every GATE-* entry in spec/tests.toml lists exactly the tests its file defines (R2-2)."""

    def test_cases_match_discovery(self):
        # The merged catalogue: spec/tests.toml plus spec/tests.d/*.toml.
        sys.path.insert(0, str(REPO / "tooling" / "spec"))
        import catalog
        entries = [t for t in catalog.load_catalog(REPO).tests if t["path"].startswith("Tests/Gate/")]
        self.assertEqual(len(entries), 34)  # +1: GATE-TESTSD-001 (spec/tests.d); +1: GATE-SHORTCUTS-001 (MENU-AUDIT-1); +7: split parts of the three slow suites (GATE-SPLIT-001)
        for t in entries:
            with self.subTest(test=t["test_id"]):
                self.assertEqual(sorted(t.get("cases", [])), discovered_cases(Path(t["path"]).stem))

    def test_a_part_file_entry_that_misses_a_case_fails_the_check(self):
        sys.path.insert(0, str(REPO / "tooling" / "spec"))
        import catalog
        entry = next(t for t in catalog.load_catalog(REPO).tests if t["test_id"] == "GATE-TESTSD-001")
        short = dict(entry, cases=entry["cases"][:-1])
        self.assertNotEqual(sorted(short["cases"]), discovered_cases(Path(short["path"]).stem))
        self.assertEqual(sorted(entry["cases"]), discovered_cases(Path(entry["path"]).stem))


class TestAssets(unittest.TestCase):
    def test_every_bad_fixture_has_expected_toml(self):
        for d in FIX.glob("bad-*"):
            if not (d / "expected.toml").exists():
                continue
            e = tomllib.loads((d / "expected.toml").read_text())
            self.assertEqual("bad-" + e["code"], d.name)
            self.assertIn(e["exit_code"], (10, 14, 15, 16))

    def test_good_fixture_hashes_verify(self):
        r = subprocess.run([sys.executable, str(REPO / "tooling/spec/hash_acceptance.py"), "check", "--catalogue",
                            str(FIX / "good/tree/spec/acceptance.toml"), "--root", str(FIX / "good/tree")],
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_real_catalogue_hashes_verify(self):
        r = subprocess.run([sys.executable, str(REPO / "tooling/spec/hash_acceptance.py"), "check"], cwd=REPO,
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_real_catalogue_counts(self):
        d = tomllib.loads((REPO / "spec/acceptance.toml").read_text())["criterion"]
        self.assertEqual(sum(c["id"].startswith("AC-") for c in d), 99)
        self.assertEqual(sum(c["id"].startswith("ENG-") for c in d), 26)
        self.assertEqual(len({c["id"] for c in d}), 125)


if __name__ == "__main__":
    unittest.main()

# covers: ENG-BOOT-003
