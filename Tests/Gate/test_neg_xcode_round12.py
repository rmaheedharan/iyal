"""Black-box tests for the round 12 fixes of the Xcode checks (GATE-OD-001, re-review of bb5bb60).

R11-1: a list value (also the empty list) for PRODUCT_NAME or TARGET_NAME in a project file is S-XC-000.
R11-2: in an xcconfig, exactly one trailing ';' and the white space before it are removed from a value before every
check, like Xcode's xcconfig parser (swift-build MacroConfigFileParser, parseNonListAssignmentRHS).
Calls the scan functions directly (fast). Nothing is ever run: the gate only reads text.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import plistlib
import re
import struct
import unittest

import hashlib

from test_neg_xcode import ENT, GOOD_ENT, PBX, XcodeCase, approval_entry, entitlements
from test_neg_xcode_round3 import CFG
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


def _bplist(key_refs, objs):
    """Hand-made binary plist: object 0 is a dictionary; `objs` are the other objects (str or bool), numbered from
    1. `key_refs` is a list of (key object number, value object number) pairs, so a key object can be used twice."""
    def enc(o):
        if o is True:
            return b"\x09"
        if o is False:
            return b"\x08"
        b = o.encode("ascii")
        return bytes([0x50 | len(b)]) + b if len(b) < 15 else b"\x5f\x10" + bytes([len(b)]) + b
    n = len(key_refs)
    top = bytes([0xD0 | n]) + bytes(k for k, _ in key_refs) + bytes(v for _, v in key_refs)
    body, offsets = b"bplist00", []
    for blob in [top] + [enc(o) for o in objs]:
        offsets.append(len(body))
        body += blob
    table_at = len(body)
    body += bytes(offsets)
    return body + b"\x00" * 6 + struct.pack(">BBQQQ", 1, 1, len(offsets), 0, table_at)


class TestBinaryEntitlementsAreRefused(unittest.TestCase):
    """GATE-OD-002 OD2-1: Xcode writes XML, so a binary entitlements file is S-XC-000, whatever it holds."""
    NAME = "test.example.entitlement-one"

    def _codes(self, raw):
        return [x.code for x in xc.scan_entitlements("App/App.entitlements", raw)]

    def test_hand_made_files_are_valid_binary_plists_and_are_refused(self):
        cases = {
            "one key true": _bplist([(1, 2)], [self.NAME, True]),
            "one key false": _bplist([(1, 2)], [self.NAME, False]),
            "same key twice, true then false": _bplist([(1, 2), (1, 3)], [self.NAME, True, False]),
            "same key twice, false then true": _bplist([(1, 2), (1, 3)], [self.NAME, False, True]),
            "key with a NUL": _bplist([(1, 2)], [self.NAME + "\x00", True]),
            "key with a trailing space": _bplist([(1, 2)], [self.NAME + " ", True]),
        }
        for label, raw in cases.items():
            with self.subTest(label):
                self.assertIsInstance(plistlib.loads(raw), dict)  # the bytes are a real binary plist
                self.assertEqual(self._codes(raw), ["S-XC-000"])
                self.assertEqual(self._codes(b"\n  " + raw), ["S-XC-000"])  # also with leading white space

    def test_the_refusal_is_the_only_finding_even_for_a_weakening_key(self):
        raw = _bplist([(1, 2)], ["com.apple.security.get-task-allow", True])
        self.assertEqual(self._codes(raw), ["S-XC-000"])

    def test_an_xml_file_with_the_same_content_is_still_read(self):
        xml = plistlib.dumps({self.NAME: True}, fmt=plistlib.FMT_XML)
        self.assertEqual(self._codes(xml), [])


# GATE-OD-002 round 2.
NBSP, IDEO = "\u00a0", "\u3000"


class TestUnicodeSpaceBeforeSemicolon(unittest.TestCase):
    def test_a_unicode_space_at_the_end_of_a_value_is_S_XC_000(self):
        for line in (f"SDKROOT = macosx{NBSP};", f"PRODUCT_NAME = Demo{IDEO};", f"SWIFT_VERSION = 5.0{NBSP}",
                     f"PRODUCT_NAME = Demo{NBSP} ;", f"PRODUCT_NAME = Demo{chr(0x2003)};"):
            with self.subTest(line=line):
                self.assertIn("S-XC-000", cfg([line]))

    def test_the_trim_removes_only_space_and_tab(self):
        self.assertEqual(xc.xcc_trim("a \t;"), "a")
        self.assertEqual(xc.xcc_trim(f"a{NBSP};"), f"a{NBSP}")
        self.assertEqual(xc.xcc_trim(f"a{IDEO};"), f"a{IDEO}")

    def test_a_unicode_space_inside_a_value_is_not_blocked_by_this_rule(self):
        self.assertNotIn("S-XC-000", cfg([f"SOME_NOTE = a{NBSP}b"]))


# GATE-OD-003 (N2-1 / R2-1): outside a value only space and tab are white space.
class TestUnicodeSpaceOutsideValue(unittest.TestCase):
    ZS = (NBSP, IDEO, chr(0x2003), chr(0x1680), chr(0x202F))

    def test_the_three_reviewer_forms_are_S_XC_000(self):
        for line in (f"SDKROOT = {NBSP}macosx", f"PRODUCT_NAME{NBSP}= Demo", f"{NBSP}SDKROOT = macosx"):
            with self.subTest(line=line):
                self.assertEqual(cfg([line]), {"S-XC-000"})

    def test_every_position_and_space_kind_is_S_XC_000(self):
        for sp in (NBSP, IDEO, chr(0x2003), chr(0x1680), chr(0x202F), chr(0x205F)):
            for line in (f"{sp}SDKROOT = macosx", f"SDKROOT{sp}= macosx", f"SDKROOT ={sp}macosx",
                         f"SDKROOT[sdk=*]{sp}= macosx", f"SDKROOT{sp}[sdk=*] = macosx", f"SDKROOT = macosx{sp}"):
                with self.subTest(line=line):
                    self.assertIn("S-XC-000", cfg([line]))

    def test_a_line_of_only_a_unicode_space_and_an_indented_directive_are_S_XC_000(self):
        self.assertIn("S-XC-000", cfg([NBSP]))
        self.assertIn("S-XC-000", cfg([f"{NBSP}#include \"a.xcconfig\""]))

    def test_space_and_tab_still_work_in_every_position(self):
        for line in ("SDKROOT = macosx", " \tSDKROOT \t= \tmacosx", "SDKROOT[sdk=*] \t= macosx", "SDKROOT = macosx \t"):
            with self.subTest(line=line):
                self.assertNotIn("S-XC-000", cfg([line]))

    def test_the_regex_does_not_match_a_unicode_space_outside_a_value(self):
        for line in (f"{NBSP}A = b", f"A{NBSP}= b", f"A ={NBSP}b", f"A[x]{NBSP}= b"):
            with self.subTest(line=line):
                self.assertIsNone(xc._XCC_SETTING.match(line))
        self.assertIsNotNone(xc._XCC_SETTING.match(f"A = b{NBSP}c"))


# GATE-OD-003: the in-process Xcode check that the Xcode test helpers use for BLOCKED results must give what the full
# gate (`quality-gate static --base BASE`, a real subprocess) gives.
class TestFastPathMatchesFullGate(XcodeCase):
    XC = ("S-XC-000", "S-XC-001", "S-XC-002", "S-XC-003", "S-XC-004")

    def _both(self, path, text):
        sb, base = self.project()
        sb.write(path, text)
        sb.commit_all("change")
        fast = sb.run_static_xcode_fast(base, force=True)
        full = sb.run(["static", "--base", base])
        return fast, full

    def _lines(self, p):
        return sorted(l for l in p.stderr.splitlines() if l.startswith(self.XC) or l.startswith("  approval line"))

    def test_blocked_results_are_the_same_as_the_full_gate(self):
        for label, path, text in (
                ("flag setting in a project file", PBX, app(("OTHER_LDFLAGS", '"-O"'))),
                ("response file in a project file", PBX, app(("OTHER_LDFLAGS", '"-Wl,@Config/x.rsp"'))),
                ("flag in an xcconfig", CFG, "OTHER_CFLAGS = -O\n"),
                ("hardened runtime off in an xcconfig", CFG, "ENABLE_HARDENED_RUNTIME = NO\n"),
                ("unparsable xcconfig line", CFG, f"{NBSP}SDKROOT = macosx\n"),
                ("sandbox off in an xcconfig", CFG, "ENABLE_APP_SANDBOX = NO\n")):
            with self.subTest(case=label):
                fast, full = self._both(path, text)
                self.assertIsNotNone(fast, "the in-process check must report this blocked case")
                self.assertEqual(fast.returncode, full.returncode, full.stderr)
                self.assertEqual(full.returncode, 11)
                self.assertEqual({c for c in fast.codes if c in self.XC}, {c for c in full.codes if c in self.XC})
                self.assertEqual(self._lines(fast), self._lines(full))
                self.assertTrue(re.search(r"^S-XC-\d{3}: ", fast.stderr, re.M))

    def test_a_partly_approved_change_gives_the_same_result(self):
        # one finding is approved (entitlement, owner approval + accepted decision D-96 at the base), one is not
        task = "com.apple.security.get-task-allow"
        sha = hashlib.sha256(f"{task} = true;".encode()).hexdigest()
        sb, base = self.project()
        sb.write("spec/approvals.toml", approval_entry("S-XC-004", ENT, sha))
        sb.write(ENT, entitlements(**{**GOOD_ENT, task: True}))
        sb.write(CFG, "OTHER_CFLAGS = -O\n")
        sb.commit_all("change")
        fast = sb.run_static_xcode_fast(base, force=True)
        full = sb.run(["static", "--base", base])
        self.assertIsNotNone(fast)
        self.assertEqual(fast.returncode, full.returncode)
        self.assertEqual({c for c in fast.codes if c.startswith("S-XC-")}, {c for c in full.codes if c.startswith("S-XC-")})
        self.assertIn("S-XC-001", fast.codes)
        self.assertNotIn("S-XC-004", fast.codes)
        self.assertEqual(self._lines(fast), self._lines(full))

    def test_assert_parity_raises_when_the_fast_and_full_results_differ(self):
        import subprocess
        import gate_harness

        def result(code, rc, codes, stderr):
            p = subprocess.CompletedProcess([], rc, "", stderr)
            p.codes = set(codes)
            return p

        sb = self.sandbox()
        same = "S-XC-001: x\n"
        before = dict(gate_harness.PARITY)
        try:
            sb.assert_parity(result(0, 11, {"S-XC-001"}, same), result(0, 11, {"S-XC-001"}, same))  # equal: no error
            for label, full in (("exit code", result(0, 16, {"S-XC-001"}, same)),
                                ("code set", result(0, 11, {"S-XC-001", "S-XC-003"}, same)),
                                ("stderr lines", result(0, 11, {"S-XC-001"}, "S-XC-001: y\n")),
                                ("V-GATE code", result(0, 11, {"S-XC-001", "V-GATE-009"}, same))):
                with self.subTest(difference=label):
                    with self.assertRaises(AssertionError):
                        sb.assert_parity(result(0, 11, {"S-XC-001"}, same), full)
        finally:
            gate_harness.PARITY.update(before)  # these deliberate mismatches are not evidence

    def test_a_clean_change_is_not_answered_in_process(self):
        sb, base = self.project()
        sb.write("README.md", "x\n")
        sb.commit_all("change")
        self.assertIsNone(sb.run_static_xcode_fast(base))  # the caller runs the full gate, which ALLOWs
        self.assertAllow(sb.run(["static", "--base", base]))


# GATE-OD-003 round 2: directive lines and conditions use space and tab only.
NAME_A, NAME_B = "a.xcconfig", "b.xcconfig"


def _inc(name, sp=" ", tail=""):
    return f'#include{sp}"{name}"{tail}\n'


class TestDirectiveWhiteSpace(unittest.TestCase):
    def _codes(self, head, base):
        return cfg_codes(head, base)[0]

    def test_a_unicode_space_after_include_is_S_XC_000(self):
        self.assertIn("S-XC-000", self._codes(_inc(NAME_A, NBSP), _inc(NAME_A)))
        self.assertIn("S-XC-000", self._codes(_inc(NAME_A, IDEO), _inc(NAME_A)))
        self.assertNotIn("S-XC-000", self._codes(_inc(NAME_A, " \t"), _inc(NAME_A)))

    def test_text_or_a_unicode_space_after_the_closing_quote_is_S_XC_000(self):
        self.assertIn("S-XC-000", self._codes(_inc(NAME_A, tail=NBSP), _inc(NAME_A)))
        self.assertIn("S-XC-000", self._codes(_inc(NAME_A, tail=" x"), _inc(NAME_A)))
        self.assertNotIn("S-XC-000", self._codes(_inc(NAME_A, tail=" \t"), _inc(NAME_A)))

    def test_a_unicode_space_before_the_hash_or_around_include_is_S_XC_000(self):
        self.assertIn("S-XC-000", self._codes(f'{NBSP}#include "{NAME_A}"\n', _inc(NAME_A)))
        self.assertIn("S-XC-000", self._codes(f'#{NBSP}include "{NAME_A}"\n', _inc(NAME_A)))

    def test_another_space_character_inside_the_quotes_is_another_file(self):
        for base_name, head_name in (("a b.xcconfig", f"a{NBSP}b.xcconfig"), ("a b.xcconfig", "a  b.xcconfig"),
                                     ("a b.xcconfig", "a\tb.xcconfig"), ("a.xcconfig", " a.xcconfig")):
            with self.subTest(base=base_name, head=head_name):
                self.assertEqual(self._codes(_inc(head_name), _inc(base_name)), {"S-XC-003"})

    def test_the_same_directive_with_other_runs_of_space_outside_the_quotes_is_unchanged(self):
        self.assertEqual(self._codes(f'  #include \t "{NAME_A}"  \n', _inc(NAME_A)), set())

    def test_an_unparsable_directive_says_so(self):
        _, found = cfg_codes(_inc(NAME_A, NBSP))
        self.assertTrue(any("directive line cannot be parsed" in f.message for f in found), [f.message for f in found])

    def test_the_sequence_key_keeps_the_quoted_name_as_written(self):
        self.assertEqual(xc._xcc_directive_key(f'#include  "a{NBSP}  b.xcconfig"'), f'#include "a{NBSP}  b.xcconfig"')
        self.assertNotEqual(xc._xcc_directive_key('#include "a b.xcconfig"'), xc._xcc_directive_key('#include "a  b.xcconfig"'))

    def test_the_full_scan_of_a_redirected_include_is_a_finding(self):
        app_path, hard = "App/App.xcconfig", "App/Hard Base.xcconfig"
        for new_name in ("Hard  Base.xcconfig", f"Hard{NBSP}Base.xcconfig"):
            with self.subTest(head_include=new_name):
                base = {app_path: _inc("Hard Base.xcconfig").encode(), hard: b"ENABLE_HARDENED_RUNTIME = YES\n"}
                head = {app_path: _inc(new_name).encode(), hard: b"ENABLE_HARDENED_RUNTIME = YES\n",
                        f"App/{new_name}": b""}
                found = xc.scan(head, base, all_paths=sorted(head))
                changes = [f for f in found if f.file == app_path]
                self.assertTrue(changes, [(f.code, f.file) for f in found])
                self.assertTrue({f.code for f in changes} <= {"S-XC-003", "S-XC-000"}, [f.code for f in changes])


class TestConditionWhiteSpace(unittest.TestCase):
    def test_a_unicode_space_inside_a_condition_is_S_XC_000(self):
        for line in (f"SDKROOT[{NBSP}sdk=*] = macosx", f"SDKROOT[sdk=macosx*{NBSP}] = macosx",
                     f"SDKROOT[sdk=*][{IDEO}arch=arm64] = macosx", f"OTHER_CFLAGS[sdk=*{NBSP}] = -O"):
            with self.subTest(line=line):
                self.assertIn("S-XC-000", cfg([line]))

    def test_space_and_tab_inside_a_condition_are_still_read(self):
        for line in ("SDKROOT[ sdk=* ] = macosx", "SDKROOT[sdk=*] \t[arch=arm64] = macosx"):
            with self.subTest(line=line):
                self.assertNotIn("S-XC-000", cfg([line]))


class TestChangeSetKeepsOriginalText(unittest.TestCase):
    def test_the_change_finding_and_digest_hold_the_value_as_written(self):
        # Base `X_UNKNOWN = a`, head `X_UNKNOWN = a;`: a change finding, whose text shows the line with its own `;`.
        _, f1 = cfg_codes("X_UNKNOWN = a;\n", "X_UNKNOWN = a\n")
        _, f2 = cfg_codes("X_UNKNOWN = a\n", "X_UNKNOWN = a\n")
        _, f3 = cfg_codes("X_UNKNOWN = a;\n", "X_UNKNOWN = a;\n")
        self.assertTrue(f1 and not f2 and not f3)
        self.assertTrue(any("X_UNKNOWN = a;;" in x.message for x in f1), [x.message for x in f1])
        digests = {d for x in f1 for d in x.shas}
        _, f4 = cfg_codes("X_UNKNOWN = a;;\n", "X_UNKNOWN = a\n")
        self.assertTrue(digests and digests.isdisjoint({d for x in f4 for d in x.shas}))


class TestNameSettingsAllReaders(unittest.TestCase):
    def test_the_dash_and_no_dash_cases_for_every_name_setting_and_reader(self):
        for key in ("EXECUTABLE_NAME", "WRAPPER_NAME", "PRODUCT_NAME", "TARGET_NAME"):
            for val, blocked in (("$(NOPE)-Xzz", True), ("${NOPE}-Xzz", True), ("$(NOPE)Xzz", False)):
                for reader, codes in (("xcconfig", cfg([f"{key} = {val}"])), ("project", pbx_raw((key, f'"{val}"')))):
                    with self.subTest(key=key, value=val, reader=reader):
                        self.assertEqual("S-XC-000" in codes, blocked, codes)


class TestProjectFileSurrogateEscapes(unittest.TestCase):
    def test_surrogate_escapes_never_pass_clean_and_never_crash(self):
        for label, esc in (("lone high", BS + "UD800"), ("lone low", BS + "UDC00"),
                           ("pair", BS + "UD83D" + BS + "UDE00")):
            for where, pairs in (("value", (("PRODUCT_NAME", f'"x{esc}y"'),)), ("key", ((f'"A{esc}Z"', '"v"'),))):
                with self.subTest(label=label, where=where):
                    codes = pbx_raw(*pairs)
                    self.assertTrue({"S-XC-000", "S-XC-001"} & codes, codes)


if __name__ == "__main__":
    unittest.main()
