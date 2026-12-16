"""M0-18 (Iniya): the fixture corpus is complete, unchanged, and each file really has the properties its
manifest states (line endings, byte order mark, encoding, Tamil and emoji code points, normal form).
The size ladder builds to the recorded hashes, and the link recipe matches the inside-the-folder rule.

These tests check the fixtures, not the app. App tests use the fixtures through the same manifests.
# covers: ENG-BOOT-003
"""
import hashlib
import sys
import tempfile
import unicodedata
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fixture_corpus as fc  # noqa: E402

CATALOG = fc.load_toml(fc.REPO / "spec" / "fixtures.toml")["fixture"]
BY_ID = {f["id"]: f for f in CATALOG}
FAMILIES = sorted(p.parent for p in fc.MARKDOWN.glob("*/manifest.toml"))
BOM = b"\xef\xbb\xbf"


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def eol_kinds(data: bytes) -> set[str]:
    crlf = data.count(b"\r\n")
    kinds = set()
    if crlf:
        kinds.add("crlf")
    if data.count(b"\r") > crlf:
        kinds.add("cr")
    if data.count(b"\n") > crlf:
        kinds.add("lf")
    return kinds


def members():
    for fam_dir in FAMILIES:
        manifest = fc.load_toml(fam_dir / "manifest.toml")
        for item in manifest.get("file", []):
            yield manifest["family"], fam_dir / item["name"], item


class TestCatalogue(unittest.TestCase):
    def test_every_listed_fixture_exists_with_its_hash(self):
        for f in CATALOG:
            with self.subTest(fixture=f["id"]):
                p = fc.REPO / f["path"]
                self.assertTrue(p.is_file(), f["path"])
                self.assertEqual(sha(p.read_bytes()), f["sha256"])
                self.assertEqual(f.get("owner"), "iniya")

    def test_every_file_under_fixtures_is_listed_once(self):
        listed = [f["path"] for f in CATALOG]
        self.assertEqual(len(listed), len(set(listed)))
        self.assertEqual(len(BY_ID), len(CATALOG), "duplicate fixture IDs")
        on_disk = sorted(p.relative_to(fc.REPO).as_posix() for p in fc.FIXTURES.rglob("*")
                         if p.is_file() and "Spec" not in p.relative_to(fc.FIXTURES).parts[:1])
        self.assertEqual(sorted(listed), on_disk)

    def test_family_and_member_ids(self):
        for fam_dir in FAMILIES:
            manifest = fc.load_toml(fam_dir / "manifest.toml")
            fam = manifest["family"]
            self.assertEqual(fam, fam_dir.name)
            self.assertEqual(BY_ID[fam]["path"], (fam_dir / "manifest.toml").relative_to(fc.REPO).as_posix())
            names = [i["name"] for i in manifest.get("file", [])]
            files = sorted(p.name for p in fam_dir.iterdir() if p.name != "manifest.toml")
            self.assertEqual(sorted(names), files, f"{fam}: manifest and folder differ")
            for name in names:
                self.assertEqual(BY_ID[f"{fam}/{name}"]["path"], (fam_dir / name).relative_to(fc.REPO).as_posix())

    def test_requested_kinds_are_present(self):
        # M0-18 scope: Tamil, emoji, BOM, CRLF, mixed endings, unsupported, malformed, not UTF-8, big files, links.
        for fid in ("FX-MD-05/tamil.md", "FX-MD-05/emoji.md", "FX-MD-04/bom-lf.md", "FX-MD-04/crlf.md",
                    "FX-MD-04/mixed-endings.md", "FX-MD-03/unsupported.md", "FX-MD-06/malformed.md",
                    "FX-MD-10/latin1.md", "FX-MD-07", "FX-WS-09"):
            self.assertIn(fid, BY_ID)


