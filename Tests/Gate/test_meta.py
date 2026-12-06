"""Gate-independent self checks of the test assets (run with the plain stdlib; no gate needed)."""
import subprocess
import sys
import tomllib
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
FIX = REPO / "Tests" / "Fixtures" / "Spec"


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
        self.assertEqual(sum(c["id"].startswith("AC-") for c in d), 92)
        self.assertEqual(sum(c["id"].startswith("ENG-") for c in d), 26)
        self.assertEqual(len({c["id"] for c in d}), 118)


if __name__ == "__main__":
    unittest.main()

# covers: ENG-BOOT-003
