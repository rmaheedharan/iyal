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


# GATE-OD-002 (runner answers R11-1, N12-1, N2, P-1, R8-1). Escapes are built from BS so no literal escape is written.
BS = "\\"


class TestTrimMatchesXcode(unittest.TestCase):
    """R11-1: `Demo;` and `Demo ;` give `Demo`; `Demo;;` gives `Demo;` (Xcode 26.6 on macos-26)."""

    def test_xcc_trim_table(self):
        table = {"Demo;": "Demo", "Demo ;": "Demo", "Demo \t ;": "Demo", "Demo;;": "Demo;", "Demo ;;": "Demo ;",
                 "Demo; ;": "Demo;", "Demo": "Demo", "Demo ; ;": "Demo ;", ";": "", ";;": ";", "": ""}
        for raw, want in table.items():
            with self.subTest(raw=raw):
                self.assertEqual(xc.xcc_trim(raw), want)

    def test_a_second_semicolon_is_not_removed_so_the_value_is_not_the_clean_one(self):
        # Negative tests: `Demo;;` and `Demo ;` must not be treated like the plain value `Demo`.
        self.assertEqual(cfg(["PRODUCT_NAME = Demo"]), set())
        self.assertEqual(cfg(["PRODUCT_NAME = Demo ;"]), set())
        self.assertEqual(cfg(["PRODUCT_NAME = Demo;"]), set())
        self.assertIn("S-XC-001", cfg(["PRODUCT_NAME = Demo;;"]))
        self.assertIn("S-XC-001", cfg(["SDKROOT = macosx;;"]))
        self.assertIn("S-XC-001", cfg(["SWIFT_VERSION = 5.0;;"]))

    def test_an_option_word_behind_two_semicolons_is_still_blocked(self):
        for line in ("EXECUTABLE_NAME = -Xfoo;;", "EXECUTABLE_NAME = $(NOPE)-Xfoo ;;", "EXECUTABLE_NAME = -Xfoo ;"):
            with self.subTest(line=line):
                self.assertIn("S-XC-000", cfg([line]))


class TestTrimmedValueForShapeAndSdk(unittest.TestCase):
    """N12-1 / N2: the allow-list shape and the plain-SDK check read the trimmed value; digests keep the original."""

    def test_a_trailing_semicolon_does_not_make_a_clean_value_a_finding(self):
        for line in ("SDKROOT = macosx;", "SDKROOT = macosx ;", 'SDKROOT = "macosx";', "SDKROOT = macosx26.0;",
                     "PRODUCT_NAME = Demo;", "SWIFT_VERSION = 5.0;", "MARKETING_VERSION = 1.0 ;"):
            with self.subTest(line=line):
                self.assertEqual(cfg([line]), set())

    def test_a_changed_value_with_a_trailing_semicolon_is_judged_like_the_plain_value(self):
        base = "SWIFT_VERSION = 5.0\n"
        self.assertEqual(cfg_codes("SWIFT_VERSION = 6.0;\n", base)[0], set())
        self.assertEqual(cfg_codes("SWIFT_VERSION = 6.0\n", base)[0], set())

    def test_values_that_fail_the_shape_are_still_findings_with_or_without_the_semicolon(self):
        for line in ("SDKROOT = /tmp/sdk;", "SDKROOT = /tmp/sdk", "SDKROOT = macosx;x", "SDKROOT = $(A);"):
            with self.subTest(line=line):
                self.assertIn("S-XC-001", cfg([line]))

    def test_a_dangerous_word_is_found_before_and_after_trimming(self):
        for line in ("SOME_NEW_SETTING_X = -fuse-ld=lld;", "SOME_NEW_SETTING_X = -fuse-ld=lld ;",
                     "SOME_NEW_SETTING_X = -fuse-ld=lld;;"):
            with self.subTest(line=line):
                self.assertIn("S-XC-001", cfg([line]))

    def test_the_digest_keeps_the_original_text(self):
        # SDKROOT = $(A); is a finding; its approval digest comes from the text with the ';' as written.
        _, a = cfg_codes("SDKROOT = $(A);\n")
        _, b = cfg_codes("SDKROOT = $(A)\n")
        self.assertTrue(a and b and all(x.shas for x in a + b))
        self.assertNotEqual({d for x in a for d in x.shas}, {d for x in b for d in x.shas})


