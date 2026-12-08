"""Black-box tests for the round 11 fix of the Xcode checks (GATE-OD-001, re-review of 7079bce).

R10-1 (Vignesh and Yazhini): the "never empty" allowance for $(PRODUCT_NAME) and $(TARGET_NAME) in name settings
could be bypassed. Now only a top-level literal reference counts, and a PRODUCT_NAME / TARGET_NAME setting that could
be empty, and an empty or blank target name, are S-XC-000.
Calls the scan functions directly (fast). Nothing is ever run: the gate only reads text.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import unittest

from test_neg_xcode_round4 import app
from test_neg_xcode_round5 import _import
from test_neg_xcode_round6 import cfg_codes, pbx_codes, text_of
from test_neg_xcode_round9 import renamed

xc = _import("xcode_checks")


def both(pairs):
    """(codes from a project file with the settings, codes from an xcconfig with the lines); pairs of (key, value)."""
    p, _ = pbx_codes(app(*[(k, f'"{v}"') for k, v in pairs]))
    q, _ = cfg_codes("".join(f"{k} = {v}\n" for k, v in pairs))
    return p, q


class TestNeverEmptyPremise(unittest.TestCase):
    """R10-1(a): a PRODUCT_NAME / TARGET_NAME that could be empty is S-XC-000, with or without a user."""

    def test_a_product_name_that_could_be_empty_is_S_XC_000_with_a_user(self):
        for val in ("", " ", "$(X)", "${X}", "$(target_name)", "$(A)", "${A}", "$(EMPTY)", "$(A)$(B)"):
            with self.subTest(value=val):
                p, q = both([("PRODUCT_NAME", val), ("EXECUTABLE_NAME", "$(PRODUCT_NAME)-Xfoo")])
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)

    def test_a_target_name_that_could_be_empty_is_S_XC_000_with_a_user(self):
        for val in ("", " ", "$(X)", "${X}", "$(A)", "$(PRODUCT_NAME)"):
            for user in ("EXECUTABLE_NAME", "WRAPPER_NAME"):
                with self.subTest(value=val, user=user):
                    p, q = both([("TARGET_NAME", val), (user, "${TARGET_NAME}-Xfoo")])
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_alone_and_with_lower_case_or_condition_keys(self):
        for key in ("PRODUCT_NAME", "TARGET_NAME", "product_name", "target_name", "PRODUCT_NAME[sdk=macosx*]",
                    "TARGET_NAME[config=Debug]"):
            for val in ("", " ", "$(X)", "${X}"):
                with self.subTest(key=key, value=val):
                    p, q = both([(key, val)])
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_names_that_cannot_be_empty_stay_clean(self):
        for key, val in (("PRODUCT_NAME", "$(TARGET_NAME)"), ("PRODUCT_NAME", "${TARGET_NAME}"),
                         ("PRODUCT_NAME", "$(inherited)"), ("PRODUCT_NAME", "Demo"), ("TARGET_NAME", "$(inherited)"),
                         ("TARGET_NAME", "Demo"), ("PRODUCT_NAME", "$(TARGET_NAME)-x")):
            with self.subTest(key=key, value=val):
                p, q = both([(key, val)])
                self.assertNotIn("S-XC-000", p, text_of(pbx_codes(app((key, f'"{val}"')))[1]))
                self.assertNotIn("S-XC-000", q)


class TestTargetNameEmpty(unittest.TestCase):
    def test_an_empty_or_blank_target_name_is_S_XC_000_on_every_run(self):
        for field in ("name", "productName"):
            for val in ('""', '" "', '"   "'):
                with self.subTest(field=field, value=val):
                    head = renamed(app(), val, field)
                    self.assertIn("S-XC-000", pbx_codes(head, head)[0])
                    self.assertIn("S-XC-000", pbx_codes(head)[0])


class TestTopLevelOnly(unittest.TestCase):
    """R10-1(b): nested or built names are never never-empty; only the literal top-level reference is."""

    NESTED = ("$(PRODUCT_NAME$(A))-Xfoo", "${PRODUCT_NAME${A}}-Xfoo", "$(PRODUCT_$(Y)NAME)-Xfoo",
              "$(PRODUCT_NAME$(Y))-Xfoo", "$($(PRODUCT_NAME))-Xfoo", "$(PRODUCT_NAME:lower)-Xfoo",
              "$(PRODUCT_NAME )-Xfoo", "$(product_name)-Xfoo", "$(A)$(PRODUCT_NAME_X)-Xfoo")

    def test_the_helper(self):
        for v in self.NESTED:
            with self.subTest(value=v):
                self.assertTrue(xc.name_value_danger(v), v)
        self.assertTrue(xc.name_value_danger("$(PRODUCT_NAME$(A))-Xfoo"))
        for ok in ("$(PRODUCT_NAME)-helper", "$(PRODUCT_NAME).app", "lib$(PRODUCT_NAME).dylib",
                   "$(PRODUCT_NAME)$(EXECUTABLE_SUFFIX)", "${TARGET_NAME}-helper", "$(TARGET_NAME)$(X)"):
            with self.subTest(value=ok):
                self.assertEqual(xc.name_value_danger(ok), [])
        # a TARGET_NAME value built from references is never trusted
        self.assertTrue(xc.name_value_danger("$(PRODUCT_NAME)-Xfoo", "TARGET_NAME"))
        self.assertEqual(xc.name_value_danger("$(PRODUCT_NAME)-Xfoo", "EXECUTABLE_NAME"), [])

    def test_nested_forms_are_S_XC_000_on_name_settings_in_both_file_types(self):
        for key in ("EXECUTABLE_NAME", "PROJECT_NAME", "WRAPPER_NAME"):
            for val in self.NESTED:
                with self.subTest(key=key, value=val):
                    p, q = both([(key, val)])
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_target_name_built_from_product_name_is_S_XC_000(self):
        for val in ("$(PRODUCT_NAME)-Xfoo", "${TARGET_NAME}-Xfoo", "$(PRODUCT_NAME)$(X)-Xfoo",
                    "$(X)$(PRODUCT_NAME)-Xfoo", "$(PRODUCT_$(Y)NAME)-Xfoo", "$(PRODUCT_NAME$(Y))-Xfoo"):
            with self.subTest(value=val):
                p, q = both([("TARGET_NAME", val)])
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)

    def test_built_name_through_a_second_setting_is_S_XC_000(self):
        p, _ = pbx_codes(app(("PRODUCT_NAME_X", '"$(Y)"'), ("Z", "_X"), ("EXECUTABLE_NAME", '"$(PRODUCT_NAME$(Z))-Xfoo"')))
        self.assertIn("S-XC-000", p)

    def test_normal_values_stay_clean(self):
        for key in ("EXECUTABLE_NAME", "WRAPPER_NAME", "FULL_PRODUCT_NAME", "PROJECT_NAME"):
            for val in ("$(PRODUCT_NAME)-helper", "$(PRODUCT_NAME).app", "lib$(PRODUCT_NAME).dylib",
                        "$(PRODUCT_NAME)$(EXECUTABLE_SUFFIX)"):
                with self.subTest(key=key, value=val):
                    p, q = both([(key, val)])
                    self.assertNotIn("S-XC-000", p)
                    self.assertNotIn("S-XC-000", q)
        p, q = both([("PRODUCT_NAME", "$(TARGET_NAME)")])
        self.assertNotIn("S-XC-000", p | q)


if __name__ == "__main__":
    unittest.main()
