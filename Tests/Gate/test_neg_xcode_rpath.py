"""Black-box tests for XC-RPATH-001 (owner decision 2026-12-19, task M1-32).

The gate allows exactly the bare value `@rpath` (whole value, exact case, no other text) for the build setting
DYLIB_INSTALL_NAME_BASE only, still under the token rules of GATE-OD-001 (no tracked path with a segment named
rpath, executable_path or loader_path). The setting is not allow-listed, so a new or changed value is S-XC-001
(owner approval). Every other bare `@` token, every other setting and every other form stays S-XC-000. A reference
to DYLIB_INSTALL_NAME_BASE in any setting is S-XC-000 too, because it would copy the bare token somewhere else.

Most cases call the scan functions directly (fast); a few run the whole gate in a sandbox. Nothing is ever run:
the gate only reads text.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import os
import unittest

from test_neg_xcode_round3 import CFG
from test_neg_xcode_round4 import R4Case, app
from test_neg_xcode_round5 import _import
from test_neg_xcode_round6 import both_codes, cfg_codes, pbx_codes

xc = _import("xcode_checks")

KEY = "DYLIB_INSTALL_NAME_BASE"
ONLY_APPROVAL = ({"S-XC-001"}, {"S-XC-001"})


class TestTheOneAllowedForm(unittest.TestCase):
    def test_the_exact_value_needs_owner_approval_only(self):
        self.assertEqual(both_codes(KEY, "@rpath"), ONLY_APPROVAL)

    def test_a_condition_is_the_same_setting(self):
        for key in (f"{KEY}[sdk=macosx*]", f"{KEY}[config=Release]", f"{KEY}[sdk=macosx*][arch=arm64]"):
            with self.subTest(key=key):
                self.assertEqual(both_codes(key, "@rpath"), ONLY_APPROVAL)

    def test_xcconfig_trimming_like_xcode_gives_the_same_value(self):
        # Xcode removes the white space around the value and exactly one trailing ';' (R11-2).
        for line in (f"{KEY} = @rpath\n", f"{KEY}=@rpath\n", f"{KEY} = @rpath;\n", f"{KEY} = @rpath ;\n",
                     f"{KEY} = @rpath // comment\n", f"\t{KEY}\t=\t@rpath\t\n"):
            with self.subTest(line=line):
                self.assertEqual(cfg_codes(line)[0], {"S-XC-001"})

    def test_the_framework_template_block_has_no_hard_finding(self):
        head = app((KEY, '"@rpath"'), ("LD_RUNPATH_SEARCH_PATHS",
                                       '("$(inherited)", "@executable_path/../Frameworks", "@loader_path/Frameworks", )'))
        codes, found = pbx_codes(head)
        self.assertNotIn("S-XC-000", codes, "\n".join(x.message for x in found))

    def test_unchanged_value_gives_no_finding(self):
        head = app((KEY, '"@rpath"'))
        self.assertEqual(pbx_codes(head, base=head)[0], set())
        line = f"{KEY} = @rpath\n"
        self.assertEqual(cfg_codes(line, base_text=line)[0], set())

    def test_helper(self):
        self.assertTrue(xc.bare_rpath_ok(KEY, "@rpath", False))
        self.assertFalse(xc.bare_rpath_ok(KEY, "@rpath", True))
        self.assertFalse(xc.bare_rpath_ok(KEY, ["@rpath"], False))
        self.assertFalse(xc.bare_rpath_ok(KEY.lower(), "@rpath", False))
        self.assertFalse(xc.bare_rpath_ok("LD_DYLIB_INSTALL_NAME", "@rpath", False))


class TestEveryOtherFormStaysBlocked(unittest.TestCase):
    OTHER_VALUES = (
        "@RPATH", "@Rpath", "@rpatH", "@rpathx", "@rpath_", "@rpath.", "@rpath-x", "@rpath,x", "@rpath@",
        "@@rpath", "x@rpath", "@rpath @rpath", "@rpath x", "x @rpath", "-Wl,@rpath", "-rpath @rpath",
        "@executable_path", "@loader_path", "@EXECUTABLE_PATH", "@", "@x", "@Config/x",
        "@rpath$(X)", "$(X)@rpath", "$(inherited)@rpath", "$(inherited) @rpath", "@rpath $(inherited)",
        "@rpath${X}", "@rpath$X", "@rpath$$", "@$(X)rpath", "@rpath\u200b", "\uff20rpath\u0000",
    )

    def test_other_values_in_the_setting_are_S_XC_000(self):
        for val in self.OTHER_VALUES:
            with self.subTest(value=val):
                p, q = both_codes(KEY, val)
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)

    def test_other_bare_tokens_in_every_setting_are_S_XC_000(self):
        for key in ("LD_DYLIB_INSTALL_NAME", "LD_RUNPATH_SEARCH_PATHS", "OTHER_LDFLAGS", "OTHER_SWIFT_FLAGS",
                    "OTHER_CFLAGS", "PRODUCT_NAME", "INFOPLIST_FILE", "EXPORTED_SYMBOLS_FILE", "SOME_NEW_SETTING_X",
                    "DYLIB_INSTALL_NAME_BASE_X", "X_DYLIB_INSTALL_NAME_BASE", "INSTALL_PATH"):
            for tok in ("@rpath", "@executable_path", "@loader_path"):
                with self.subTest(key=key, token=tok):
                    p, q = both_codes(key, tok)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_the_setting_name_must_have_the_exact_case(self):
        # Build setting names are case-sensitive in Xcode; another case is another (user-defined) setting.
        for key in (KEY.lower(), "Dylib_Install_Name_Base", "DYLIB_INSTALL_NAME_BASe"):
            with self.subTest(key=key):
                p, q = both_codes(key, "@rpath")
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)

    def test_a_list_is_not_the_whole_value(self):
        for lst in ('("@rpath", )', '("@rpath")', '("$(inherited)", "@rpath", )', '("@rpath", "@rpath", )'):
            with self.subTest(value=lst):
                self.assertIn("S-XC-000", pbx_codes(app((KEY, lst)))[0])

    def test_quotes_or_space_inside_the_value_are_not_the_bare_value(self):
        # Project file: the decoded string must be exactly @rpath. xcconfig: quotes are part of the value.
        for raw in ('" @rpath"', '"@rpath "', '"@rpath;"', '"\\"@rpath\\""', '"@rpath\\n"', "\"'@rpath'\""):
            with self.subTest(pbx=raw):
                self.assertIn("S-XC-000", pbx_codes(app((KEY, raw)))[0])
        for line in (f'{KEY} = "@rpath"\n', f"{KEY} = '@rpath'\n", f"{KEY} = @rpath;;\n", f"{KEY} = @rpath\\\n"):
            with self.subTest(xcconfig=line):
                self.assertIn("S-XC-000", cfg_codes(line)[0])

    def test_a_token_path_in_the_snapshot_turns_the_allowance_off(self):
        for paths in (("rpath",), ("RPATH",), ("App/rpath/x",), ("Apps/macOS/rpath",), ("x/Loader_Path/y",),
                      ("executable_path",)):
            with self.subTest(paths=paths):
                p, q = both_codes(KEY, "@rpath", paths=paths)
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)

    def test_a_reference_to_the_setting_is_S_XC_000_in_every_setting(self):
        for key in ("LD_RUNPATH_SEARCH_PATHS", "LD_DYLIB_INSTALL_NAME", "EXPORTED_SYMBOLS_FILE", "SOME_NEW_SETTING_X",
                    "INSTALL_PATH", KEY, "OTHER_LDFLAGS"):
            for val in ("$(DYLIB_INSTALL_NAME_BASE)", "${DYLIB_INSTALL_NAME_BASE}", "$(DYLIB_INSTALL_NAME_BASE)/x",
                        "$(dylib_install_name_base)", "x $(DYLIB_INSTALL_NAME_BASE)",
                        "$(DYLIB_INSTALL_NAME_BASE$(EMPTY))", "$(DYLIB_INSTALL_NAME_BASE:standardizepath)/x"):
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)
        # A setting with a similar name is not a reference to it.
        for val in ("$(DYLIB_INSTALL_NAME_BASE_X)", "$(X_DYLIB_INSTALL_NAME_BASE)"):
            with self.subTest(value=val):
                p, q = both_codes("SOME_NEW_SETTING_X", val)
                self.assertNotIn("S-XC-000", p)
                self.assertNotIn("S-XC-000", q)


class TestWholeGate(R4Case):
    def test_the_bare_value_is_approvable_and_a_planted_rpath_file_blocks_it(self):
        sb, base = self.project()
        p = self.change(sb, base, CFG, f"{KEY} = @rpath\n")
        self.assertIn("S-XC-001", p.codes, p.stderr)
        self.assertNotIn("S-XC-000", p.codes, p.stderr)
        sb.write("rpath", "-fuse-ld=/tmp/evil-ld.invalid\n")
        sb.commit_all("plant")
        q = sb.run(["static", "--base", base])
        self.assertHas(q, "S-XC-000")

    def test_a_symlink_named_rpath_blocks_it(self):
        sb, base = self.project(extra={CFG: f"{KEY} = @rpath\n"})
        self.assertLacks(sb.run(["static", "--base", base]), "S-XC-000")
        os.symlink("Config", sb.repo / "rpath")
        sb.commit_all("plant")
        self.assertHas(sb.run(["static", "--base", base]), "S-XC-000")


if __name__ == "__main__":
    unittest.main()