class TestFileProperties(unittest.TestCase):
    def test_encoding(self):
        for fam, p, item in members():
            data = p.read_bytes()
            with self.subTest(file=f"{fam}/{p.name}"):
                enc = item["encoding"]
                if enc == "utf-8":
                    self.assertFalse(data.startswith(BOM))
                    data.decode("utf-8")
                elif enc == "utf-8-bom":
                    self.assertTrue(data.startswith(BOM))
                    data.decode("utf-8")
                elif enc == "utf-16le-bom":
                    self.assertTrue(data.startswith(b"\xff\xfe"))
                    data[2:].decode("utf-16-le")
                    with self.assertRaises(UnicodeDecodeError):
                        data.decode("utf-8")
                elif enc == "invalid-utf-8":
                    with self.assertRaises(UnicodeDecodeError):
                        data.decode("utf-8")
                else:
                    self.fail(f"unknown encoding {enc!r}")

    def test_line_endings(self):
        want = {"lf": {"lf"}, "crlf": {"crlf"}, "mixed": {"lf", "crlf", "cr"}, "none": set()}
        for fam, p, item in members():
            data = p.read_bytes()
            if item["encoding"] == "utf-16le-bom":
                data = data[2:].decode("utf-16-le").encode("utf-8")
            with self.subTest(file=f"{fam}/{p.name}"):
                self.assertEqual(eol_kinds(data), want[item["eol"]])
                self.assertEqual(data.endswith((b"\n", b"\r")), item["final_newline"])

    def test_contains_and_code_points(self):
        for fam, p, item in members():
            data = p.read_bytes()
            with self.subTest(file=f"{fam}/{p.name}"):
                for s in item.get("contains", []):
                    self.assertIn(s.encode("utf-8"), data)
                text = data.decode("utf-8") if item.get("sequences") else ""
                for seq in item.get("sequences", []):
                    self.assertIn("".join(map(chr, seq)), text)

    def test_normal_forms(self):
        for fam, p, item in members():
            nf = item.get("normal_form")
            if not nf:
                continue
            text = p.read_bytes().decode("utf-8")
            with self.subTest(file=f"{fam}/{p.name}"):
                self.assertTrue(unicodedata.is_normalized(nf, text))
                twin = item.get("nfd_twin")
                if twin:
                    other = (p.parent / twin).read_bytes()
                    self.assertNotEqual(other, p.read_bytes())
                    self.assertEqual(other.decode("utf-8"), unicodedata.normalize("NFD", text))

    def test_file_names(self):
        names = [p.name for _, p, _ in members()]
        self.assertIn("குறிப்புகள்.md", names)
        self.assertIn("name with spaces #1 %20.md", names)
        for n in names:
            self.assertTrue(unicodedata.is_normalized("NFC", n), n)


class TestSizeLadder(unittest.TestCase):
    def test_ladder_builds_to_recorded_sizes_and_hashes(self):
        manifest = fc.load_toml(fc.LADDER_DIR / "manifest.toml")
        names = [s["name"] for s in manifest["size"]]
        self.assertEqual(names, ["S", "M", "L", "XL"])
        for s in manifest["size"]:
            with self.subTest(size=s["name"]):
                data = fc.build_ladder(s["count"])
                self.assertEqual(len(data), s["bytes"])
                self.assertEqual(data.count(b"\n"), s["lines"])
                self.assertEqual(sha(data), s["sha256"])
                self.assertNotIn(b"{n}", data)

    def test_ladder_is_ordered_and_deterministic(self):
        self.assertEqual(fc.build_ladder(3), fc.build_ladder(3))
        small = fc.build_ladder(2, b"[{n}]")
        self.assertEqual(small, b"[1][2]")


class TestLinkRecipe(unittest.TestCase):
    def setUp(self):
        self.recipe = fc.load_toml(fc.LINKS_RECIPE)
        self.tmp = tempfile.TemporaryDirectory()
        self.paths = fc.build_link_workspace(Path(self.tmp.name), self.recipe)

    def tearDown(self):
        self.tmp.cleanup()

    def test_every_link_matches_the_inside_the_folder_rule(self):
        for link in self.recipe["link"]:
            with self.subTest(check=link["check"]):
                got = fc.classify(self.paths["root"], link["check"])
                want = (link["expect"], link.get("resolves_to") if link["expect"] == "follow" else link["reason"])
                self.assertEqual(got, want)

    def test_recipe_covers_each_kind(self):
        kinds = {(l["expect"], l.get("reason")) for l in self.recipe["link"]}
        for k in [("follow", None), ("refuse", "outside"), ("refuse", "dangling"), ("refuse", "loop")]:
            self.assertIn(k, kinds)
        targets = [l["target"] for l in self.recipe["link"]]
        self.assertTrue(any(t.startswith("{outside}") for t in targets), "absolute outside link")
        self.assertTrue(any("workspace-evil" in t for t in targets), "sibling with the same name prefix")
        self.assertTrue(any(l["check"].startswith(("outside-dir/", "linked-docs/")) for l in self.recipe["link"]),
                        "link to a folder")

    def test_links_are_real_symbolic_links(self):
        for link in self.recipe["link"]:
            p = Path(link["path"].replace("{root}", str(self.paths["root"])))
            self.assertTrue(p.is_symlink(), p)


if __name__ == "__main__":
    unittest.main()
