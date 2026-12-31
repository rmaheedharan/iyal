"""Test blocks may live in spec/tests.d/*.toml next to spec/tests.toml (task GATE-TESTSD-1, Karthik).

# covers: ENG-BOOT-004

A PR adds its `[[test]]` blocks as its own file in spec/tests.d, so two PRs no longer edit the same end of
spec/tests.toml. The gate reads all files as one list: duplicate test IDs are still found, and the base
compare (load_catalog_at_ref) sees blocks from both places, so a removed block is found in either place.
"""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from gate_harness import GATE_ROOT

sys.path.insert(0, str(GATE_ROOT / "tooling" / "spec"))
import catalog  # noqa: E402
import gate  # noqa: E402
import validate  # noqa: E402


def block(tid):
    return f'[[test]]\ntest_id = "{tid}"\nname = "{tid}"\npath = "x"\ncovers = ["AC-DOC-001"]\n\n'


def make_repo(base_tests, parts):
    d = Path(tempfile.mkdtemp())
    (d / "spec" / "tests.d").mkdir(parents=True)
    for n in ("requirements.toml", "acceptance.toml"):
        (d / "spec" / n).write_text("# none\n")
    (d / "spec" / "tests.toml").write_text(base_tests)
    for name, text in parts.items():
        (d / "spec" / "tests.d" / name).write_text(text)
    return d


def commit(d):
    for args in (["init", "-q"], ["add", "-A"],
                 ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "-m", "x"]):
        subprocess.run(["git", "-C", str(d), *args], check=True, capture_output=True)


class TestTestsD(unittest.TestCase):
    def test_blocks_from_both_places_are_one_list(self):
        d = make_repo(block("T-A"), {"b.toml": block("T-B"), "a.toml": block("T-C")})
        ids = [t["test_id"] for t in catalog.load_catalog(d).tests]
        self.assertEqual(ids, ["T-A", "T-C", "T-B"])

    def test_a_duplicate_id_across_the_two_places_is_found(self):
        d = make_repo(block("T-A"), {"a.toml": block("T-A")})
        cat = catalog.load_catalog(d)
        self.assertEqual([t["test_id"] for t in cat.tests], ["T-A", "T-A"])
        ids = [t["test_id"] for t in cat.tests]
        self.assertTrue(len(ids) != len(set(ids)))

    def test_a_part_file_may_hold_only_test_tables(self):
        d = make_repo(block("T-A"), {"a.toml": "[bootstrap]\nx = 1\n"})
        with self.assertRaises(catalog.CatalogError):
            catalog.load_catalog(d)

    def test_a_broken_part_file_is_a_catalog_error(self):
        d = make_repo(block("T-A"), {"a.toml": "[[test]\n"})
        with self.assertRaises(catalog.CatalogError):
            catalog.load_catalog(d)

    def test_other_files_in_the_folder_are_not_read(self):
        d = make_repo(block("T-A"), {"notes.txt": block("T-X")})
        self.assertEqual([t["test_id"] for t in catalog.load_catalog(d).tests], ["T-A"])

    def test_the_base_compare_sees_blocks_in_both_places(self):
        d = make_repo(block("T-A"), {"a.toml": block("T-B")})
        commit(d)
        base = catalog.load_catalog_at_ref(d, "HEAD", gate.Git(d))
        self.assertEqual([t["test_id"] for t in base.tests], ["T-A", "T-B"])

    def test_the_listing_finds_the_part_files_at_a_ref_and_in_the_index(self):
        d = make_repo(block("T-A"), {"a.toml": block("T-B")})
        commit(d)
        git = gate.Git(d)
        want = [("100644", "spec/tests.d/a.toml")]
        self.assertEqual(git.list_entries("HEAD", "spec/tests.d"), want)
        self.assertEqual(git.list_entries(":0", "spec/tests.d"), want)

    def test_a_failing_listing_is_an_error_not_an_empty_list(self):
        d = make_repo(block("T-A"), {})
        commit(d)
        with self.assertRaises(gate.EnvMissing):
            gate.Git(d).list_entries("no-such-ref", "spec/tests.d")

    def test_a_broken_part_file_at_the_base_fails_closed(self):
        d = make_repo(block("T-A"), {"a.toml": "[[test]\n"})
        commit(d)
        with self.assertRaises(catalog.CatalogError):
            catalog.load_catalog_at_ref(d, "HEAD", gate.Git(d))

    def test_a_linked_part_file_is_refused_in_the_working_tree(self):
        d = make_repo(block("T-A"), {})
        (d / "elsewhere.toml").write_text(block("T-X"))
        (d / "spec" / "tests.d" / "a.toml").symlink_to(d / "elsewhere.toml")
        with self.assertRaises(catalog.CatalogError):
            catalog.load_catalog(d)

    def test_a_linked_part_file_is_refused_at_the_base(self):
        d = make_repo(block("T-A"), {})
        (d / "elsewhere.toml").write_text(block("T-X"))
        (d / "spec" / "tests.d" / "a.toml").symlink_to(d / "elsewhere.toml")
        commit(d)
        with self.assertRaises(catalog.CatalogError):
            catalog.load_catalog_at_ref(d, "HEAD", gate.Git(d))

    def test_the_real_catalogue_still_loads(self):
        cat = catalog.load_catalog(GATE_ROOT)
        ids = [t["test_id"] for t in cat.tests]
        self.assertEqual(len(ids), len(set(ids)))
        self.assertIn("GATE-TESTSD-001", ids)


if __name__ == "__main__":
    unittest.main()
