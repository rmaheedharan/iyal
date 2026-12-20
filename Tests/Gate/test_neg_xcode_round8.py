"""Black-box tests for the round 8 fixes of the Xcode checks (GATE-OD-001, re-review of 6141c2e).

Groups: target names and product names (a hostile or changed name, the name variables in other settings), the
reference syntax (a body is NAME or NAME:op; closers match; depth and count limits; run time), hardening (bundle id
parts, single-value names, enum names with references, control characters), a hidden dangerous word with no `@` and
no slash, and the real project with renamed targets.

Most cases call the scan functions directly (fast). Hostile inputs are built at runtime from small pieces. Nothing is
ever run: the gate only reads text. unittest is the canonical runner (`python3 -B -m unittest discover -s Tests/Gate`).
Names are neutral: `Config/opts` and `/tmp/out` stand for any path.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import random
import sys
import time
import unicodedata
import unittest

from test_neg_xcode import PBX, pbx
from test_neg_xcode_inputs import swap
from test_neg_xcode_round4 import app
from test_neg_xcode_round5 import REPO, _import
from test_neg_xcode_round6 import both_codes, cfg_codes, pbx_codes, text_of

xc = _import("xcode_checks")
HOSTILE_NAMES = ('"@Config/opts"', '"-load-plugin-executable"', '"../../../tmp/out"', '"IYAL\\"x"', '"@rpath/opts"',
                 '"-Xfrontend"', '"a\\\\b"', '"x..y"', '"a/b"', '"it\'s"', '"a`b"', '"$(X)"', '"a -x"')


# GATE-SPEED-002: run-time limits use the CPU time of this test process (time.process_time), because the gate runs
# test files in parallel and the wall clock also counts time spent waiting for a CPU.
CPU_LIMIT_S = 15  # ceiling for one scan of a value at the full size limit (CPU seconds)
SCALE_LIMIT = 24  # 8 times the bytes: linear is about 8 times the time, quadratic about 64 times
SMALL_FLOOR_S = 0.02  # a reading at 1/8 size below this is treated as this (timer resolution)


def scan_cpu_seconds(body):
    """CPU seconds of one scan of an xcconfig with the line `FOO_BAR = <body>`."""
    text = ("FOO_BAR = " + body + "\n").encode()
    t0 = time.process_time()
    xc.scan({"Config/App.xcconfig": text}, {}, all_paths=["Config/App.xcconfig"])
    return time.process_time() - t0


def renamed(text, new, field="name", old="App"):
    """The app target of pbx() with `name` (or `productName`) set to the raw text `new`."""
    return swap(text, f"\t\t\t{field} = {old};\n", f"\t\t\t{field} = {new};\n")


class TargetCase(unittest.TestCase):
    def plain(self):
        return app()


# ---------------------------------------------------------------------------------------------------------
class TestTargetNames(TargetCase):
    """Item 1(b): a target name and productName have the PRODUCT_NAME text shape."""

    def test_a_hostile_target_name_is_S_XC_000_and_a_change_finding(self):
        base = self.plain()
        for bad in HOSTILE_NAMES:
            for field in ("name", "productName"):
                with self.subTest(name=bad, field=field):
                    c, found = pbx_codes(renamed(base, bad, field), base)
                    self.assertIn("S-XC-000", c, text_of(found))
                    self.assertIn("S-XC-001", c)

    def test_a_hostile_name_is_S_XC_000_even_when_it_did_not_change(self):
        for bad in HOSTILE_NAMES:
            head = renamed(self.plain(), bad)
            with self.subTest(name=bad):
                self.assertIn("S-XC-000", pbx_codes(head, head)[0])

    def test_a_control_character_in_a_name_is_S_XC_000(self):
        for esc in ("\\U0000", "\\U0001", "\\n", "\\t", "\\U007f", "\\U0085"):
            head = renamed(self.plain(), f'"a{esc}b"')
            with self.subTest(esc=esc):
                self.assertIn("S-XC-000", pbx_codes(head, self.plain())[0])

    def test_a_plain_rename_is_a_change_finding_only(self):
        base = self.plain()
        for new in ("AppRenamed", '"My App"', '"இயல்"', "App2", '"Notes & Ideas"'):
            for field in ("name", "productName"):
                with self.subTest(name=new, field=field):
                    c, found = pbx_codes(renamed(base, new, field), base)
                    self.assertEqual(c, {"S-XC-001"}, text_of(found))
                    self.assertIn("target name", text_of(found))

    def test_an_unchanged_name_gives_no_finding_and_a_new_target_is_reported(self):
        base = self.plain()
        self.assertEqual(pbx_codes(base, base)[0], set())
        c, found = pbx_codes(base, "// !$*UTF8*$!\n{\n\tobjects = {\n\t};\n\trootObject = X;\n}\n")
        self.assertIn("S-XC-001", c, text_of(found))

    def test_a_name_that_misses_the_shape_is_S_XC_001_when_new_or_changed_only(self):
        # Round 9 (Vignesh R8-1): was "even when unchanged"; that blocked every commit after the approval.
        # Round 11: the empty name '""' moved out of this loop; it is S-XC-000 now (test_neg_xcode_round11)
        for odd in ('".x"', '"a;b"'):
            head = renamed(self.plain(), odd)
            with self.subTest(name=odd):
                c, found = pbx_codes(head, self.plain())  # changed
                self.assertIn("S-XC-001", c, text_of(found))
                self.assertIn("does not match", text_of(found))
                self.assertEqual(pbx_codes(head, head)[0], set())  # unchanged: no second report
                c, found = pbx_codes(head, "// !$*UTF8*$!\n{\n\tobjects = {\n\t};\n\trootObject = X;\n}\n")  # new
                self.assertIn("does not match", text_of(found))

    def test_the_approval_digest_depends_on_the_name(self):
        base = self.plain()
        a = [f for f in pbx_codes(renamed(base, "OneName"), base)[1] if "target name" in f.message]
        b = [f for f in pbx_codes(renamed(base, "OtherName"), base)[1] if "target name" in f.message]
        self.assertEqual((len(a), len(b)), (1, 1))
        self.assertNotEqual(a[0].shas, b[0].shas)

    def test_shape_helpers(self):
        for good in ("IYAL", "My App", "இயல்", "App_2", "A-B", "App (Beta)"):
            self.assertIsNone(xc.target_name_danger(good), good)
            self.assertTrue(xc.target_name_ok(good), good)
        for bad in ("@a", "a@b", "-x", "a -x", "a/b", "a\\b", "..", "a..b", '"', "'", "`", "a\x00b", "a\tb", "$(X)"):
            self.assertIsNotNone(xc.target_name_danger(bad), repr(bad))
        for miss in ("", ".x", "a;b", "a" * 2000):
            self.assertIsNone(xc.target_name_danger(miss), repr(miss))
            self.assertFalse(xc.target_name_ok(miss), repr(miss))
        self.assertIsNotNone(xc.target_name_danger(["a"]))


# ---------------------------------------------------------------------------------------------------------
class TestNameReferencesMissTheShape(TargetCase):
    """Item 1(a): no bare $(TARGET_NAME) or $(PRODUCT_NAME) in a name that reaches a command line."""

    def test_the_bare_forms_in_the_module_name_and_bundle_id_are_S_XC_001_in_both_file_types(self):
        for name, val in (("PRODUCT_MODULE_NAME", "$(PRODUCT_NAME)"), ("PRODUCT_MODULE_NAME", "$(TARGET_NAME)"),
                          ("PRODUCT_BUNDLE_IDENTIFIER", "io.example.$(TARGET_NAME)"),
                          ("PRODUCT_BUNDLE_IDENTIFIER", "io.example.$(PRODUCT_NAME)"),
                          ("PRODUCT_MODULE_NAME", "$(PRODUCT_NAME:rfc1034identifier)"),
                          ("PRODUCT_BUNDLE_IDENTIFIER", "io.example.$(PRODUCT_NAME:c99extidentifier)"),
                          ("TEST_TARGET_NAME", "$(PRODUCT_NAME)")):
            with self.subTest(name=name, value=val):
                p, q = both_codes(name, val)
                self.assertEqual(p, {"S-XC-001"}, (name, val, p))
                self.assertEqual(q, {"S-XC-001"}, (name, val, q))

    def test_the_normal_template_forms_stay_clean(self):
        for name, val in (("PRODUCT_NAME", "$(TARGET_NAME)"), ("TEST_TARGET_NAME", "$(TARGET_NAME)"),
                          ("PRODUCT_MODULE_NAME", "$(PRODUCT_NAME:c99extidentifier)"),
                          ("PRODUCT_BUNDLE_IDENTIFIER", "io.example.$(PRODUCT_NAME:rfc1034identifier)"),
                          ("PRODUCT_BUNDLE_IDENTIFIER", "io.$(PRODUCT_NAME:rfc1034identifier).tests")):
            with self.subTest(name=name, value=val):
                self.assertEqual(both_codes(name, val), (set(), set()))

    def test_the_bundle_id_must_not_start_with_a_reference_a_rename_could_turn_into_an_option(self):
        # rfc1034identifier turns `_` into `-`: a product name `_Ifoo` becomes `-Ifoo`.
        for val in ("$(PRODUCT_NAME:rfc1034identifier).tests",
                    "$(PRODUCT_NAME:rfc1034identifier).$(PRODUCT_NAME:rfc1034identifier)"):
            with self.subTest(value=val):
                p, q = both_codes("PRODUCT_BUNDLE_IDENTIFIER", val)
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)
        head = app(("PRODUCT_NAME", "_Ifoo"), ("PRODUCT_BUNDLE_IDENTIFIER",
                                                '"$(PRODUCT_NAME:rfc1034identifier).x"'))
        self.assertIn("S-XC-000", pbx_codes(head, head)[0])

    def test_a_rename_with_a_module_name_line_is_caught_even_when_the_line_was_already_there(self):
        # The module name line is in the base too: only the rename changes. The rename itself is the finding.
        for ref in ("$(PRODUCT_NAME)", "$(TARGET_NAME)"):
            base = app(("PRODUCT_NAME", '"$(TARGET_NAME)"'), ("PRODUCT_MODULE_NAME", f'"{ref}"'))
            for bad in HOSTILE_NAMES[:6]:
                with self.subTest(ref=ref, name=bad):
                    c, found = pbx_codes(renamed(base, bad), base)
                    self.assertIn("S-XC-000", c, text_of(found))

    def test_adding_the_module_name_line_and_the_rename_together_is_caught(self):
        base = app(("PRODUCT_NAME", '"$(TARGET_NAME)"'))
        for ref in ("$(PRODUCT_NAME)", "$(TARGET_NAME)"):
            head = renamed(app(("PRODUCT_NAME", '"$(TARGET_NAME)"'), ("PRODUCT_MODULE_NAME", f'"{ref}"')),
                           '"@Config/opts"')
            with self.subTest(ref=ref):
                c = pbx_codes(head, base)[0]
                self.assertIn("S-XC-000", c)
                self.assertIn("S-XC-001", c)
        cfg = cfg_codes("PRODUCT_MODULE_NAME = $(TARGET_NAME)\n")[0]
        self.assertEqual(cfg, {"S-XC-001"})

    def test_a_bundle_id_part_starts_with_a_letter_or_digit(self):
        for val in ("-Ifoo.bar", "io.-x", "io..x", ".io.x", "io.x.", "-x.y", "io.-"):
            with self.subTest(value=val):
                p, q = both_codes("PRODUCT_BUNDLE_IDENTIFIER", val)
                self.assertIn("S-XC-001", p)
                self.assertIn("S-XC-001", q)
        for val in ("-Ifoo.bar", "-x.y"):
            p, q = both_codes("PRODUCT_BUNDLE_IDENTIFIER", val)
            self.assertIn("S-XC-000", p)
            self.assertIn("S-XC-000", q)
        for val in ("io.example.demo", "9io.example.1demo", "io.ex-ample.demo-2"):
            with self.subTest(value=val):
                self.assertEqual(both_codes("PRODUCT_BUNDLE_IDENTIFIER", val), (set(), set()))


# ---------------------------------------------------------------------------------------------------------
class TestReferenceSyntax(unittest.TestCase):
    """Item 2: a body is NAME or NAME:op with word characters; closers match; limits hold."""

    NAMES = ("LD_RUNPATH_SEARCH_PATHS", "HEADER_SEARCH_PATHS", "SOME_NEW_SETTING_X", "SWIFT_INCLUDE_PATHS",
             "SWIFT_MODULE_NAME", "OTHER_CFLAGS", "SWIFT_OPTIMIZATION_LEVEL", "PRODUCT_MODULE_NAME")
    BAD = ("$( X @Config/opts )", "$(X @Config/opts)", "${X @Config/opts}", "$(X\t@Config/opts)", "$(X -Xlinker)",
           "$(X ' a)", "$(X `a)", "$(X , @a)", "$(X @Config/opts)x", "$(A @Config/opts}", "${A @Config/opts)",
           "$(X/y)", "$(X-y)", "$(X@y)", "$(X:op@y)", "$(X:a:b)", "$(X:)", "$(:op)", "$( )", "$()", "$(X )", "$( X)",
           "$(X}", "${X)", "$(X}@a", "${X)@a", "$(A$(B)}", "$(X:default=a)", "$(X:default=@a)", "$(X $(Y))",
           "$(PRODUCT_NAME:c99extidentifier$(X))")

    def test_a_reference_with_odd_text_inside_is_S_XC_000_in_both_file_types_in_every_setting(self):
        for key in self.NAMES:
            for val in self.BAD:
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p, (key, val, p))
                    self.assertIn("S-XC-000", q, (key, val, q))

    def test_a_double_quote_inside_a_reference_is_S_XC_000_in_both_file_types(self):
        for key in self.NAMES[:3]:
            p, _ = pbx_codes(app((key, '"$(X \\" a)"')))
            self.assertIn("S-XC-000", p)
            q, _ = cfg_codes(f'{key} = $(X " a)\n')
            self.assertIn("S-XC-000", q)

    def test_plain_references_are_still_fine(self):
        for key, val in (("HEADER_SEARCH_PATHS", "$(SRCROOT)/Config/inc"), ("OTHER_LDFLAGS", "$(inherited)"),
                         ("SOME_NEW_SETTING_X", "$(A)$(B_2)"), ("SOME_NEW_SETTING_X", "${A}"),
                         ("SOME_NEW_SETTING_X", "$(A$(B))"), ("SOME_NEW_SETTING_X", "$(PRODUCT_NAME:rfc1034identifier)"),
                         ("SOME_NEW_SETTING_X", "$(X)")):
            with self.subTest(key=key, value=val):
                p, q = both_codes(key, val)
                self.assertNotIn("S-XC-000", p)
                self.assertNotIn("S-XC-000", q)

    def test_parse_refs_directly(self):
        f = xc.parse_refs
        self.assertEqual(f("a$(B)c")[0], "ac")
        self.assertEqual(f("a$(B$(C)D)e")[:3], ("ae", [], ["C", "BD"]))
        self.assertEqual(f("${A}$(B)")[2], ["A", "B"])
        self.assertEqual(f("$(A:op)")[1], ["A:op"])
        self.assertEqual(f("$(PRODUCT_NAME:c99extidentifier)")[1], [])
        self.assertEqual(f("$(A:op)")[3], [])
        self.assertTrue(f("$(A")[3])
        self.assertTrue(f("$(A}")[3])
        self.assertTrue(f("$( A)")[3])
        self.assertTrue(f("$(A:b:c)")[3])
        self.assertFalse(f("a$$b$")[3])
        self.assertEqual(f("x)}y")[0], "x)}y")

    def test_nesting_deeper_than_eight_and_more_than_256_references_are_S_XC_000(self):
        for depth, bad in ((8, False), (9, True), (40, True)):
            val = "$(A" * depth + ")" * depth
            with self.subTest(depth=depth):
                p, q = both_codes("SOME_NEW_SETTING_X", val)
                self.assertEqual("S-XC-000" in p, bad, (depth, p))
                self.assertEqual("S-XC-000" in q, bad, (depth, q))
        for count, bad in ((256, False), (257, True)):
            val = "$(A)" * count
            with self.subTest(count=count):
                p, q = both_codes("SOME_NEW_SETTING_X", val)
                self.assertEqual("S-XC-000" in p, bad)
                self.assertEqual("S-XC-000" in q, bad)

    def test_deep_nesting_near_the_size_limit_finishes_in_a_few_seconds(self):
        limit = xc.MAX_INPUT_BYTES
        n = (limit - 200) // 2
        t0 = time.process_time()
        stripped = xc.parse_refs("$(A" * 1000 + ")" * 1000)
        self.assertTrue(stripped[3])
        text = "FOO_BAR = " + "$(A" * ((limit - 100) // 4) + ")" * ((limit - 100) // 4) + "\n"
        self.assertLessEqual(len(text), limit)
        found = xc.scan({"Config/App.xcconfig": text.encode()}, {}, all_paths=["Config/App.xcconfig"])
        took = time.process_time() - t0
        self.assertIn("S-XC-000", {x.code for x in found})
        self.assertLess(took, CPU_LIMIT_S, f"took {took:.1f} CPU s for {len(text)} bytes (n={n})")

    def test_a_long_value_of_closers_and_of_plain_text_is_fast(self):
        """GATE-SPEED-002. Each value is scanned at 1/8 of the size limit and at the full limit. Two checks:
        (1) growth: a linear scan takes about 8 times as long for 8 times the bytes, a quadratic one about 64 times;
        more than SCALE_LIMIT times fails, so a quadratic slowdown is caught on a fast or a slow machine alike;
        (2) a ceiling of CPU_LIMIT_S for the full size, as before. Both use the CPU time of this test process, not
        the wall clock: the gate runs test files in parallel (SHIP-03), and time spent waiting for a CPU is not
        slowness of the scan (a 17.9 s wall-clock reading on a busy macOS runner failed this test before)."""
        limit = xc.MAX_INPUT_BYTES
        makers = ((")", lambda n: ")" * (n - 100)), ("refs then x", lambda n: "$(A)" * 200 + "x" * (n - 2000)),
                  ("$", lambda n: "$" * (n - 100)))
        for name, make in makers:
            with self.subTest(body=name):
                small = min(scan_cpu_seconds(make(limit // 8)) for _ in range(2))
                big = scan_cpu_seconds(make(limit))
                self.assertLess(big, CPU_LIMIT_S, f"{name}: {big:.2f} CPU s at {limit} bytes")
                self.assertLess(big, SCALE_LIMIT * max(small, SMALL_FLOOR_S),
                                f"{name}: {small:.3f} CPU s at 1/8 size, {big:.3f} CPU s at full size")

    def test_the_faster_text_helpers_give_the_same_answers_as_before(self):
        """GATE-SPEED-002 changed two helpers for speed only. Their answers are compared with the old formulas:
        has_odd_char on every code point (alone and inside plain text), and the text parse_refs returns on many
        mixes of `$`, brackets, closers, names and other characters."""
        def old_odd(t):
            return any(c not in "\t\n\r" and unicodedata.category(c) in ("Cc", "Zl", "Zp") for c in t)

        for cp in range(sys.maxunicode + 1):
            ch = chr(cp)
            if xc.has_odd_char(ch) != old_odd(ch) or xc.has_odd_char("ab" + ch + "c") != old_odd(ch):
                self.fail(f"has_odd_char differs at U+{cp:04X}")
        self.assertFalse(xc.has_odd_char(""))

        def old_text(t):
            return xc._BARE_VAR.sub("", t).replace("$", "")

        rnd = random.Random(20261215)
        pieces = ("$", "$", "(", ")", "{", "}", "A", "z", "9", "_", ":", " ", "-", "\u00e9", "\t")
        for _ in range(30000):
            t = "".join(rnd.choice(pieces) for _ in range(rnd.randint(0, 16)))
            self.assertEqual(xc._DOLLARS_AND_NAME.sub("", t), old_text(t), repr(t))
        for t in ("$$(A)b", "a$$b", "$", "$$$", "$(A)$B$", "x$1y", "$\u00e9", "$ $_a"):
            self.assertEqual(xc._DOLLARS_AND_NAME.sub("", t), old_text(t), repr(t))

    def test_deep_nesting_in_a_project_file_is_fast(self):
        val = "$(A" * 60000 + ")" * 60000
        t0 = time.process_time()
        c, _ = pbx_codes(app(("FOO_BAR", f'"{val}"')))
        self.assertIn("S-XC-000", c)
        self.assertLess(time.process_time() - t0, CPU_LIMIT_S)


# ---------------------------------------------------------------------------------------------------------
class TestHardening(unittest.TestCase):
    def test_a_list_misses_the_shape_of_a_single_value_name(self):
        for key, lst in (("PRODUCT_MODULE_NAME", '("A", "B", )'), ("PRODUCT_NAME", '("A", )'),
                         ("SWIFT_VERSION", '("5.0", )'), ("MARKETING_VERSION", '("1.0", )'),
                         ("SWIFT_OPTIMIZATION_LEVEL", '("-Onone", "-O", )'), ("PRODUCT_BUNDLE_IDENTIFIER",
                                                                              '("io.example.demo", )')):
            with self.subTest(key=key):
                self.assertFalse(xc.shape_ok(key, ["x"]))
                c = pbx_codes(app((key, lst)))[0]
                self.assertIn("S-XC-001", c)
        self.assertEqual(pbx_codes(app(("SWIFT_ACTIVE_COMPILATION_CONDITIONS", '("$(inherited)", DEBUG, )')))[0], set())

    def test_a_bare_rpath_is_allowed_only_in_the_install_name_base(self):
        # The owner decided (XC-RPATH-001, 2026-12-19): allowed in DYLIB_INSTALL_NAME_BASE only, still S-XC-001.
        # More cases in test_neg_xcode_rpath.py.
        p, q = both_codes("DYLIB_INSTALL_NAME_BASE", "@rpath")
        self.assertEqual((p, q), ({"S-XC-001"}, {"S-XC-001"}))
        for key in ("LD_DYLIB_INSTALL_NAME", "LD_RUNPATH_SEARCH_PATHS"):
            p, q = both_codes(key, "@rpath")
            self.assertIn("S-XC-000", p)
            self.assertIn("S-XC-000", q)
        p, q = both_codes("DYLIB_INSTALL_NAME_BASE", "@rpath/")
        self.assertEqual((p, q), ({"S-XC-001"}, {"S-XC-001"}))

    def test_an_enum_name_with_a_reference_other_than_inherited_is_S_XC_000(self):
        for key in ("SWIFT_OPTIMIZATION_LEVEL", "SWIFT_COMPILATION_MODE", "GCC_OPTIMIZATION_LEVEL",
                    "DEBUG_INFORMATION_FORMAT", "SWIFT_STRICT_CONCURRENCY", "ONLY_ACTIVE_ARCH", "CLANG_WARN_COMMA",
                    "MTL_ENABLE_DEBUG_INFO"):
            for val in ("$(LD_RUNPATH_SEARCH_PATHS)", "$(X)", "${X}", "$(TARGET_NAME)", "$(PRODUCT_NAME)",
                        "$(X) $(inherited)", "-O$(X)", "$(inherited)$(X)"):
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p, (key, val, p))
                    self.assertIn("S-XC-000", q, (key, val, q))
            with self.subTest(key=key, value="$(inherited)"):
                p, q = both_codes(key, "$(inherited)")
                self.assertEqual((p, q), (set(), set()))

    def test_nul_and_other_c0_controls_are_S_XC_000_in_an_xcconfig(self):
        for ch in ("\x00", "\x01", "\x08", "\x0e", "\x1b", "\x1f", "\x7f"):
            for line in (f"PRODUCT_NAME = Demo{ch}\n", f"SOME_NEW_SETTING_X = a{ch}b\n", f"// c{ch}\nFOO = 1\n",
                         f"{ch}FOO = 1\n"):
                with self.subTest(ch=hex(ord(ch)), line=line):
                    c, found = cfg_codes(line)
                    self.assertEqual(c, {"S-XC-000"}, text_of(found))
        for ok in ("\t", "\r\n", "\n"):
            self.assertEqual(cfg_codes(f"FOO_BAR = 1{ok}")[0] - {"S-XC-001"}, set())

    def test_nul_and_other_c0_controls_are_S_XC_000_in_a_project_file(self):
        base = app()
        for esc in ("\\U0000", "\\U0001", "\\U001b", "\\U007f"):
            head = app(("PRODUCT_NAME", f'"Demo{esc}"'))
            with self.subTest(escape=esc):
                self.assertIn("S-XC-000", pbx_codes(head, base)[0])
            head = app(("FOO_BAR", f'"a{esc}b"'))
            with self.subTest(escape=esc, key="FOO_BAR"):
                self.assertIn("S-XC-000", pbx_codes(head, base)[0])
        for ch in ("\x00", "\x01", "\x1b", "\x7f"):
            head = swap(app(), "App.entitlements;", f"App.entitlements;{ch}")
            with self.subTest(raw=hex(ord(ch))):
                self.assertIn("S-XC-000", pbx_codes(head, base)[0])

    def test_a_hidden_dangerous_word_without_an_at_or_a_slash(self):
        # The reference expands to nothing, so `$(X)-fuse-ld=...` reads `-fuse-ld=...` in the tools. In a setting that
        # is not on the allow-list the word rule (not the `@` rule) must see it: that needs the references stripped.
        words = ("$(X)-fuse-ld=lld", "-fuse-$(X)ld=lld", "$(NOPE)-Xfrontend", "${NOPE}-load-plugin-executable",
                 "$(A)-B", "$(A)-use-ld=gold", "$(A)-Xclang")
        for key in ("SOME_NEW_SETTING_X", "ANOTHER_THING", "SWIFT_INCLUDE_PATHS"):
            for val in words:
                with self.subTest(key=key, value=val):
                    self.assertTrue(xc.dangerous_flag(xc.strip_refs(val)[0]) or xc.dangerous_flag(val), val)
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-001", p)
                    self.assertIn("S-XC-001", q)
                    self.assertTrue(xc.needs_change(key, val), (key, val))

    def test_the_hidden_word_is_found_only_after_the_references_are_removed(self):
        # Raw, `$(X)-fuse-ld=lld` is one word that does not start with '-'; with the reference removed it is the
        # option `-fuse-ld=lld`. If the stripping is taken out of dangerous_flag, every assertion here fails.
        for raw in ("$(X)-fuse-ld=lld", "${NOPE}-load-plugin-executable", "$(A)-Xclang", "$(A)-use-ld=gold",
                    "ok $(A)-Xfrontend", "$(A$(B))-fuse-ld=lld"):
            with self.subTest(raw=raw):
                self.assertEqual(xc.strip_refs(raw)[0].split()[-1][0], "-")
                self.assertTrue(xc.dangerous_flag(raw))
                self.assertTrue(xc.needs_change("SOME_NEW_SETTING_X", raw))
        self.assertFalse(xc.dangerous_flag("$(X)-just-a-name"))
        self.assertFalse(xc.dangerous_flag("io.example-fuse-ld.$(X)"))

    def test_an_unchanged_line_with_a_hidden_dangerous_word_is_still_a_finding(self):
        # Same text in the base and in the head: only the every-run (state) rule can report it, and it must see the
        # word through the reference. A word with no reference gives the same finding (the control).
        for plain, hidden in (("-fuse-ld=lld", "$(X)-fuse-ld=lld"), ("-load-plugin-executable", "${X}-load-plugin-executable")):
            for key in ("SOME_NEW_SETTING_X", "ANOTHER_THING"):
                with self.subTest(key=key, value=hidden):
                    c, found = cfg_codes(f"{key} = {plain}\n", f"{key} = {plain}\n")
                    self.assertEqual(c, {"S-XC-001"}, text_of(found))
                    c, found = cfg_codes(f"{key} = {hidden}\n", f"{key} = {hidden}\n")
                    self.assertEqual(c, {"S-XC-001"}, text_of(found))
                    self.assertEqual(cfg_codes(f"{key} = harmless\n", f"{key} = harmless\n")[0], set())

    def test_a_per_file_setting_with_a_hidden_dangerous_word_is_a_change(self):
        from test_neg_xcode_inputs import insert_objects
        from test_neg_xcode_round5 import build_file
        quiet = insert_objects(pbx(), build_file("ATTRIBUTES = (Weak, ); "))
        hidden = insert_objects(pbx(), build_file('ATTRIBUTES = ("$(X)-fuse-ld=lld", ); '))
        self.assertEqual(pbx_codes(quiet, pbx())[0], set())  # the control: a plain attribute is not a finding
        c, found = pbx_codes(hidden, pbx())
        self.assertEqual(c, {"S-XC-000", "S-XC-001"}, text_of(found))  # the variable rule and the change finding


# ---------------------------------------------------------------------------------------------------------
class TestRealProjectRenames(unittest.TestCase):
    FX = REPO / "Tests" / "Gate" / "data" / "real-project"
    NAMES = {"Apps/macOS/IYAL.xcodeproj/project.pbxproj": "project.pbxproj.txt",
             "Apps/macOS/IYAL.xcodeproj/xcshareddata/xcschemes/IYAL.xcscheme": "IYAL.xcscheme.txt",
             "Apps/macOS/IYAL/IYAL.entitlements": "IYAL.entitlements.txt"}
    PBX_PATH = "Apps/macOS/IYAL.xcodeproj/project.pbxproj"

    def files(self):
        return {p: (self.FX / n).read_bytes() for p, n in self.NAMES.items()}

    def head(self, *swaps):
        f = self.files()
        t = f[self.PBX_PATH].decode()
        for a, b in swaps:
            self.assertIn(a, t)
            t = t.replace(a, b, 1)
        f[self.PBX_PATH] = t.encode()
        return f

    def codes(self, head, base=None):
        base = self.files() if base is None else base
        return {x.code for x in xc.scan(head, base, all_paths=sorted(head) + ["README.md"])}

    def test_counts_against_empty_and_against_itself(self):
        files = self.files()
        paths = sorted(files) + ["README.md"]
        empty = xc.scan(files, {}, all_paths=paths)
        self.assertEqual(len(empty), 17)
        self.assertEqual(xc.scan(files, files, all_paths=paths), [])
        self.assertEqual(sum("target name" in x.message for x in empty), 3)

    def test_each_hostile_rename_is_S_XC_000_against_the_project_itself(self):
        for bad in ('"@Config/opts"', '"../../../tmp/out"', '"IYAL\\"x"', '"-load-plugin-executable"',
                    '"@rpath/opts"', '"-Xfrontend"', '"a b -x"'):
            for field in ("name", "productName"):
                with self.subTest(name=bad, field=field):
                    head = self.head((f"\t\t\t{field} = IYAL;\n", f"\t\t\t{field} = {bad};\n"))
                    c = self.codes(head)
                    self.assertIn("S-XC-000", c)
                    self.assertIn("S-XC-001", c)

    def test_a_plain_rename_is_a_change_finding_only(self):
        head = self.head(("\t\t\tname = IYAL;\n", "\t\t\tname = IYAL2;\n"))
        self.assertEqual(self.codes(head), {"S-XC-001"})
        head = self.head(("\t\t\tproductName = IYAL;\n", "\t\t\tproductName = \"My App\";\n"))
        self.assertEqual(self.codes(head), {"S-XC-001"})

    def test_a_module_name_line_next_to_the_product_name_line(self):
        line = '\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";\n'
        for ref in ("$(PRODUCT_NAME)", "$(TARGET_NAME)"):
            head = self.head((line, line + f'\t\t\t\tPRODUCT_MODULE_NAME = "{ref}";\n'))
            self.assertIn("S-XC-001", self.codes(head), ref)
            bad = self.head((line, line + f'\t\t\t\tPRODUCT_MODULE_NAME = "{ref}";\n'),
                            ("\t\t\tname = IYAL;\n", '\t\t\tname = "@Config/opts";\n'))
            self.assertIn("S-XC-000", self.codes(bad), ref)
        ok = self.head((line, line + '\t\t\t\tPRODUCT_MODULE_NAME = "$(PRODUCT_NAME:c99extidentifier)";\n'))
        self.assertEqual(self.codes(ok), set())
        # Rename only, with the module name line already in the base.
        base = self.head((line, line + '\t\t\t\tPRODUCT_MODULE_NAME = "$(PRODUCT_NAME)";\n'))
        t = base[self.PBX_PATH].decode().replace("\t\t\tname = IYAL;\n", '\t\t\tname = "-Xfrontend";\n', 1)
        head = dict(base)
        head[self.PBX_PATH] = t.encode()
        self.assertIn("S-XC-000", self.codes(head, base))


if __name__ == "__main__":
    unittest.main()
