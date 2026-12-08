"""Black-box tests for the round 12 fixes of the Xcode checks (GATE-OD-001, re-review of bb5bb60).

R11-1: a list value (also the empty list) for PRODUCT_NAME or TARGET_NAME in a project file is S-XC-000.
R11-2: in an xcconfig, exactly one trailing ';' and the white space before it are removed from a value before every
check, like Xcode's xcconfig parser (swift-build MacroConfigFileParser, parseNonListAssignmentRHS).
Calls the scan functions directly (fast). Nothing is ever run: the gate only reads text.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import unittest

from test_neg_xcode_round4 import app
from test_neg_xcode_round5 import _import
from test_neg_xcode_round6 import cfg_codes, pbx_codes

xc = _import("xcode_checks")

LISTS = ("()", '("")', '(" ")', '("$(X)")', '("$(A)", "")', '("Demo")', '("a", "b")', "( )")


def pbx_raw(*pairs):
    """Codes from a project file whose app target has the given (key, raw pbx value) pairs."""
    return pbx_codes(app(*pairs))[0]


class TestListNameValues(unittest.TestCase):
    def test_every_list_for_a_name_setting_is_S_XC_000(self):
        for key in ("PRODUCT_NAME", "TARGET_NAME", "product_name", "target_name", '"PRODUCT_NAME[sdk=macosx*]"',
                    '"TARGET_NAME[config=Debug]"', '"product_name[arch=*]"'):
            for val in LISTS:
                with self.subTest(key=key, value=val):
                    self.assertIn("S-XC-000", pbx_raw((key, val)))

    def test_the_reviewer_strings(self):
        cases = [
            [("PRODUCT_NAME", "()"), ("EXECUTABLE_NAME", '"$(PRODUCT_NAME)-Xfoo"')],
            [("TARGET_NAME", "()"), ("WRAPPER_NAME", '"$(TARGET_NAME)-Xfoo"')],
            [("PRODUCT_NAME", "()"), ("EXECUTABLE_NAME", '"$(PRODUCT_NAME)"')],
            [("TARGET_NAME", "( )"), ("WRAPPER_NAME", '"$(TARGET_NAME)@opts"')],
            [("PRODUCT_NAME", '("")')], [("PRODUCT_NAME", '("$(X)")')], [("PRODUCT_NAME", '(" ")')],
            [("PRODUCT_NAME", '("$(A)", "")')],
        ]
        for pairs in cases:
            with self.subTest(pairs=pairs):
                self.assertIn("S-XC-000", pbx_raw(*pairs))

    def test_normal_string_names_stay_clean(self):
        for key, val in (("PRODUCT_NAME", '"Demo"'), ("PRODUCT_NAME", '"$(TARGET_NAME)"'),
                         ("TARGET_NAME", '"Demo"'), ("PRODUCT_NAME", '"$(inherited)"')):
            with self.subTest(key=key, value=val):
                self.assertNotIn("S-XC-000", pbx_raw((key, val)))

    def test_a_list_for_other_settings_is_not_newly_blocked(self):
        self.assertNotIn("is a list", " ".join(xc.checked_problems("SWIFT_ACTIVE_COMPILATION_CONDITIONS", ["DEBUG"])))
        self.assertNotIn("is a list", " ".join(xc.checked_problems("PRODUCT_NAME", "Demo")))


def cfg(lines):
    return cfg_codes("".join(l + "\n" for l in lines))[0]


class TestTrailingSemicolon(unittest.TestCase):
    def test_the_reviewer_strings_are_S_XC_000(self):
        user = "EXECUTABLE_NAME = $(PRODUCT_NAME)-Xfoo"
        for line in ("PRODUCT_NAME = ;", "PRODUCT_NAME =;", "PRODUCT_NAME = $(A);", "PRODUCT_NAME = ${A} ;",
                     "PRODUCT_NAME = \t; // c", "PRODUCT_NAME[sdk=*] = ;", "product_name = ;",
                     "PRODUCT_NAME[config=Debug][sdk=*] = $(A) ;"):
            with self.subTest(line=line):
                self.assertIn("S-XC-000", cfg([line, user]))
                self.assertIn("S-XC-000", cfg([line]))

    def test_target_name(self):
        for line in ("TARGET_NAME = ;", "TARGET_NAME[sdk=*] = ;", "target_name = $(A) ;", "TARGET_NAME =\t;"):
            with self.subTest(line=line):
                self.assertIn("S-XC-000", cfg([line, "WRAPPER_NAME = $(TARGET_NAME)-Xfoo"]))
                self.assertIn("S-XC-000", cfg([line]))

    def test_the_trailing_semicolon_is_removed_before_the_value_checks(self):
        self.assertIn("S-XC-000", cfg(["EXECUTABLE_NAME = -Xfoo;"]))
        self.assertIn("S-XC-000", cfg(["OTHER_LDFLAGS = $(A:default=x) ;"]))

    def test_only_one_semicolon_is_removed(self):
        for line in ("PRODUCT_NAME = ;;", "PRODUCT_NAME = x;;", "PRODUCT_NAME = ; ;"):
            with self.subTest(line=line):
                self.assertNotIn("S-XC-000", cfg([line]))

    def test_normal_values_stay_clean(self):
        for line in ("PRODUCT_NAME = Demo;", "PRODUCT_NAME = Demo ;", "PRODUCT_NAME = $(TARGET_NAME);",
                     "TARGET_NAME = Demo;", "PRODUCT_NAME = $(inherited);", "PRODUCT_NAME = Demo"):
            with self.subTest(line=line):
                self.assertNotIn("S-XC-000", cfg([line]))

    def test_the_comment_is_removed_before_the_semicolon(self):
        self.assertIn("S-XC-000", cfg(["PRODUCT_NAME = ; // c"]))
        self.assertNotIn("S-XC-000", cfg(["PRODUCT_NAME = Demo; // c"]))

    def test_approval_digests_do_not_change(self):
        # A watched setting keeps the digest of the original text (value with its trailing ';').
        _, g = cfg_codes("ENABLE_APP_SANDBOX = NO;\n")
        self.assertTrue(any("NO;;" in x.message for x in g))  # same line text as before round 12


if __name__ == "__main__":
    unittest.main()
