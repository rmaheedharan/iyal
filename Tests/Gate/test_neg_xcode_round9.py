"""Black-box tests for the round 9 fixes of the Xcode checks (GATE-OD-001, re-review of c5bda6b).

Groups: the length limit of a value and of a target name, a shape miss that is approved once (whole gate, two
commits), object kinds that must be readable (`isa`), bare $NAME in enum settings, the name settings (TARGET_NAME and
others) that get the target-name danger rule, data literals, and control, line and paragraph separator characters.

Most cases call the scan functions directly (fast). Hostile inputs are built at runtime from small pieces. Nothing is
ever run: the gate only reads text. unittest is the canonical runner (`python3 -B -m unittest discover -s Tests/Gate`).
Names are neutral: `Config/opts` stands for any path. Exact strings of the private reviews are kept out of this file
where they are only hostile spellings of the same classes.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import unittest

from test_neg_xcode import PBX, XcodeCase, approval_entry, pbx
from test_neg_xcode_inputs import insert_objects, swap
from test_neg_xcode_round4 import app
from test_neg_xcode_round5 import _import
from test_neg_xcode_round6 import both_codes, cfg_codes, pbx_codes, text_of

xc = _import("xcode_checks")
LIMIT = 1024
CFG_ISA = "isa = XCBuildConfiguration;"
HOSTILE_LD = ("OTHER_LDFLAGS", '"@Config/opts"')
SC = " "


def renamed(text, new, field="name", old="App"):
    return swap(text, f"\t\t\t{field} = {old};\n", f"\t\t\t{field} = {new};\n")


# ---------------------------------------------------------------------------------------------------------
class TestLengthLimit(unittest.TestCase):
    """Item 1 (Iniya): MAX_SHAPE_LEN is 1024 for a single-value setting and for a target name."""

    def test_a_single_value_setting_of_1024_is_clean_and_1025_is_S_XC_001(self):
        for key in ("PRODUCT_NAME", "PRODUCT_MODULE_NAME"):
            p, q = both_codes(key, "a" * LIMIT)
            self.assertEqual((p, q), (set(), set()), key)
            p, q = both_codes(key, "a" * (LIMIT + 1))
            self.assertEqual((p, q), ({"S-XC-001"}, {"S-XC-001"}), key)

    def test_a_target_name_at_the_limit_matches_the_shape_and_one_over_does_not(self):
        base = app()
        for field in ("name", "productName"):
            at = [f for f in pbx_codes(renamed(base, "a" * LIMIT, field), base)[1] if "target name" in f.message]
            over = [f for f in pbx_codes(renamed(base, "a" * (LIMIT + 1), field), base)[1] if "target name" in f.message]
            self.assertEqual((len(at), len(over)), (1, 1), field)
            self.assertNotIn("does not match", at[0].message, field)
            self.assertIn("does not match", over[0].message, field)
            self.assertEqual(pbx_codes(renamed(base, "a" * (LIMIT + 1), field), base)[0], {"S-XC-001"}, field)

    def test_a_long_name_is_S_XC_001_with_no_base_and_the_helpers_agree(self):
        self.assertTrue(xc.target_name_ok("a" * LIMIT))
        self.assertFalse(xc.target_name_ok("a" * (LIMIT + 1)))
        self.assertIsNone(xc.target_name_danger("a" * (LIMIT + 1)))  # long alone is not a danger


# ---------------------------------------------------------------------------------------------------------
class TestShapeMissIsApprovedOnce(XcodeCase):
    """Item 2: a target name that only misses the shape is a change finding once; a later commit is not blocked."""

    MISS = '"My App [Beta]"'

    def digest(self, base, head):
        found = [f for f in pbx_codes(head, base)[1] if "target name" in f.message]
        self.assertEqual(len(found), 1)
        return found[0].shas[0]

    def test_unchanged_miss_is_not_reported_again_but_a_change_or_a_new_target_is(self):
        base = renamed(app(), self.MISS)
        self.assertEqual(pbx_codes(base, base)[0], set())
        c, found = pbx_codes(renamed(app(), '"My App [Gamma]"'), base)  # changed
        self.assertEqual(c, {"S-XC-001"}, text_of(found))
        c, found = pbx_codes(base, "// !$*UTF8*$!\n{\n\tobjects = {\n\t};\n\trootObject = X;\n}\n")  # new
        self.assertIn("S-XC-001", c)
        self.assertTrue(any("does not match" in f.message for f in found))

    def test_a_danger_stays_S_XC_000_on_every_run(self):
        for bad in ('"@Config/opts"', '"-Xfrontend"'):
            head = renamed(app(), bad)
            self.assertIn("S-XC-000", pbx_codes(head, head)[0], bad)

    def test_the_whole_gate_with_an_approval_across_two_commits(self):
        sb, base = self.project()
        head = renamed(pbx(), self.MISS)
        sha = self.digest(pbx(), head)
        sb.write(PBX, head)
        sb.write("spec/approvals.toml", approval_entry("S-XC-001", PBX, sha))
        c1 = sb.commit_all("rename")
        p = sb.run(["static", "--base", base])
        self.assertAllow(p, not_codes=("S-XC-001",))
        sb.write("README.md", "notes\n")
        c2 = sb.commit_all("unrelated")
        self.assertAllow(sb.run(["static", "--base", c1]), not_codes=("S-XC-001", "S-XC-000"))
        sb.write("README.md", "more notes\n")
        sb.commit_all("unrelated 2")
        self.assertAllow(sb.run(["static", "--base", c2]), not_codes=("S-XC-001", "S-XC-000"))
        # Without the approval the first commit is blocked (the control).
        sb2, base2 = self.project()
        sb2.write(PBX, head)
        sb2.commit_all("rename")
        self.assertXC(sb2.run(["static", "--base", base2]), "S-XC-001")


# ---------------------------------------------------------------------------------------------------------
class TestObjectKinds(unittest.TestCase):
    """Item 3: every object has a string isa, and the ids the gate follows lead to the right kinds."""

    def check(self, head, label):
        c, found = pbx_codes(head)
        self.assertIn("S-XC-000", c, f"{label}: {text_of(found)}")

    def test_a_configuration_with_an_odd_isa_is_S_XC_000(self):
        base = app(HOSTILE_LD)
        self.assertIn("S-XC-000", pbx_codes(base)[0])  # the control: the normal file is already S-XC-000
        quiet = app()
        for new in ("isa = ( XCBuildConfiguration );", "", "isa = XCBuildConfiguratio;", 'isa = "XCBuildConfiguration ";'):
            for label, text in (("hostile", app(HOSTILE_LD)), ("quiet", quiet)):
                head = text.replace(CFG_ISA, new)
                self.assertNotEqual(head, text)
                with self.subTest(isa=new, text=label):
                    self.check(head, new)

    def test_a_target_with_an_odd_or_missing_isa_is_S_XC_000(self):
        for new in ("isa = ( PBXNativeTarget );", "", "isa = PBXNativeTargets;"):
            head = renamed(app(), '"@Config/opts"').replace("isa = PBXNativeTarget;", new)
            with self.subTest(isa=new):
                self.check(head, new)
        head = renamed(app(), "App2").replace("isa = PBXNativeTarget;", "isa = ( PBXNativeTarget );")
        self.check(head, "quiet rename")

    def test_a_project_target_id_that_is_not_a_target_is_S_XC_000(self):
        head = swap(app(), "\t\t\t\tB0000000000000000000F002,\n\t\t\t);\n\t\t};\n\t};\n\trootObject",
                    "\t\t\t\tB0000000000000000000L002,\n\t\t\t);\n\t\t};\n\t};\n\trootObject")
        self.check(head, "targets id is a configuration list")
        head = swap(app(), "\t\t\t\tB0000000000000000000F002,\n\t\t\t);\n\t\t};\n\t};\n\trootObject",
                    "\t\t\t\tB0000000000000000000ZZZZ,\n\t\t\t);\n\t\t};\n\t};\n\trootObject")
        self.check(head, "targets id is missing")

    def test_a_configuration_list_id_that_is_not_a_configuration_is_S_XC_000(self):
        head = swap(app(), "\t\t\t\tB0000000000000000000C201,\n", "\t\t\t\tB0000000000000000000F002,\n")
        self.check(head, "configuration id is a target")
        head = swap(app(), "\t\t\t\tB0000000000000000000C201,\n", "\t\t\t\tB0000000000000000000ZZZZ,\n")
        self.check(head, "configuration id is missing")

    def test_an_object_that_holds_build_settings_but_is_not_a_configuration_is_S_XC_000(self):
        extra = ("\t\tB0000000000000000000G001 = {\n\t\t\tisa = PBXGroup;\n\t\t\tbuildSettings = {\n"
                 "\t\t\t\tOTHER_LDFLAGS = \"@Config/opts\";\n\t\t\t};\n\t\t};\n")
        self.check(insert_objects(app(), extra), "group with buildSettings")
        self.check(swap(app(), "\t\t\tbuildPhases = (\n", "\t\t\tbuildSettings = {\n\t\t\t};\n\t\t\tbuildPhases = (\n"),
                   "target with buildSettings")

    def test_a_normal_file_has_no_such_finding(self):
        self.assertEqual(pbx_codes(app(), app())[0], set())


# ---------------------------------------------------------------------------------------------------------
class TestBareEnumReference(unittest.TestCase):
    """Item 4: a bare $NAME in an enum setting is S-XC-000, like $(NAME)."""

    def test_bare_references_are_S_XC_000_in_both_file_types(self):
        for key in ("SWIFT_OPTIMIZATION_LEVEL", "SWIFT_COMPILATION_MODE", "ENABLE_TESTABILITY", "DEBUG_INFORMATION_FORMAT"):
            for val in ("$X", "$$", "$A_B"):
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_inherited_and_a_plain_value_stay_clean(self):
        p, q = both_codes("SWIFT_OPTIMIZATION_LEVEL", "$(inherited)")
        self.assertEqual((p, q), (set(), set()))
        p, q = both_codes("SWIFT_OPTIMIZATION_LEVEL", "-Onone")
        self.assertEqual((p, q), (set(), set()))


# ---------------------------------------------------------------------------------------------------------
class TestNameSettings(unittest.TestCase):
    """Item 5: the target-name danger rule applies to the built-in name settings when they are set."""

    NAMES = ("TARGET_NAME", "EXECUTABLE_NAME", "WRAPPER_NAME", "FULL_PRODUCT_NAME", "EXECUTABLE_PREFIX",
             "EXECUTABLE_SUFFIX", "WRAPPER_EXTENSION", "PROJECT_NAME")
    HOSTILE = ("-Xfrontend", "-load-plugin-executable", "a -x", "@Config/opts", "a@b", "../x", "a/b", "a..b", "a`b", "a'b")

    def test_a_dangerous_value_is_S_XC_000_in_both_file_types(self):
        for key in self.NAMES:
            for val in self.HOSTILE:
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_a_double_quote_and_a_backslash_are_S_XC_000(self):
        for key in self.NAMES:
            c, found = pbx_codes(app((key, '"a\\"b"')))
            self.assertIn("S-XC-000", c, key)
            c, found = pbx_codes(app((key, '"a\\\\b"')))
            self.assertIn("S-XC-000", c, key)

    def test_a_control_character_is_S_XC_000(self):
        for key in self.NAMES:
            c, found = pbx_codes(app((key, '"a\\U0001b"')))
            self.assertIn("S-XC-000", c, key)

    def test_a_plain_value_and_references_are_not_S_XC_000(self):
        for key, val in (("TARGET_NAME", "Demo"), ("EXECUTABLE_NAME", "$(PRODUCT_NAME)"),
                         ("WRAPPER_NAME", "$(PRODUCT_NAME).app"), ("EXECUTABLE_SUFFIX", ".x"),
                         ("WRAPPER_EXTENSION", "app"), ("EXECUTABLE_PREFIX", "lib"), ("FULL_PRODUCT_NAME", "My App.app")):
            with self.subTest(key=key, value=val):
                p, q = both_codes(key, val)
                self.assertNotIn("S-XC-000", p, text_of(pbx_codes(app((key, f'"{val}"')))[1]))
                self.assertNotIn("S-XC-000", q)

    def test_the_helper(self):
        self.assertEqual(xc.name_value_danger("$(PRODUCT_NAME).app"), [])
        self.assertTrue(xc.name_value_danger("-x"))
        self.assertTrue(xc.name_value_danger("$(A)/x"))


# ---------------------------------------------------------------------------------------------------------
class TestDataLiteralAndSeparators(unittest.TestCase):
    """Items 6 and 7."""

    def test_a_hex_data_literal_in_a_project_value_is_S_XC_000(self):
        for key, val in (("PRODUCT_NAME", "<2d58>"), ("OTHER_LDFLAGS", "<2d4240>"), ("SWIFT_OPTIMIZATION_LEVEL", "<2d4f>"),
                         ("FOO_BAR", "<4061>"), ("FOO_BAR", "<>")):
            with self.subTest(key=key, value=val):
                c, found = pbx_codes(app((key, val)))
                self.assertIn("S-XC-000", c, text_of(found))
        c, found = pbx_codes(renamed(app(), "<6162>"))
        self.assertIn("S-XC-000", c, text_of(found))
        c, found = pbx_codes(app(("FOO_BAR", "(a, <6162>, )")))
        self.assertIn("S-XC-000", c, text_of(found))

    def test_a_quoted_string_that_looks_like_data_is_plain_text(self):
        c, found = pbx_codes(app(("PRODUCT_NAME", '"<x>"')))
        self.assertNotIn("S-XC-000", c, text_of(found))

    def test_every_control_line_or_paragraph_separator_in_a_decoded_value_is_S_XC_000(self):
        for esc in ("\\U2028", "\\U2029", "\\U009b", "\\U0085", "\\U0080", "\\U009f", "\\U0001", "\\U007f"):
            for key in ("FOO_BAR", "PRODUCT_NAME", "OTHER_LDFLAGS"):
                with self.subTest(esc=esc, key=key):
                    c, found = pbx_codes(app((key, f'"a{esc}x"')))
                    self.assertIn("S-XC-000", c, text_of(found))

    def test_the_same_characters_in_an_xcconfig_value_are_S_XC_000(self):
        for ch in ("\u009b", "\u0080", "\u009f"):  # U+0085, U+2028 and U+2029 are rejected earlier, by the reader
            c, found = cfg_codes(f"FOO_BAR = a{ch}x\n")
            self.assertIn("S-XC-000", c, repr(ch))

    def test_an_ordinary_value_is_not_affected(self):
        c, found = pbx_codes(app(("FOO_BAR", '"a b\\tc"')))
        self.assertNotIn("S-XC-000", c, text_of(found))
        self.assertEqual(pbx_codes(app(), app())[0], set())

    def test_helper(self):
        self.assertTrue(xc.has_odd_char("a" + SC))
        self.assertTrue(xc.has_odd_char("a\u009bb"))
        self.assertFalse(xc.has_odd_char("a\tb\nc\r"))


if __name__ == "__main__":
    unittest.main()