class TestPlistEscapesAreErrors(unittest.TestCase):
    """P-1: Apple's reader turns a malformed `\\U` into NUL and drops the backslash of an unknown escape. Every
    plist reader must refuse these (S-XC-000), never decode them."""

    BAD = {"malformed U, no digits": BS + "Uzzzz", "short U, 2 digits": BS + "U00", "short U, 3 digits": BS + "U004",
           "unknown letter": BS + "qq", "octal": BS + "101", "lowercase u": BS + "u0041", "bell": BS + "a",
           "backslash then newline": BS + chr(10), "hex x": BS + "x41"}

    def test_the_project_file_reader_refuses_each_form_in_a_value_and_in_a_key(self):
        for label, esc in self.BAD.items():
            with self.subTest(label=label, where="value"):
                with self.assertRaises(xc.ParseError):
                    xc.parse_pbxproj(app(("PRODUCT_NAME", f'"x{esc}y"')).encode())
                self.assertIn("S-XC-000", pbx_raw(("PRODUCT_NAME", f'"x{esc}y"')))
            with self.subTest(label=label, where="key"):
                self.assertIn("S-XC-000", pbx_raw((f'"A{esc}Z"', '"v"')))

    def test_an_escape_that_decodes_to_nul_is_refused(self):
        for esc in (BS + "U0000", BS + "U0001", BS + "U001b"):
            with self.subTest(esc=esc):
                self.assertIn("S-XC-000", pbx_raw(("PRODUCT_NAME", f'"Demo{esc}"')))

    def test_the_escapes_xcode_writes_are_not_refused(self):
        for esc in (BS + BS, BS + '"', BS + "n", BS + "t", BS + "r", BS + "U0041"):
            with self.subTest(esc=esc):
                self.assertEqual(xc.parse_pbxproj(app(("SOME_NOTE", f'"a{esc}b"')).encode()) is not None, True)
        for esc in (BS + "n", BS + "t", BS + "U0041"):
            with self.subTest(esc=esc, where="scan"):
                self.assertNotIn("S-XC-000", pbx_raw(("SOME_NOTE", f'"a{esc}b"')))

    def test_the_entitlements_reader_refuses_old_style_text_and_NUL(self):
        # An entitlements file is XML or binary. Old-style text with a decoding escape, a NUL character and a
        # character reference to NUL are all unreadable here, so they are S-XC-000 and never a clean read.
        head = b'<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>k</key><string>'
        tail = b"</string></dict></plist>"
        old_style = ('{ "com.apple.security.app-sandbox" = "x' + BS + 'Uzzzz"; }').encode()
        for label, raw in (("old style malformed U", old_style),
                           ("old style unknown escape", ('{ a = "b' + BS + 'qq"; }').encode()),
                           ("raw NUL", head + b"a\x00b" + tail),
                           ("char ref NUL", head + b"a&#0;b" + tail),
                           ("char ref 1", head + b"a&#1;b" + tail),
                           ("bplist garbage", b"bplist00" + b"\x00" * 5)):
            with self.subTest(label=label):
                f = xc.scan_entitlements("App/App.entitlements", raw)
                self.assertEqual([x.code for x in f], ["S-XC-000"], [x.message for x in f])


class TestLeadingOptionBehindEmptyReference(unittest.TestCase):
    """R8-1: Xcode expands an undefined reference to nothing, so `$(NOPE)-Xzz` reaches a tool as `-Xzz`."""

    def test_name_settings_with_a_leading_option_behind_an_empty_reference_are_S_XC_000(self):
        for key in ("EXECUTABLE_NAME", "WRAPPER_NAME", "PRODUCT_NAME", "TARGET_NAME"):
            for val in ("$(NOPE)-Xzz", "${NOPE}-Xzz", "$(NOPE)$(ALSO)-Xzz", "ok $(NOPE)-Xzz"):
                with self.subTest(key=key, value=val):
                    self.assertIn("S-XC-000", cfg([f"{key} = {val}"]))
                    self.assertIn("S-XC-000", pbx_raw((key, f'"{val}"')))

    def test_the_same_text_without_a_leading_dash_stays_clean(self):
        for val in ("$(NOPE)Xzz", "$(NOPE)a-b", "Demo-App"):
            with self.subTest(value=val):
                self.assertNotIn("S-XC-000", cfg([f"EXECUTABLE_NAME = {val}"]))


if __name__ == "__main__":
    unittest.main()
