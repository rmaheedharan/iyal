"""Black-box tests for the round 7 fixes of the Xcode checks (GATE-OD-001, re-review of 5505c3f).

Groups: value shapes of the allow-listed names, variable references in every setting (operator forms, references that
expand to nothing), Mach-O path tokens (leaf path segments, only in four settings), base configuration resolution
(source trees, `$`, tracked files, chain depth, run time), signing selection settings, setting-key shape, case of the
state checks, cross-project references, and the real project and a standard template staying clean.

Most cases call the scan functions directly (fast); a few run the whole gate in a sandbox. Hostile inputs are built at
runtime from small pieces. Nothing is ever run: the gate only reads text. URLs and paths use the `.invalid` TLD or
`/tmp`.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import os
import time
import unittest

from test_neg_xcode import PBX, oid, pbx
from test_neg_xcode_inputs import add_config_attr, insert_objects, swap
from test_neg_xcode_round3 import CFG
from test_neg_xcode_round4 import R4Case, app, pbx_key
from test_neg_xcode_round5 import REPO, _import
from test_neg_xcode_round6 import BASE_PBX, both_codes, cfg_codes, findings, pbx_codes, text_of

xc = _import("xcode_checks")
PROJ_DIR = "App"  # the directory that holds PBX (the .xcodeproj): SRCROOT
XCC_PATH = "App/Config/App.xcconfig"  # a tracked xcconfig below it


def codes_of(found):
    return {x.code for x in found}


# ---------------------------------------------------------------------------------------------------------
class TestValueShapes(unittest.TestCase):
    """Item 1: every allow-listed name has a value rule; a value outside it is not allow-listed."""

    SAMPLES = {
        "PRODUCT_NAME": "Demo", "TEST_TARGET_NAME": "Demo", "PRODUCT_MODULE_NAME": "Demo_Kit",
        "PRODUCT_BUNDLE_IDENTIFIER": "io.example.demo", "MARKETING_VERSION": "1.2.3", "CURRENT_PROJECT_VERSION": "42",
        "MACOSX_DEPLOYMENT_TARGET": "26.0", "SWIFT_VERSION": "6.0",
        "INFOPLIST_KEY_CFBundleDisplayName": "Demo (Beta)", "INFOPLIST_KEY_NSHumanReadableCopyright": "(c) 2026 Demo",
        "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.productivity",
        "INFOPLIST_KEY_NSPrincipalClass": "NSApplication", "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)", "CLANG_CXX_LANGUAGE_STANDARD": "gnu++20",
        "GCC_C_LANGUAGE_STANDARD": "gnu17",
    }

    def sample(self, name):
        if name.startswith("RUNTIME_EXCEPTION_"):
            return "NO"  # YES would be a (state) finding: the exception is switched on
        up = {k.upper(): v for k, v in self.SAMPLES.items()}
        if name in up:
            return up[name]
        return xc.VALUE_SHAPES[name].arg[0]

    def test_every_allow_listed_name_has_a_shape_and_nothing_else_does(self):
        self.assertEqual(set(xc.VALUE_SHAPES), set(xc.ALLOWED_SETTINGS))
        self.assertEqual(len(xc.ALLOWED_SETTINGS), 126)

    def test_a_normal_value_of_every_name_is_clean_in_both_file_types(self):
        for name in sorted(xc.ALLOWED_SETTINGS):
            val = self.sample(name)
            with self.subTest(name=name, value=val):
                p, q = both_codes(name, val)
                self.assertEqual(p, set(), (name, p))
                # An xcconfig line of these names is also a state finding on every run (existing rule, XC-EXC-001).
                state = ({"S-XC-003"} if name == "ENABLE_HARDENED_RUNTIME" else
                         {"S-XC-004"} if name == "ENABLE_APP_SANDBOX" or name.startswith("RUNTIME_EXCEPTION_")
                         else set())
                self.assertEqual(q, state, (name, q))

    def test_no_shape_accepts_a_path_a_variable_a_quote_or_an_option_like_value(self):
        always = ("a/b", "/x", "~/x", "a\\b", "$(FOO)", "$(X:default=a)", "@x", '"x', "`x`", "$(X)x", "")
        for name, sh in sorted(xc.VALUE_SHAPES.items()):
            for val in always:
                if val == "" and not sh.cmd:
                    continue  # an empty Info.plist string is normal
                with self.subTest(name=name, value=val):
                    self.assertFalse(xc.shape_ok(name, val))
            if sh.cmd:
                for val in ("..", "a..b", "-x", "--config=x", "../x"):
                    with self.subTest(name=name, value=val):
                        self.assertFalse(xc.shape_ok(name, val))

    def test_exact_optimization_levels_and_the_other_enumerations(self):
        good = {"SWIFT_OPTIMIZATION_LEVEL": ("-Onone", "-O", "-Osize", "-Owholemodule"),
                "GCC_OPTIMIZATION_LEVEL": ("0", "1", "2", "3", "s", "fast", "z"),
                "DEBUG_INFORMATION_FORMAT": ("dwarf", "dwarf-with-dsym"), "ONLY_ACTIVE_ARCH": ("YES", "NO"),
                "SWIFT_STRICT_CONCURRENCY": ("minimal", "targeted", "complete"),
                "CLANG_WARN_COMMA": ("YES", "NO", "YES_ERROR", "YES_AGGRESSIVE")}
        bad = {"SWIFT_OPTIMIZATION_LEVEL": ("-Ounchecked", "-Onone -O", "-o", "onone", "-ONONE"),
               "GCC_OPTIMIZATION_LEVEL": ("4", "S", "-O2", "fastest", "01"),
               "DEBUG_INFORMATION_FORMAT": ("stabs", "DWARF"),
               "ONLY_ACTIVE_ARCH": ("yes", "Y", "1", "YES_ERROR", "true"),
               "SWIFT_STRICT_CONCURRENCY": ("strict", "Complete"),
               "CLANG_WARN_COMMA": ("yes", "ERROR", "NO NO")}
        bad["SWIFT_OPTIMIZATION_LEVEL"] = ("-Ounchecked", "-Onone -O", "-o", "onone", "-ONONE")
        bad["DEBUG_INFORMATION_FORMAT"] = ("stabs", "DWARF")
        for name, vals in good.items():
            for v in vals:
                with self.subTest(name=name, value=v):
                    p, q = both_codes(name, v)
                    self.assertEqual((p, q), (set(), set()))
        for name, vals in bad.items():
            for v in vals:
                with self.subTest(name=name, value=v):
                    p, q = both_codes(name, v)
                    self.assertIn("S-XC-001", p)
                    self.assertIn("S-XC-001", q)

    def test_option_and_search_path_values_on_names_that_reach_a_command_line_are_S_XC_000(self):
        values = ("-I/tmp/mods", "-Fsomewhere", "-L/tmp/x", "-lEvil", "-Ounchecked", "-Xcc", "-vfsoverlay", "-Xllvm",
                  "-disable-sandbox", "-resource-dir", "-driver-use-frontend-path", "-I$(SRCROOT)/Mods", "-I../x")
        for name in ("SWIFT_OPTIMIZATION_LEVEL", "GCC_OPTIMIZATION_LEVEL", "SWIFT_COMPILATION_MODE",
                     "DEBUG_INFORMATION_FORMAT", "SWIFT_VERSION", "ONLY_ACTIVE_ARCH"):
            for v in values:
                with self.subTest(name=name, value=v):
                    p, q = both_codes(name, v)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_values_that_miss_the_shape_but_cannot_be_an_option_or_a_path_are_S_XC_001_only(self):
        for name, v in (("SWIFT_VERSION", "five"), ("SWIFT_VERSION", "5.0.1"), ("MARKETING_VERSION", "1.2.3.4.5"),
                        ("MACOSX_DEPLOYMENT_TARGET", "latest"), ("PRODUCT_MODULE_NAME", "Foo Bar"),
                        ("PRODUCT_MODULE_NAME", "1Foo"), ("PRODUCT_BUNDLE_IDENTIFIER", "nodots"),
                        ("PRODUCT_BUNDLE_IDENTIFIER", "com.exa_mple.x"), ("GCC_C_LANGUAGE_STANDARD", "gnu18"),
                        ("INFOPLIST_KEY_LSApplicationCategoryType", "other"),
                        ("INFOPLIST_KEY_NSPrincipalClass", "A.B C"), ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "1X"),
                        ("MTL_ENABLE_DEBUG_INFO", "MAYBE")):
            with self.subTest(name=name, value=v):
                p, q = both_codes(name, v)
                self.assertEqual(p, {"S-XC-001"}, (name, p))
                self.assertEqual(q, {"S-XC-001"}, (name, q))

    def test_names_do_not_accept_slashes_or_dot_dot_parts(self):
        for name in ("PRODUCT_NAME", "PRODUCT_MODULE_NAME", "PRODUCT_BUNDLE_IDENTIFIER", "TEST_TARGET_NAME",
                     "ASSETCATALOG_COMPILER_APPICON_NAME"):
            for v in ("../../../../tmp/out", "a/b", "..", "/tmp/out", "~/x"):
                with self.subTest(name=name, value=v):
                    p, q = both_codes(name, v)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_variable_forms_in_the_name_settings(self):
        for name, v in (("PRODUCT_NAME", "$(TARGET_NAME)"), ("PRODUCT_NAME", "$(inherited)"),
                        ("PRODUCT_MODULE_NAME", "$(PRODUCT_NAME:c99extidentifier)"),
                        ("PRODUCT_BUNDLE_IDENTIFIER", "io.example.$(PRODUCT_NAME:rfc1034identifier)"),
                        ("INFOPLIST_KEY_CFBundleDisplayName", "$(PRODUCT_NAME)"),
                        ("INFOPLIST_KEY_NSHumanReadableCopyright", "(c) $(PRODUCT_NAME)"),
                        ("SWIFT_OPTIMIZATION_LEVEL", "$(inherited)"), ("SWIFT_VERSION", "$(inherited)")):
            with self.subTest(name=name, value=v):
                p, q = both_codes(name, v)
                self.assertEqual((p, q), (set(), set()))
        # Round 8: the bare target-name form moved here from the clean list above (bundle id).
        for name, v in (("SWIFT_VERSION", "$(TARGET_NAME)"), ("SWIFT_OPTIMIZATION_LEVEL", "$(PRODUCT_NAME)"),
                        ("PRODUCT_BUNDLE_IDENTIFIER", "io.example.$(TARGET_NAME)"),
                        ("PRODUCT_NAME", "$(DEVELOPER_DIR)"), ("PRODUCT_MODULE_NAME", "$(SRCROOT)"),
                        ("PRODUCT_NAME", "$(FOO)"), ("MARKETING_VERSION", "${inherited}x")):
            with self.subTest(name=name, value=v, kind="not a shape"):
                p, q = both_codes(name, v)
                self.assertIn("S-XC-001", p)
                self.assertIn("S-XC-001", q)

    def test_an_apostrophe_is_plain_text_in_the_info_plist_strings_and_a_finding_in_product_name(self):
        for name, v in (("INFOPLIST_KEY_NSHumanReadableCopyright", "(c) O'Brien"),
                        ("INFOPLIST_KEY_CFBundleDisplayName", "Tom's App")):
            with self.subTest(name=name):
                p, q = both_codes(name, v)
                self.assertEqual((p, q), (set(), set()))
        for v in ("Tom's", "O'Brien"):
            with self.subTest(name="PRODUCT_NAME", value=v):
                p, q = both_codes("PRODUCT_NAME", v)
                self.assertEqual((p, q), ({"S-XC-001"}, {"S-XC-001"}))
        for v in ('Tom"s', "Tom`s", "Tom\\s"):  # other quote characters stay S-XC-000 everywhere
            with self.subTest(value=v):
                self.assertIn("S-XC-000", both_codes("INFOPLIST_KEY_CFBundleDisplayName", v)[1])

    def test_text_names_accept_any_script_and_an_empty_info_plist_string(self):
        for v in ("இயல்", "IYAL (இயல்)", "Café Écrit", "Notes & Ideas"):
            with self.subTest(value=v):
                self.assertEqual(both_codes("INFOPLIST_KEY_CFBundleDisplayName", v)[0], set())
                self.assertEqual(both_codes("PRODUCT_NAME", v)[0], set())
        self.assertEqual(pbx_codes(app(("INFOPLIST_KEY_NSHumanReadableCopyright", '""')))[0], set())
        self.assertEqual(cfg_codes('INFOPLIST_KEY_NSHumanReadableCopyright = ""\n')[0], set())

    def test_list_values_are_checked_element_by_element(self):
        ok = pbx_codes(app(("SWIFT_ACTIVE_COMPILATION_CONDITIONS", '("$(inherited)", DEBUG, )')))[0]
        self.assertEqual(ok, set())
        for lst in ('("-Onone", "-I/tmp/x", )', '("-Onone", "-Ounchecked", )'):
            with self.subTest(value=lst):
                self.assertIn("S-XC-000", pbx_codes(app(("SWIFT_OPTIMIZATION_LEVEL", lst)))[0])
        # Round 8: a single-value name accepts a string only, so a list misses the shape even when every element fits.
        self.assertEqual(pbx_codes(app(("SWIFT_VERSION", '("5.0", "6.0", )')))[0], {"S-XC-001"})
        self.assertIn("S-XC-001", pbx_codes(app(("SWIFT_VERSION", '("5.0", "six", )')))[0])
        self.assertIn("S-XC-001", pbx_codes(app(("SWIFT_VERSION", "()")))[0])

    def test_a_setting_that_goes_from_a_bad_shape_to_a_good_one_is_a_change(self):
        head = app(("SWIFT_VERSION", '"6.0"'))
        base = app(("SWIFT_VERSION", '"six"'))
        self.assertEqual(pbx_codes(head, base)[0], {"S-XC-001"})
        self.assertEqual(pbx_codes(base, head)[0], {"S-XC-001"})
        self.assertEqual(pbx_codes(head, head)[0], set())
        self.assertEqual(cfg_codes("SWIFT_VERSION = 6.0\n", "SWIFT_VERSION = six\n")[0], {"S-XC-001"})

    def test_conditions_and_other_case_keep_the_shape_rules(self):
        for k in ("SWIFT_OPTIMIZATION_LEVEL[sdk=macosx*]", "swift_optimization_level", "Swift_Optimization_Level"):
            with self.subTest(key=k):
                self.assertEqual(both_codes(k, "-Onone")[0], set())
                self.assertEqual(both_codes(k, "-Onone")[1], set())
                self.assertIn("S-XC-000", both_codes(k, "-I/tmp/mods")[0])
                self.assertIn("S-XC-000", both_codes(k, "-I/tmp/mods")[1])
                self.assertIn("S-XC-001", both_codes(k, "-Ounchecked")[0] | both_codes(k, "-Ounchecked")[1])


# ---------------------------------------------------------------------------------------------------------
class TestVariableReferences(unittest.TestCase):
    """Item 2: in EVERY setting a reference may expand to nothing, and an operator form is S-XC-000."""

    NAMES = ("SWIFT_OPTIMIZATION_LEVEL", "PRODUCT_MODULE_NAME", "SWIFT_VERSION", "OTHER_CFLAGS", "SOME_NEW_SETTING_X",
             "LD_RUNPATH_SEARCH_PATHS", "OTHER_LDFLAGS", "CODE_SIGN_IDENTITY", "PRODUCT_NAME")
    EMPTY_REFS = ("$(IYAL_NONE)@Config/opts", "${IYAL_NONE}@Config/opts", "$()@Config/opts",
                  "$(IYAL_NONE:default=@Config/opts)", "$(IYAL_NONE)--config=Config/x",
                  "a$(X)@b", "$(A$(B))@Config/c", "$$@Config/c", "$IYAL_NONE@Config/c", "@$(X)Config/opts",
                  "$(IYAL_NONE)'x", "$(IYAL_NONE)\\x")

    def test_references_that_expand_to_nothing_cannot_hide_a_dangerous_word(self):
        for key in self.NAMES:
            for val in self.EMPTY_REFS:
                if key == "CODE_SIGN_IDENTITY" and not val.startswith(("$(IYAL_NONE:", "$(A")):
                    continue  # free text: only the operator and variable rules apply
                if key == "PRODUCT_NAME" and "'" in val:
                    continue  # an apostrophe in a text name is left to the shape (S-XC-001)
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_references_with_a_condition_and_a_later_duplicate_line(self):
        self.assertIn("S-XC-000", cfg_codes("SWIFT_OPTIMIZATION_LEVEL[sdk=macosx*] = $()@Config/opts\n")[0])
        self.assertIn("S-XC-000", cfg_codes("SWIFT_OPTIMIZATION_LEVEL = -Onone\n"
                                            "SWIFT_OPTIMIZATION_LEVEL = $(IYAL_NONE:default=@a)\n")[0])
        head = app(("SWIFT_OPTIMIZATION_LEVEL[sdk=macosx*]", '"$(IYAL_NONE:default=@a)"'))
        self.assertIn("S-XC-000", pbx_codes(head)[0])

    def test_every_operator_form_is_S_XC_000(self):
        for op in ("$(X:default=a)", "$(X:identifier)", "$(X:quote)", "$(X:lower)", "${X:upper}", "$(X:standardizepath)",
                   "$(inherited:default=y)", "$(X:default=(a))", "$(X :default=a)", "$(PRODUCT_NAME:other)",
                   "$(PRODUCT_NAME:c99extidentifier:lower)"):
            for key in ("OTHER_CFLAGS", "SWIFT_VERSION", "SOME_NEW_SETTING_X"):
                with self.subTest(op=op, key=key):
                    p, q = both_codes(key, op)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_the_two_identifier_forms_and_the_normal_forms_still_work(self):
        for key, val in (("OTHER_LDFLAGS", "$(inherited)"), ("OTHER_LDFLAGS", "${inherited}"),
                         ("HEADER_SEARCH_PATHS", "$(SRCROOT)/Config/inc"),
                         ("TEST_HOST", "$(BUILT_PRODUCTS_DIR)/App.app/Contents/MacOS/App"),
                         ("SOME_NEW_SETTING_X", "$(TARGET_NAME)"), ("SOME_NEW_SETTING_X", "$(PRODUCT_NAME)"),
                         ("SOME_NEW_SETTING_X", "$(PRODUCT_NAME:c99extidentifier)"),
                         ("SOME_NEW_SETTING_X", "x.$(PRODUCT_NAME:rfc1034identifier)")):
            with self.subTest(key=key, value=val):
                p, q = both_codes(key, val)
                self.assertNotIn("S-XC-000", p)
                self.assertNotIn("S-XC-000", q)

    def test_an_at_inside_a_word_is_S_XC_000_in_every_setting(self):
        for key in ("OTHER_CFLAGS", "SOME_NEW_SETTING_X", "PRODUCT_NAME", "INFOPLIST_KEY_NSHumanReadableCopyright"):
            for val in ("a@b", "mail@example.invalid", "-x@y"):
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)


# ---------------------------------------------------------------------------------------------------------
class TestMachOTokens(R4Case):
    """Item 3: every path segment counts (leaf too); tokens only in four settings."""

    TOKENS = ("@rpath/x", "@executable_path/../Frameworks", "@loader_path/x")
    FOUR = ("LD_RUNPATH_SEARCH_PATHS", "LD_DYLIB_INSTALL_NAME", "DYLIB_INSTALL_NAME_BASE", "OTHER_LDFLAGS")

    def test_the_segment_check_counts_the_leaf(self):
        # Round 6 asserted that a top-level path named `rpath` (or `a/b/rpath`) is False. That was the bug: Git stores
        # a symlink as a leaf path, so a symlink named rpath hid the directory it points to. Both are True now.
        f = xc.macho_dir_present
        self.assertTrue(f(["rpath"]))
        self.assertTrue(f(["a/b/rpath"]))
        self.assertTrue(f(["A/Rpath/b.txt"]))
        self.assertTrue(f(["x/EXECUTABLE_PATH"]))
        self.assertTrue(f(["Loader_Path"]))
        self.assertFalse(f(["a/rpath.txt/b"]))
        self.assertFalse(f(["rpaths", "my_rpath/x", "a/b"]))
        self.assertFalse(f([]))

    def test_a_leaf_named_like_a_token_blocks_the_tokens_in_both_file_types(self):
        for leaf in ("rpath", "App/executable_path", "Frameworks/Loader_Path", "EXECUTABLE_PATH"):
            for key, val in (("LD_RUNPATH_SEARCH_PATHS", "@executable_path/../Frameworks"),
                             ("OTHER_LDFLAGS", "-Wl,-rpath,@rpath/x"),
                             ("LD_DYLIB_INSTALL_NAME", "@loader_path/x"), ("DYLIB_INSTALL_NAME_BASE", "@rpath/x")):
                with self.subTest(leaf=leaf, key=key):
                    p, q = both_codes(key, val, paths=[leaf])
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)
                    p2, q2 = both_codes(key, val)
                    self.assertNotIn("S-XC-000", p2)
                    self.assertNotIn("S-XC-000", q2)

    def test_the_tokens_are_allowed_only_in_four_settings(self):
        for key in self.FOUR:
            for val in self.TOKENS:
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertNotIn("S-XC-000", p)
                    self.assertNotIn("S-XC-000", q)
        for key in ("PRODUCT_NAME", "PRODUCT_MODULE_NAME", "SWIFT_OPTIMIZATION_LEVEL", "SWIFT_VERSION", "OTHER_CFLAGS",
                    "OTHER_SWIFT_FLAGS", "EXPORTED_SYMBOLS_FILE", "SOME_NEW_SETTING_X", "INFOPLIST_FILE"):
            for val in self.TOKENS:
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)
        p, q = both_codes("OTHER_CFLAGS", "-Wl,-rpath,@rpath/x")
        self.assertIn("S-XC-000", p)
        self.assertIn("S-XC-000", q)

    def test_a_bare_token_without_a_slash_stays_S_XC_000_everywhere_except_the_one_owner_exception(self):
        # XC-RPATH-001 (owner, 2026-12-19): exactly `DYLIB_INSTALL_NAME_BASE = @rpath` is allowed (S-XC-001 only, the
        # setting is not allow-listed). Every other pair below is unchanged and still S-XC-000.
        for tok in ("@rpath", "@executable_path", "@loader_path"):
            for key in ("DYLIB_INSTALL_NAME_BASE", "LD_RUNPATH_SEARCH_PATHS", "OTHER_LDFLAGS", "PRODUCT_NAME"):
                with self.subTest(key=key, token=tok):
                    p, q = both_codes(key, tok)
                    if (key, tok) == ("DYLIB_INSTALL_NAME_BASE", "@rpath"):
                        self.assertEqual((p, q), ({"S-XC-001"}, {"S-XC-001"}))
                        continue
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_a_symlink_in_the_git_tree_blocks_an_unchanged_template_value_through_the_whole_gate(self):
        head = app(("LD_RUNPATH_SEARCH_PATHS", '("$(inherited)", "@executable_path/../Frameworks")'))
        sb, base = self.project(head)
        clean = sb.run(["static", "--base", base])
        self.assertLacks(clean, "S-XC-000", "S-XC-001")
        sb.write("Config/opts.args", "-fno-x\n")
        os.symlink("Config", sb.repo / "executable_path")
        sb.write("Frameworks", "-fuse-ld=/tmp/evil-ld.invalid\n")
        sb.commit_all("plant")
        p = sb.run(["static", "--base", base])
        self.assertHas(p, "S-XC-000")

    def test_a_symlink_named_rpath_blocks_the_token_in_an_xcconfig_through_the_whole_gate(self):
        sb, base = self.project(extra={CFG: "OTHER_LDFLAGS = -Wl,-rpath,@rpath/Frameworks\n"})
        self.assertLacks(sb.run(["static", "--base", base]), "S-XC-000")
        os.symlink("Config", sb.repo / "rpath")
        sb.commit_all("plant")
        self.assertHas(sb.run(["static", "--base", base]), "S-XC-000")


# ---------------------------------------------------------------------------------------------------------
GROUP = ("\t\t{g} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = ({kids});\n\t\t\tpath = \"{gp}\";\n"
         "\t\t\tsourceTree = \"{tree}\";\n\t\t}};\n")
FILE = "\t\t{r} = {{\n\t\t\tisa = PBXFileReference;\n\t\t\tpath = \"{fp}\";\n\t\t\tsourceTree = \"{tree}\";\n\t\t}};\n"
ANCHOR_GROUP = ("\t\t{g} = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n\t\t\tpath = \"{gp}\";\n"
                "\t\t\tsourceTree = \"{tree}\";\n\t\t}};\n")


def anchored(rel, group_path="Config", tree="<group>"):
    """(project text whose configuration C101 names its xcconfig as anchor + relative path, plain project)."""
    plain = insert_objects(pbx(), ANCHOR_GROUP.format(g=oid("G001"), gp=group_path, tree=tree))
    attr = (f"baseConfigurationReferenceAnchor = {oid('G001')};\n\t\t\tbaseConfigurationReferenceRelativePath = "
            f"\"{rel}\";")
    return add_config_attr(plain, "C101", attr), plain


def referenced(file_path, group_path="Config", group_tree="<group>", file_tree="<group>"):
    """(project text with baseConfigurationReference below a group, the same without the reference)."""
    objs = (GROUP.format(g=oid("G001"), kids=oid("R001"), gp=group_path, tree=group_tree)
            + FILE.format(r=oid("R001"), fp=file_path, tree=file_tree))
    plain = insert_objects(pbx(), objs)
    return add_config_attr(plain, "C101", f"baseConfigurationReference = {oid('R001')};"), plain


def chain(n, tree="<group>"):
    """A chain of n groups (path a) with a file reference x.xcconfig at the end, and a plain project."""
    objs = ""
    for i in range(n):
        kid = oid(f"H{i + 1:05d}") if i + 1 < n else oid("R001")
        objs += GROUP.format(g=oid(f"H{i:05d}"), kids=kid, gp="a", tree=tree)
    objs += FILE.format(r=oid("R001"), fp="x.xcconfig", tree="<group>")
    plain = insert_objects(pbx(), objs)
    return add_config_attr(plain, "C101", f"baseConfigurationReference = {oid('R001')};"), plain


class TestBaseConfiguration(unittest.TestCase):
    """Item 4 and item 6: the resolution chain, tracked files, depth and run time."""

    def codes(self, head, plain, paths=()):
        return pbx_codes(head, plain, paths)[0]

    def test_normal_references_in_both_forms_are_S_XC_003_when_the_xcconfig_is_tracked(self):
        for head, plain in (anchored("App.xcconfig"), referenced("App.xcconfig")):
            c = self.codes(head, plain, [XCC_PATH])
            self.assertEqual(c, {"S-XC-003"})
            self.assertEqual(self.codes(head, head, [XCC_PATH]), set())

    def test_an_xcconfig_that_is_not_tracked_is_S_XC_000_in_both_forms(self):
        for head, plain in (anchored("App.xcconfig"), referenced("App.xcconfig"), anchored("not-tracked/x.xcconfig"),
                            referenced("not-tracked/x.xcconfig")):
            with self.subTest():
                self.assertIn("S-XC-000", self.codes(head, plain, ["App/Config/Other.xcconfig"]))
        head, plain = referenced("App.xcconfig")
        self.assertIn("S-XC-000", self.codes(head, plain, ["Config/App.xcconfig"]))  # wrong directory (SRCROOT is App)
        self.assertEqual(self.codes(head, plain, ["APP/config/app.XCCONFIG"]), {"S-XC-003"})  # macOS is case-blind

    def test_other_source_trees_on_the_chain_are_S_XC_000_in_both_forms(self):
        for tree in ("TREE2", "$(HOME)", "BUILT_PRODUCTS_DIR", "<absolute>", "SDKROOT", "DEVELOPER_DIR", "GROUP2",
                     "PROJECT_DIR", "SRCROOT"):
            with self.subTest(tree=tree, form="anchor group"):
                self.assertIn("S-XC-000", self.codes(*anchored("x.xcconfig", tree=tree), [XCC_PATH]))
            with self.subTest(tree=tree, form="group of reference"):
                self.assertIn("S-XC-000", self.codes(*referenced("x.xcconfig", group_tree=tree), [XCC_PATH]))
            with self.subTest(tree=tree, form="file reference"):
                self.assertIn("S-XC-000", self.codes(*referenced("x.xcconfig", file_tree=tree), [XCC_PATH]))

    def test_source_root_is_accepted_on_the_chain(self):
        head, plain = referenced("Config/App.xcconfig", file_tree="SOURCE_ROOT")
        self.assertEqual(self.codes(head, plain, [XCC_PATH]), {"S-XC-003"})

    def test_a_dollar_in_any_path_part_is_S_XC_000_in_both_forms(self):
        for rel in ("$(HOME)/x.xcconfig", "$(DERIVED_DATA_DIR)/x.xcconfig", "a$(X)/x.xcconfig", "$X/x.xcconfig",
                    "x$.xcconfig"):
            with self.subTest(rel=rel):
                self.assertIn("S-XC-000", self.codes(*anchored(rel), [XCC_PATH, "App/Config/" + rel]))
        for gp in ("$(HOME)", "a$(X)", "$$"):
            with self.subTest(group=gp):
                self.assertIn("S-XC-000", self.codes(*anchored("x.xcconfig", group_path=gp), [XCC_PATH]))
                self.assertIn("S-XC-000", self.codes(*referenced("x.xcconfig", group_path=gp), [XCC_PATH]))
        self.assertIn("S-XC-000", self.codes(*referenced("$(SRCROOT)/x.xcconfig"), [XCC_PATH]))

    def test_a_group_chain_deeper_than_the_limit_is_S_XC_000(self):
        self.assertEqual(xc.MAX_GROUP_DEPTH, 64)
        deep_path = "App/" + "/".join(["a"] * 66) + "/x.xcconfig"
        self.assertIn("S-XC-000", self.codes(*chain(66), [deep_path]))
        ok_path = "App/" + "/".join(["a"] * 40) + "/x.xcconfig"
        self.assertEqual(self.codes(*chain(40), [ok_path]), {"S-XC-003"})

    def test_a_deep_chain_with_many_configurations_is_scanned_in_a_few_seconds(self):
        n_groups = n_cfg = 16000  # the shape of the round 6 review: it took 284 s
        objs = ""
        for i in range(n_groups):
            kid = oid(f"H{i + 1:05d}") if i + 1 < n_groups else oid("R001")
            objs += GROUP.format(g=oid(f"H{i:05d}"), kids=kid, gp="a", tree="<group>")
        objs += FILE.format(r=oid("R001"), fp="x.xcconfig", tree="<group>")
        for j in range(n_cfg):
            objs += (f"\t\tC{j:08d}0000000000000000 = {{\n\t\t\tisa = XCBuildConfiguration;\n"
                     f"\t\t\tbaseConfigurationReference = {oid('R001')};\n\t\t\tbuildSettings = {{\n\t\t\t}};\n"
                     f"\t\t\tname = N{j};\n\t\t}};\n")
        text = insert_objects(pbx(), objs).encode()
        t0 = time.monotonic()
        found = xc.scan({PBX: text}, {PBX: text}, all_paths=[PBX])
        took = time.monotonic() - t0
        self.assertLess(took, 20.0, f"{took:.1f} s")
        self.assertIn("S-XC-000", codes_of(found))

    def test_resolve_path_is_cached_per_object(self):
        head, _ = referenced("App.xcconfig")
        model = xc.Model(xc.parse_pbxproj(head.encode()))
        first = model.resolve_path(oid("R001"))
        self.assertEqual(first, "Config/App.xcconfig")
        model.objs = {}  # a second walk would find nothing: the cached value must be returned
        self.assertEqual(model.resolve_path(oid("R001")), first)


# ---------------------------------------------------------------------------------------------------------
class TestSigningSelection(unittest.TestCase):
    """Item 5: the team and the provisioning profile are change-watched like the other signing settings."""

    def test_not_on_the_allow_list(self):
        for name in ("DEVELOPMENT_TEAM", "PROVISIONING_PROFILE_SPECIFIER"):
            self.assertNotIn(name, xc.ALLOWED_SETTINGS)
            self.assertNotIn(name, xc.VALUE_SHAPES)

    def test_new_changed_and_removed_are_S_XC_003_in_both_file_types(self):
        for key, val in (("DEVELOPMENT_TEAM", "ZZZZZ99999"), ("PROVISIONING_PROFILE_SPECIFIER", "Some Dev Profile"),
                         ("development_team", "ZZZZZ99999"), ("DEVELOPMENT_TEAM[sdk=macosx*]", "ZZZZZ99999")):
            with self.subTest(key=key):
                head = app((pbx_key(key), f'"{val}"'))
                self.assertEqual(pbx_codes(head)[0], {"S-XC-003"})
                self.assertEqual(pbx_codes(head, app((pbx_key(key), '"OTHER"')))[0], {"S-XC-003"})
                self.assertEqual(pbx_codes(BASE_PBX, head)[0], {"S-XC-003"})
                self.assertEqual(pbx_codes(head, head)[0], set())
                self.assertEqual(cfg_codes(f"{key} = {val}\n")[0], {"S-XC-003"})
                self.assertEqual(cfg_codes(f"{key} = {val}\n", f"{key} = OTHER\n")[0], {"S-XC-003"})


# ---------------------------------------------------------------------------------------------------------
class TestSettingKeysAndCase(unittest.TestCase):
    """Item 7: pbxproj setting keys have a fixed shape; the state checks read names without regard to case."""

    def test_odd_keys_are_S_XC_000(self):
        for key in ("PRODUCT_NAME[sdk=macosx*]OTHER_LDFLAGS", "PRODUCT_NAME[sdk=*]=x;OTHER_LDFLAGS",
                    "PRODUCT_NAME[sdk=macosx*]\\nOTHER_LDFLAGS", "PRODUCT_NAME [sdk=*]", "1BAD", "A-B", "A B",
                    "PRODUCT_NAME[", "PRODUCT_NAME[sdk=\\n*]", "PRODUCT_NAME]", "[sdk=*]"):
            with self.subTest(key=key):
                head = app((f'"{key}"', '"x"'))
                self.assertIn("S-XC-000", pbx_codes(head)[0])

    def test_normal_keys_stay_clean(self):
        for key in ("PRODUCT_NAME[sdk=macosx*]", "PRODUCT_NAME[arch=arm64][sdk=*]", "_X1", "PRODUCT_NAME[sdk=*][arch=*]"):
            with self.subTest(key=key):
                head = app((f'"{key}"', '"x"'))
                self.assertNotIn("S-XC-000", pbx_codes(head)[0])

    def test_runtime_exception_and_sandbox_names_are_read_without_case_in_the_project_file(self):
        for key, val in (("runtime_exception_allow_jit", "YES"), ("Runtime_Exception_Disable_Library_Validation", "YES"),
                         ("enable_app_sandbox", "NO"), ("Enable_App_Sandbox[sdk=macosx*]", "NO")):
            with self.subTest(key=key):
                p, q = both_codes(key, val)
                self.assertIn("S-XC-004", p)
                self.assertIn("S-XC-004", q)
        for key, val in (("RUNTIME_EXCEPTION_ALLOW_JIT", "NO"), ("runtime_exception_allow_jit", "NO"),
                         ("enable_app_sandbox", "YES")):
            with self.subTest(key=key, value=val, kind="not weakened"):
                self.assertNotIn("S-XC-004", both_codes(key, val)[0])

    def test_state_names_with_an_odd_value_get_the_state_finding_only(self):
        # These names are read by their own state checks, which already flag every value outside YES / NO /
        # $(inherited); a shape failure would only add a second finding for the same line.
        head = pbx(project_settings=(("SDKROOT", "macosx"), ("ENABLE_HARDENED_RUNTIME", '"NO "')))
        c, found = pbx_codes(head, pbx())
        self.assertIn("S-XC-003", c)
        self.assertNotIn("S-XC-001", c, text_of(found))
        c, _ = pbx_codes(app(("ENABLE_APP_SANDBOX", "maybe")))
        self.assertEqual(c, {"S-XC-004"})
        c, _ = pbx_codes(app(("RUNTIME_EXCEPTION_ALLOW_JIT", "maybe")))
        self.assertEqual(c, {"S-XC-004"})
        for v in ("-I/tmp/x", "@a"):  # the S-XC-000 value rules still apply
            self.assertIn("S-XC-000", pbx_codes(app(("ENABLE_APP_SANDBOX", f'"{v}"')))[0])

    def test_the_hardened_runtime_and_entitlement_file_names_are_read_without_case(self):
        p, _ = both_codes("enable_hardened_runtime", "NO")
        self.assertIn("S-XC-003", p)
        p, _ = both_codes("code_sign_entitlements", "/tmp/x.entitlements")
        self.assertIn("S-XC-000", p)
        self.assertIn("S-XC-000", cfg_codes("code_sign_entitlements = /tmp/x.entitlements\n")[0])


# ---------------------------------------------------------------------------------------------------------
PROJ_REF = ("\t\t{pg} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = ();\n\t\t\tname = Products;\n"
            "\t\t\tsourceTree = \"<group>\";\n\t\t}};\n"
            "\t\t{r} = {{\n\t\t\tisa = PBXFileReference;\n\t\t\tlastKnownFileType = \"wrapper.pb-project\";\n"
            "\t\t\tpath = \"{fp}\";\n\t\t\tsourceTree = \"{tree}\";\n\t\t}};\n")


def with_project_ref(path, tree="<group>"):
    text = insert_objects(pbx(), PROJ_REF.format(pg=oid("P001"), r=oid("R002"), fp=path, tree=tree))
    return swap(text, "isa = PBXProject;\n", f"isa = PBXProject;\n\t\t\tprojectReferences = (\n\t\t\t\t{{\n"
                f"\t\t\t\t\tProductGroup = {oid('P001')};\n\t\t\t\t\tProjectRef = {oid('R002')};\n\t\t\t\t}},\n\t\t\t);\n")


class TestCrossProjectReferences(unittest.TestCase):
    def test_a_new_reference_to_a_project_inside_the_repository_is_S_XC_001(self):
        head = with_project_ref("Other/Other.xcodeproj")
        c, found = pbx_codes(head, pbx())
        self.assertEqual(c, {"S-XC-001"}, text_of(found))
        self.assertIn("cross-project reference", text_of(found))
        self.assertEqual(pbx_codes(head, head)[0], set())

    def test_a_changed_path_is_a_change_and_removal_is_not_a_finding(self):
        a, b = with_project_ref("Other/Other.xcodeproj"), with_project_ref("Else/Other.xcodeproj")
        self.assertEqual(pbx_codes(b, a)[0], {"S-XC-001"})
        self.assertEqual(pbx_codes(pbx(), a)[0], set())

    def test_absolute_outside_and_variable_paths_are_S_XC_000(self):
        for path, tree in (("/tmp/Other.xcodeproj", "<absolute>"), ("/tmp/Other.xcodeproj", "<group>"),
                           ("../Other/Other.xcodeproj", "<group>"), ("a/../../Other.xcodeproj", "<group>"),
                           ("~/Other.xcodeproj", "<group>"), ("$(HOME)/Other.xcodeproj", "<group>"),
                           ("Other.xcodeproj", "TREE2"), ("Other.xcodeproj", "BUILT_PRODUCTS_DIR")):
            with self.subTest(path=path, tree=tree):
                self.assertIn("S-XC-000", pbx_codes(with_project_ref(path, tree), pbx())[0])

    def test_a_project_reference_without_a_readable_object_is_S_XC_000(self):
        text = swap(pbx(), "isa = PBXProject;\n", "isa = PBXProject;\n\t\t\tprojectReferences = ( { ProductGroup = "
                    "X; ProjectRef = " + oid("R999") + "; }, );\n")
        self.assertIn("S-XC-000", pbx_codes(text, pbx())[0])
        text = swap(pbx(), "isa = PBXProject;\n", "isa = PBXProject;\n\t\t\tprojectReferences = x;\n")
        self.assertIn("S-XC-000", pbx_codes(text, pbx())[0])


# ---------------------------------------------------------------------------------------------------------
class TestRealProjectAndTemplateStayClean(unittest.TestCase):
    """The allow-listed lines of a standard new-project template and of the real project give no finding."""

    TEMPLATE = (
        ("ASSETCATALOG_COMPILER_APPICON_NAME", "AppIcon"), ("ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME", "AccentColor"),
        ("CLANG_ANALYZER_NONNULL", "YES"), ("CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION", "YES_AGGRESSIVE"),
        ("CLANG_CXX_LANGUAGE_STANDARD", "gnu++20"), ("CLANG_ENABLE_MODULES", "YES"), ("CLANG_ENABLE_OBJC_ARC", "YES"),
        ("CLANG_ENABLE_OBJC_WEAK", "YES"), ("CLANG_WARN_DIRECT_OBJC_ISA_USAGE", "YES_ERROR"),
        ("CLANG_WARN_OBJC_ROOT_CLASS", "YES_ERROR"), ("CLANG_WARN_UNGUARDED_AVAILABILITY", "YES_AGGRESSIVE"),
        ("COMBINE_HIDPI_IMAGES", "YES"), ("COPY_PHASE_STRIP", "NO"), ("CURRENT_PROJECT_VERSION", "1"),
        ("DEAD_CODE_STRIPPING", "YES"), ("DEBUG_INFORMATION_FORMAT", "dwarf-with-dsym"),
        ("ENABLE_HARDENED_RUNTIME", "YES"), ("ENABLE_NS_ASSERTIONS", "NO"), ("ENABLE_PREVIEWS", "YES"),
        ("ENABLE_STRICT_OBJC_MSGSEND", "YES"), ("ENABLE_TESTABILITY", "YES"), ("GCC_C_LANGUAGE_STANDARD", "gnu17"),
        ("GCC_DYNAMIC_NO_PIC", "NO"), ("GCC_NO_COMMON_BLOCKS", "YES"), ("GCC_OPTIMIZATION_LEVEL", "0"),
        ("GCC_WARN_64_TO_32_BIT_CONVERSION", "YES"), ("GCC_WARN_ABOUT_RETURN_TYPE", "YES_ERROR"),
        ("GCC_WARN_UNINITIALIZED_AUTOS", "YES_AGGRESSIVE"), ("GENERATE_INFOPLIST_FILE", "YES"),
        ("INFOPLIST_KEY_NSHumanReadableCopyright", '""'), ("INFOPLIST_KEY_LSApplicationCategoryType",
                                                           "public.app-category.developer-tools"),
        ("LOCALIZATION_PREFERS_STRING_CATALOGS", "YES"), ("MACOSX_DEPLOYMENT_TARGET", "15.0"),
        ("MARKETING_VERSION", "1.0"), ("MTL_ENABLE_DEBUG_INFO", "INCLUDE_SOURCE"), ("MTL_FAST_MATH", "YES"),
        ("ONLY_ACTIVE_ARCH", "YES"), ("PRODUCT_BUNDLE_IDENTIFIER", "io.example.App"), ("PRODUCT_NAME", "$(TARGET_NAME)"),
        ("STRING_CATALOG_GENERATE_SYMBOLS", "YES"), ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "DEBUG $(inherited)"),
        ("SWIFT_APPROACHABLE_CONCURRENCY", "YES"), ("SWIFT_COMPILATION_MODE", "wholemodule"),
        ("SWIFT_DEFAULT_ACTOR_ISOLATION", "MainActor"), ("SWIFT_EMIT_LOC_STRINGS", "YES"),
        ("SWIFT_OPTIMIZATION_LEVEL", "-Onone"), ("SWIFT_VERSION", "5.0"), ("VALIDATE_PRODUCT", "YES"))

    def test_template_settings_in_both_file_types(self):
        for key, val in self.TEMPLATE:
            with self.subTest(key=key):
                quoted = val if val.startswith('"') else f'"{val}"'
                self.assertEqual(pbx_codes(app((key, quoted)))[0], set(), key)
                want = {"S-XC-003"} if key == "ENABLE_HARDENED_RUNTIME" else set()  # state finding in an xcconfig
                self.assertEqual(cfg_codes(f"{key} = {val}\n")[0], want, key)

    def test_the_template_runpath_stays_a_finding_not_a_hard_error(self):
        head = app(("LD_RUNPATH_SEARCH_PATHS", '("$(inherited)", "@executable_path/../Frameworks")'))
        self.assertEqual(pbx_codes(head)[0], {"S-XC-001"})

    def test_the_real_project_gives_the_same_findings_and_nothing_for_allowed_lines(self):
        # A copy of the project, scheme and entitlements of origin/m0/xcode-ci-f (commit in SOURCE_COMMIT.txt), stored
        # with a .txt suffix so the gate does not scan them as project files of this repository.
        fx = REPO / "Tests" / "Gate" / "data" / "real-project"
        names = {"Apps/macOS/IYAL.xcodeproj/project.pbxproj": "project.pbxproj.txt",
                 "Apps/macOS/IYAL.xcodeproj/xcshareddata/xcschemes/IYAL.xcscheme": "IYAL.xcscheme.txt",
                 "Apps/macOS/IYAL/IYAL.entitlements": "IYAL.entitlements.txt"}
        files = {p: (fx / n).read_bytes() for p, n in names.items()}
        paths = sorted(files) + ["README.md"]
        empty = xc.scan(files, {}, all_paths=paths)
        # Round 8: three more S-XC-001 findings against an empty base (the three new target names, XC-ALLOW-001).
        self.assertEqual(len(empty), 17, text_of(empty))
        self.assertEqual(sorted(x.code for x in empty), ["S-XC-001"] * 7 + ["S-XC-003"] * 8 + ["S-XC-004"] * 2)
        self.assertEqual(xc.scan(files, files, all_paths=paths), [])
        names_text = " ".join(x.message for x in empty)
        for shape_name in ("MARKETING_VERSION", "SWIFT_VERSION", "PRODUCT_NAME", "MACOSX_DEPLOYMENT_TARGET",
                           "DEVELOPMENT_TEAM", "PRODUCT_BUNDLE_IDENTIFIER"):
            self.assertNotIn(shape_name, names_text)



# ---------------------------------------------------------------------------------------------------------
class TestReviewedForms(R4Case):
    """The exact forms named in the round 6 reviews, in both file types and through the whole gate."""

    FORMS = (("PRODUCT_MODULE_NAME", "$(NOPE:default=@Config/opts)"), ("SWIFT_OPTIMIZATION_LEVEL", "$(X:default=@a)"),
             ("SWIFT_OPTIMIZATION_LEVEL", "@rpath/x"), ("SWIFT_VERSION", "$(X:default=@a)"),
             ("SWIFT_OPTIMIZATION_LEVEL", "-I/tmp/mods"), ("SWIFT_OPTIMIZATION_LEVEL", "-Fsomewhere"),
             ("PRODUCT_MODULE_NAME", "@rpath/opts"), ("PRODUCT_NAME", "../../../../tmp/out"),
             ("SWIFT_OPTIMIZATION_LEVEL", "$(IYAL_NONE)@Config/opts"), ("PRODUCT_MODULE_NAME", "$()@Config/opts"),
             ("SWIFT_VERSION", "${IYAL_NONE}@Config/opts"), ("SWIFT_VERSION", "$(IYAL_NONE)--config=Config/x"),
             ("PRODUCT_MODULE_NAME", "$(IYAL_NONE:default=@Config/opts)"))

    def test_each_form_is_S_XC_000_through_the_scan_in_both_file_types(self):
        for key, val in self.FORMS:
            with self.subTest(key=key, value=val):
                p, q = both_codes(key, val, paths=["rpath"])
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)

    def test_a_symlink_named_like_a_token_with_the_unchanged_runpath_value(self):
        for leaf in ("rpath", "App/rpath", "executable_path", "loader_path"):
            with self.subTest(leaf=leaf):
                val = '("$(inherited)", "@executable_path/../Frameworks")'
                self.assertEqual(pbx_codes(app(("LD_RUNPATH_SEARCH_PATHS", val)), app(("LD_RUNPATH_SEARCH_PATHS", val)))[0],
                                 set())
                self.assertIn("S-XC-000", pbx_codes(app(("LD_RUNPATH_SEARCH_PATHS", val)),
                                                    app(("LD_RUNPATH_SEARCH_PATHS", val)), paths=[leaf])[0])

    def test_the_condition_form_and_a_later_line_in_the_whole_gate(self):
        sb, base = self.project(extra={CFG: "SWIFT_OPTIMIZATION_LEVEL = -Onone\n"})
        p = self.change(sb, base, CFG, "SWIFT_OPTIMIZATION_LEVEL = -Onone\nSWIFT_OPTIMIZATION_LEVEL[sdk=macosx*] = "
                                      "$()@Config/opts\n")
        self.assertHas(p, "S-XC-000")
        sb, base = self.project(extra={CFG: "SWIFT_OPTIMIZATION_LEVEL = -Onone\n"})
        p = self.change(sb, base, CFG, "SWIFT_OPTIMIZATION_LEVEL = -Onone\nSWIFT_OPTIMIZATION_LEVEL = "
                                      "$(IYAL_NONE:default=@Config/opts)\n")
        self.assertHas(p, "S-XC-000")

    def test_decision_log_status_forms_from_the_review_stay_not_accepted(self):
        import sys
        sys.path.insert(0, str(REPO / "tooling" / "spec"))
        try:
            import gate
        finally:
            sys.path.pop(0)
        for cell in ("ACCEPTED (reversed by owner)", "ACCEPTED (rescinded)", "ACCEPTED (overruled 2026-12-08)",
                     "ACCEPTED (tentative)", "ACCEPTED (owner, 2026-02-30)", "ACCEPTED (owner,  2026-12-08)"):
            with self.subTest(cell=cell):
                self.assertFalse(gate._status_accepted(cell))
        # A date after today is still accepted: documented as a known limit in GATE-OD-001-XCODE-CHECK.md (a wall
        # clock would make the gate non-deterministic; the owner decision text is read at the base commit).


if __name__ == "__main__":
    unittest.main()
