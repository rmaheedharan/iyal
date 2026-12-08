"""Black-box tests for the round 10 fixes of the Xcode checks (GATE-OD-001, re-review of bbb1c2a).

Groups: a name setting whose value starts with a variable reference that could expand to nothing, line and paragraph
separators in target names, and a project whose `targets` is not a list or whose root object is not a project.
Calls the scan functions directly (fast). Nothing is ever run: the gate only reads text.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import unittest

from test_neg_xcode_inputs import swap
from test_neg_xcode_round4 import app
from test_neg_xcode_round5 import _import
from test_neg_xcode_round6 import both_codes, pbx_codes, text_of
from test_neg_xcode_round9 import renamed

xc = _import("xcode_checks")
NAMES = ("TARGET_NAME", "EXECUTABLE_NAME", "WRAPPER_NAME", "FULL_PRODUCT_NAME", "EXECUTABLE_PREFIX",
         "EXECUTABLE_SUFFIX", "WRAPPER_EXTENSION", "PROJECT_NAME")


class TestLeadingReference(unittest.TestCase):
    """R9-1 (Vignesh and Yazhini): a reference that is empty can leave a leading '-' or '@'."""

    HOSTILE = ("$(X)-Xfoo", "${X}-Xfoo", "$(X)$(Y)-Xfoo", "$(X) $(Y)-Xfoo", "$(A)-Xfrontend",
               "${A}-load-plugin-executable", "$(A)$(B)-Xfoo", "X $(A)-Xfoo", "$(A)@Config/opts")
    CLEAN = ("$(PRODUCT_NAME).$(X).app", "$(PRODUCT_NAME)-helper", "${TARGET_NAME}-helper", "$(A)$(B)",
             "$(PRODUCT_NAME).app", "$(A)x-y")

    def test_a_hostile_value_is_S_XC_000_in_both_file_types_for_all_settings(self):
        for key in NAMES:
            for val in self.HOSTILE:
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_lower_case_and_condition_keys_too(self):
        for key in ("target_name", "TARGET_NAME[sdk=macosx*]"):
            p, q = both_codes(key, "$(X)-Xfoo")
            self.assertIn("S-XC-000", p, key)
            self.assertIn("S-XC-000", q, key)

    def test_a_leading_never_empty_reference_stays_clean(self):
        for key in NAMES:
            for val in self.CLEAN:
                # Round 11: a TARGET_NAME value built from references can be empty, so it is S-XC-000 (round 11 tests)
                if key == "TARGET_NAME" and val in ("$(PRODUCT_NAME)-helper", "${TARGET_NAME}-helper", "$(A)$(B)"):
                    continue
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertNotIn("S-XC-000", p, text_of(pbx_codes(app((key, f'"{val}"')))[1]))
                    self.assertNotIn("S-XC-000", q)

    def test_the_helper(self):
        self.assertTrue(xc.name_value_danger("$(X)-Xfoo"))
        self.assertTrue(xc.name_value_danger("$(A)$(PRODUCT_NAME)x $(B)-y"))
        self.assertEqual(xc.name_value_danger("$(PRODUCT_NAME)-helper"), [])
        self.assertEqual(xc.name_value_danger("$(PRODUCT_NAME).$(X).app"), [])


class TestSeparatorsInTargetNames(unittest.TestCase):
    """R9-2 (Vignesh) and R9-4b (Yazhini): U+2028 and U+2029 in a target name are S-XC-000 on every run."""

    def test_a_line_or_paragraph_separator_is_S_XC_000_even_when_unchanged(self):
        for field in ("name", "productName"):
            for esc in ("\\U2028", "\\U2029", "\\U0085"):
                with self.subTest(field=field, esc=esc):
                    head = renamed(app(), f'"App{esc}x"', field)
                    self.assertIn("S-XC-000", pbx_codes(head, head)[0])
                    self.assertIn("S-XC-000", pbx_codes(head)[0])

    def test_with_a_dash_after_it(self):
        head = renamed(app(), '"App\\U2028-x"')
        self.assertIn("S-XC-000", pbx_codes(head, head)[0])

    def test_the_helper_and_a_plain_name(self):
        self.assertTrue(xc.target_name_danger("App x"))
        self.assertTrue(xc.target_name_danger("App x"))
        self.assertIsNone(xc.target_name_danger("My App"))

    def test_a_name_setting_with_a_separator_is_S_XC_000(self):
        for key in ("TARGET_NAME", "PRODUCT_NAME"):
            c, found = pbx_codes(app((key, '"App\\U2028x"')))
            self.assertIn("S-XC-000", c, key)


class TestRootAndTargetsShape(unittest.TestCase):
    """Yazhini R9-2: `targets` that is not a list, and a root object that is not a project, are S-XC-000."""

    TL = "\t\t\ttargets = (\n\t\t\t\tB0000000000000000000F001,\n\t\t\t\tB0000000000000000000F002,\n\t\t\t);\n"

    def test_a_normal_file_has_no_such_finding(self):
        self.assertEqual(pbx_codes(app(), app())[0], set())

    def test_targets_that_is_a_string_is_S_XC_000(self):
        hostile = swap(app(), "\t\t\tname = App;\n", '\t\t\tname = "@Config/opts";\n')
        head = swap(hostile, self.TL, "\t\t\ttargets = B0000000000000000000F001;\n")
        head = swap(head, "isa = PBXNativeTarget;", "isa = PBXNativeTargetX;")
        c, found = pbx_codes(head, head)
        self.assertIn("S-XC-000", c, text_of(found))
        self.assertTrue(any("not a list" in f.message for f in found), text_of(found))
        quiet = swap(app(), self.TL, "\t\t\ttargets = B0000000000000000000F001;\n")
        self.assertIn("S-XC-000", pbx_codes(quiet, quiet)[0])

    def test_a_root_object_that_is_not_a_project_is_S_XC_000(self):
        head = swap(app(), "isa = PBXProject;", "isa = PBXProjectX;")
        c, found = pbx_codes(head, head)
        self.assertIn("S-XC-000", c, text_of(found))
        self.assertTrue(any("rootObject" in f.message for f in found), text_of(found))
        hostile = swap(head, "isa = PBXNativeTarget;", "isa = PBXNativeTargetX;")
        hostile = swap(hostile, "\t\t\tname = App;\n", '\t\t\tname = "@Config/opts";\n')
        self.assertIn("S-XC-000", pbx_codes(hostile, hostile)[0])

    def test_a_root_object_that_points_to_another_kind_or_nothing_is_S_XC_000(self):
        for new in ("B0000000000000000000F001", "B0000000000000000000ZZZZ"):
            head = swap(app(), "rootObject = B0000000000000000000E001", f"rootObject = {new}")
            self.assertIn("S-XC-000", pbx_codes(head, head)[0], new)


if __name__ == "__main__":
    unittest.main()
