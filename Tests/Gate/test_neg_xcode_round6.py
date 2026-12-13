"""Black-box tests for the round 6 fixes of the Xcode checks (GATE-OD-001, re-review of 522cc52).

Groups: the allow-list of build-setting names (XC-ALLOW-001), words that start with @ in every setting, base
configuration paths given as anchor + relative path, unknown keys of a build configuration, project root keys,
input size and run time, the decision-log Status note allow-list, per-file settings shape, the allow-list itself.

Most cases call the scan functions directly (fast); a few run the whole gate in a sandbox. Hostile inputs are built
at runtime from small pieces. Nothing is ever run: the gate only reads text. URLs and paths use the `.invalid` TLD
or `/tmp`.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import subprocess
import time
import unittest

from test_neg_xcode import PBX, oid, pbx
from test_neg_xcode_inputs import add_config_attr, insert_objects, swap
from test_neg_xcode_round3 import CFG
from test_neg_xcode_round4 import R4Case, app, pbx_key
from test_neg_xcode_round5 import ACCEPTED_BASELINE, REPO, _import, build_file, simple_accepted_ids

xc = _import("xcode_checks")
CFG2 = "Config/Other.xcconfig"
BASE_PBX = app()


def findings(files, base_files=None, paths=()):
    return xc.scan(files, base_files or {}, all_paths=list(files) + list(paths))


def pbx_codes(head, base=None, paths=()):
    f = findings({PBX: head.encode()}, {PBX: (base or BASE_PBX).encode()}, paths)
    return {x.code for x in f}, f


def cfg_codes(text, base_text="", paths=()):
    f = findings({CFG: text.encode()}, {CFG: base_text.encode()}, paths)
    return {x.code for x in f}, f


def both_codes(key, value, paths=()):
    """(codes from a project file with the setting, codes from an xcconfig with the line)."""
    p, _ = pbx_codes(app((pbx_key(key), f'"{value}"')), paths=paths)
    q, _ = cfg_codes(f"{key} = {value}\n", paths=paths)
    return p, q


def text_of(found):
    return "\n".join(x.message for x in found)


# ---------------------------------------------------------------------------------------------------------
class TestAllowList(unittest.TestCase):
    """XC-ALLOW-001: names on the list change without a finding; every other new or changed setting is S-XC-001."""

    ON_LIST = (("PRODUCT_NAME", "Demo"), ("MARKETING_VERSION", "1.2.3"), ("SWIFT_VERSION", "6.0"),
               ("MACOSX_DEPLOYMENT_TARGET", "26.0"), ("CLANG_WARN_COMMA", "YES"), ("GCC_WARN_SHADOW", "YES_ERROR"),
               ("SWIFT_OPTIMIZATION_LEVEL", "-Onone"), ("DEBUG_INFORMATION_FORMAT", "dwarf"),
               ("CURRENT_PROJECT_VERSION", "7"), ("PRODUCT_BUNDLE_IDENTIFIER", "io.example.demo"),
               ("SWIFT_TREAT_WARNINGS_AS_ERRORS", "YES"))
    # Round 7: DEVELOPMENT_TEAM left this list (signing selection, S-XC-003; see test_neg_xcode_round7). The base value
    # of the "changed" test must now be a valid value of the same name (an invalid one is not allow-listed).
    ALTERNATE = {"PRODUCT_NAME": "Other", "MARKETING_VERSION": "9.9", "SWIFT_VERSION": "5.0",
                 "MACOSX_DEPLOYMENT_TARGET": "14.0", "CLANG_WARN_COMMA": "NO", "GCC_WARN_SHADOW": "NO",
                 "SWIFT_OPTIMIZATION_LEVEL": "-O", "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
                 "CURRENT_PROJECT_VERSION": "8", "PRODUCT_BUNDLE_IDENTIFIER": "io.example.other",
                 "SWIFT_TREAT_WARNINGS_AS_ERRORS": "NO"}
    NOT_ON_LIST = ("C_COMPILER_LAUNCHER", "CLANG_EXPLICIT_MODULES_LIBCLANG_PATH", "COMPILATION_CACHE_PLUGIN_PATH",
                   "COMPILATION_CACHE_ENABLE_PLUGIN", "INDEX_STORE_LIBRARY_PATH", "DEVELOPER_BIN_DIR",
                   "PLATFORM_DEVELOPER_BIN_DIR", "TOOLCHAIN_DIR", "SWIFTC_RESOURCE_DIR",
                   "SWIFT_STDLIB_TOOL_TOOLCHAINS", "IBC_PLUGINS", "IBC_PLUGIN_SEARCH_PATHS",
                   "IBC_OVERRIDING_PLUGINS_AND_FRAMEWORKS_DIR", "OBJCC", "OBJCPLUSPLUS", "CXX", "CPP", "SHELL",
                   "JAVA_COMPILER", "EXECUTABLE_BLANK_INJECTION_DYLIB_PATH", "SWIFT_EXEC_MANIFEST",
                   "SWIFT_DRIVER_SWIFTSCAN_LIB", "LINKER", "SOME_NEW_SETTING_X")

    def test_names_on_the_list_are_clean_when_new_in_both_file_types(self):
        for key, value in self.ON_LIST:
            with self.subTest(key=key):
                p, q = both_codes(key, value)
                self.assertEqual(p, set(), (key, p))
                self.assertEqual(q, set(), (key, q))

    def test_names_on_the_list_are_clean_when_changed_and_with_conditions_and_other_case(self):
        for key, value in self.ON_LIST:
            for k in (key, key + "[sdk=macosx*]", key.lower()):
                with self.subTest(key=k):
                    head = app((pbx_key(k), f'"{value}"'))
                    alt = self.ALTERNATE[key]
                    base = app((pbx_key(k), f'"{alt}"'))
                    self.assertEqual(pbx_codes(head, base)[0], set())
                    self.assertEqual(cfg_codes(f"{k} = {value}\n", f"{k} = {alt}\n")[0], set())

    def test_names_not_on_the_list_are_S_XC_001_new_changed_and_removed(self):
        val = "$(SRCROOT)/tools/x"
        for key in self.NOT_ON_LIST:
            for k in (key, key + "[sdk=macosx*]", key.lower()):
                with self.subTest(key=k):
                    head = app((pbx_key(k), f'"{val}"'))
                    p, _ = pbx_codes(head)
                    self.assertEqual(p, {"S-XC-001"}, (k, p))
                    changed, _ = pbx_codes(head, app((pbx_key(k), '"/tmp/other"')))
                    self.assertEqual(changed, {"S-XC-001"}, (k, changed))
                    removed, _ = pbx_codes(BASE_PBX, head)
                    self.assertEqual(removed, {"S-XC-001"}, (k, removed))
                    q, _ = cfg_codes(f"{k} = {val}\n")
                    self.assertEqual(q, {"S-XC-001"}, (k, q))
                    q2, _ = cfg_codes(f"{k} = {val}\n", f"{k} = /tmp/other\n")
                    self.assertEqual(q2, {"S-XC-001"}, (k, q2))
                    q3, _ = cfg_codes("A = 1\n", f"{k} = {val}\nA = 1\n")
                    self.assertEqual(q3, {"S-XC-001"}, (k, q3))

    def test_an_unchanged_setting_that_is_not_on_the_list_is_clean(self):
        head = app(("SOME_NEW_SETTING_X", '"1"'))
        self.assertEqual(pbx_codes(head, head)[0], set())
        self.assertEqual(cfg_codes("SOME_NEW_SETTING_X = 1\n", "SOME_NEW_SETTING_X = 1\n")[0], set())

    def test_named_signing_and_tool_settings_keep_their_own_codes(self):
        for key, code in (("CODE_SIGN_STYLE", "S-XC-003"), ("CODE_SIGN_IDENTITY", "S-XC-003"),
                          ("OTHER_CODE_SIGN_FLAGS", "S-XC-003"), ("CODE_SIGN_ENTITLEMENTS", "S-XC-004"),
                          ("ENABLE_USER_SCRIPT_SANDBOXING", "S-XC-001"), ("CC", "S-XC-001")):
            with self.subTest(key=key):
                val = "App/other.entitlements" if key == "CODE_SIGN_ENTITLEMENTS" else "x"
                p, _ = pbx_codes(app((key, f'"{val}"')))
                self.assertIn(code, p)

    def test_dangerous_words_in_an_allowed_setting_are_still_a_finding(self):
        for key in ("PRODUCT_NAME", "SWIFT_VERSION"):
            with self.subTest(key=key):
                p, q = both_codes(key, "-fuse-ld=/tmp/x")
                # Round 7: the name reaches a command line and the value is an option, so it is S-XC-000 (stricter
                # than the S-XC-001 of round 6); in a project file the change finding is reported as well.
                self.assertIn("S-XC-001", p)
                self.assertTrue({"S-XC-000", "S-XC-001"} & q, q)
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)

    def test_plain_sdkroot_is_clean_and_other_values_are_findings(self):
        for val in ("macosx", "macosx26.0", "macosx15", '"macosx"'):
            with self.subTest(value=val):
                self.assertEqual(pbx_codes(app(("SDKROOT", val)))[0], set())
                self.assertEqual(cfg_codes(f"SDKROOT = {val}\n")[0], set())
                self.assertEqual(cfg_codes(f"SDKROOT[sdk=macosx*] = {val}\n")[0], set())
        for val in ("iphoneos", "/tmp/sdk", "macosx/../x", "macosx26.0.1.2", "$(FOO)", "macosx x", "MacOSX"):
            with self.subTest(value=val):
                self.assertIn("S-XC-001", pbx_codes(app(("SDKROOT", f'"{val}"')), BASE_PBX)[0])
                self.assertIn("S-XC-001", cfg_codes(f"SDKROOT = {val}\n")[0])

    def test_the_list_holds_no_name_for_a_path_a_tool_a_library_a_plugin_a_script_flags_or_a_search_path(self):
        banned = {"PATH", "PATHS", "DIR", "DIRS", "FLAGS", "TOOL", "TOOLS", "TOOLCHAIN", "EXEC", "LINKER", "PLUGIN",
                  "PLUGINS", "SCRIPT", "SCRIPTS", "LIBRARY", "LIB", "SEARCH", "LAUNCHER", "HOST", "LOADER", "SHELL",
                  "SDKROOT", "SRCROOT"}
        self.assertGreater(len(xc.ALLOWED_SETTINGS), 100)
        for name in sorted(xc.ALLOWED_SETTINGS):
            with self.subTest(name=name):
                self.assertEqual(name, name.upper())
                # The six RUNTIME_EXCEPTION_* switches hold YES or NO and are checked by their own state rule.
                if not name.startswith("RUNTIME_EXCEPTION_"):
                    self.assertFalse(banned & set(name.split("_")), name)
                self.assertNotIn(name, {k.upper() for k in xc.WATCH_CHANGE})
                self.assertFalse(xc.is_tool_key(name), name)
                self.assertNotIn(name, xc.CHANGE_ONLY_NAMES)
        for name in xc.ALLOWED_FILE_SETTINGS:
            self.assertFalse(banned & set(name.split("_")), name)

    def test_the_allow_list_is_defined_in_one_place(self):
        text = (REPO / "tooling" / "spec" / "xcode_checks.py").read_text()
        self.assertEqual(text.count("ALLOWED_SETTINGS = frozenset("), 1)


class TestNewProjectTemplate(unittest.TestCase):
    """A normal new-project template gives only the expected approvable findings, not one per warning setting."""

    PROJECT = (("ALWAYS_SEARCH_USER_PATHS", "NO"), ("CLANG_ANALYZER_NONNULL", "YES"),
               ("CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION", "YES_AGGRESSIVE"), ("CLANG_CXX_LANGUAGE_STANDARD", '"gnu++20"'),
               ("CLANG_ENABLE_MODULES", "YES"), ("CLANG_ENABLE_OBJC_ARC", "YES"), ("CLANG_ENABLE_OBJC_WEAK", "YES"),
               *((f"CLANG_WARN_{w}", "YES") for w in ("BLOCK_CAPTURE_AUTORELEASING", "BOOL_CONVERSION", "COMMA",
                                                      "CONSTANT_CONVERSION", "DEPRECATED_OBJC_IMPLEMENTATIONS",
                                                      "DIRECT_OBJC_ISA_USAGE", "DOCUMENTATION_COMMENTS", "EMPTY_BODY",
                                                      "ENUM_CONVERSION", "INFINITE_RECURSION", "INT_CONVERSION",
                                                      "NON_LITERAL_NULL_CONVERSION", "OBJC_IMPLICIT_RETAIN_SELF",
                                                      "OBJC_LITERAL_CONVERSION", "OBJC_ROOT_CLASS",
                                                      "QUOTED_INCLUDE_IN_FRAMEWORK_HEADER", "RANGE_LOOP_ANALYSIS",
                                                      "STRICT_PROTOTYPES", "SUSPICIOUS_MOVE", "UNGUARDED_AVAILABILITY",
                                                      "UNREACHABLE_CODE")),
               ("COPY_PHASE_STRIP", "NO"), ("DEBUG_INFORMATION_FORMAT", "dwarf"), ("ENABLE_STRICT_OBJC_MSGSEND", "YES"),
               ("ENABLE_TESTABILITY", "YES"), ("GCC_C_LANGUAGE_STANDARD", "gnu17"), ("GCC_DYNAMIC_NO_PIC", "NO"),
               ("GCC_NO_COMMON_BLOCKS", "YES"), ("GCC_OPTIMIZATION_LEVEL", "0"),
               ("GCC_PREPROCESSOR_DEFINITIONS", '("DEBUG=1", "$(inherited)", )'),
               *((f"GCC_WARN_{w}", "YES") for w in ("64_TO_32_BIT_CONVERSION", "ABOUT_RETURN_TYPE", "UNDECLARED_SELECTOR",
                                                    "UNINITIALIZED_AUTOS", "UNUSED_FUNCTION", "UNUSED_VARIABLE")),
               ("LOCALIZATION_PREFERS_STRING_CATALOGS", "YES"), ("MACOSX_DEPLOYMENT_TARGET", "26.0"),
               ("MTL_ENABLE_DEBUG_INFO", "INCLUDE_SOURCE"), ("MTL_FAST_MATH", "YES"), ("ONLY_ACTIVE_ARCH", "YES"),
               ("SDKROOT", "macosx"), ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", '"DEBUG $(inherited)"'),
               ("SWIFT_EMIT_LOC_STRINGS", "YES"), ("SWIFT_OPTIMIZATION_LEVEL", '"-Onone"'))
    TARGET = (("ASSETCATALOG_COMPILER_APPICON_NAME", "AppIcon"), ("ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME", "AccentColor"),
              ("CODE_SIGN_STYLE", "Automatic"), ("COMBINE_HIDPI_IMAGES", "YES"), ("CURRENT_PROJECT_VERSION", "1"),
              ("DEVELOPMENT_TEAM", "ABCDE12345"), ("ENABLE_APP_SANDBOX", "YES"), ("ENABLE_HARDENED_RUNTIME", "YES"),
              ("ENABLE_PREVIEWS", "YES"), ("ENABLE_USER_SELECTED_FILES", "readonly"), ("GENERATE_INFOPLIST_FILE", "YES"),
              ("INFOPLIST_KEY_NSHumanReadableCopyright", '""'),
              ("LD_RUNPATH_SEARCH_PATHS", '("$(inherited)", "@executable_path/../Frameworks", )'),
              ("MARKETING_VERSION", "1.0"), ("PRODUCT_BUNDLE_IDENTIFIER", "io.example.demo"),
              ("PRODUCT_NAME", '"$(TARGET_NAME)"'), ("SWIFT_EMIT_LOC_STRINGS", "YES"), ("SWIFT_VERSION", "6.0"))
    EXPECTED = ("ALWAYS_SEARCH_USER_PATHS", "GCC_PREPROCESSOR_DEFINITIONS", "CODE_SIGN_STYLE", "ENABLE_USER_SELECTED_FILES",
                "LD_RUNPATH_SEARCH_PATHS", "DEVELOPMENT_TEAM")  # round 7: the team is change-watched (S-XC-003)

    def test_only_the_expected_settings_are_reported(self):
        head = pbx(app_settings=self.TARGET, project_settings=self.PROJECT)
        base_pbx = pbx(app_settings=(("PRODUCT_NAME", "App"),), project_settings=(("SDKROOT", "macosx"),))
        for base in (None, base_pbx):
            with self.subTest(base=bool(base)):
                f = xc.scan({PBX: head.encode()}, {PBX: base.encode()} if base else {}, [PBX])
                self.assertNotIn("S-XC-000", {x.code for x in f}, text_of(f))
                msg = text_of(f)
                for name in self.EXPECTED:
                    self.assertIn(name, msg)
                for name, _ in self.PROJECT + self.TARGET:
                    if name not in self.EXPECTED:
                        self.assertNotIn(name + " =", msg, name)

    def test_a_project_scanned_against_itself_is_clean(self):
        head = pbx(app_settings=self.TARGET, project_settings=self.PROJECT)
        self.assertEqual(pbx_codes(head, head)[0], set())


# ---------------------------------------------------------------------------------------------------------
class TestAtWordsEverywhere(unittest.TestCase):
    """A word, list element or comma part that starts with @ is S-XC-000 in every setting, except the three Mach-O
    tokens when no directory of that name exists in the snapshot."""

    ALWAYS = ("-Wl,-rpath,-rpath,@loader_path/x.rsp", "-Wl,-rpath,,@loader_path/x.rsp",
              "-Wl,-RPATH,@loader_path/x.rsp", "-Wl,-rpath @loader_path/x.rsp",
              "-Xlinker -rpath -Xlinker @loader_path/x.rsp", "-Wl,-dylib_install_name,@rpath/x,@x", "-Wl,@x",
              "-Wl,--config=x", "--CONFIG=x", "--config x", "@LOADER_PATH/x.rsp", "@Config/link.args",
              "-Wl,-x,@Config/ld.rsp", "-Wl,-rpath,@rpath", "-Wl,-install_name,-install_name,@rpath/x",
              "-Wl,-rpath,@Loader_Path/x", "@rpath", "@rpath/x,@y", "-Wl,-rpath,@rpath/x,@y")
    TOKEN_FORMS = ("-Wl,-rpath,@loader_path/x.rsp", "-Wl,-rpath,@rpath/x", "-Wl,-install_name,@rpath/x",
                   "-Wl,-rpath,@loader_path/x,-rpath,@loader_path/y", "-Wl,-rpath,@rpath/../../x",
                   "-Wl,-rpath,@executable_path/../Frameworks", "-Wl,-dylib_install_name,@rpath/libx.dylib")
    # Round 7 (owner instruction, item 2): an @ anywhere in a word other than the first character of an allowed
    # Mach-O token is S-XC-000, so "-Xlinker=@x", "-Wl,-rpath=@x", "a@b" and "-Wl,a@b" moved from this list to
    # MOVED_TO_REJECTED below (they are still tested, now with the opposite result). Only the full-width look-alike
    # stays here: it is not an ASCII @.
    NOT_RESPONSE = ("＠x",)
    MOVED_TO_REJECTED = ("-Xlinker=@x", "-Wl,-rpath=@x", "a@b", "-Wl,a@b")
    DIRS = ("App/rpath/x", "App/loader_path/x.rsp", "App/executable_path/evil.rsp", "Loader_Path/y", "x/RPATH/z")
    KEYS = ("OTHER_LDFLAGS", "OTHER_CFLAGS", "PRODUCT_NAME", "SOME_NEW_SETTING_X", "LD_RUNPATH_SEARCH_PATHS",
            "EXPORTED_SYMBOLS_FILE", "LD_DYLIB_INSTALL_NAME")

    def test_forms_that_are_always_rejected_in_both_file_types(self):
        for key in self.KEYS:
            for val in self.ALWAYS:
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_token_forms_are_rejected_when_a_directory_of_that_name_exists(self):
        for d in self.DIRS:
            for val in self.TOKEN_FORMS:
                with self.subTest(dir=d, value=val):
                    p, q = both_codes("OTHER_LDFLAGS", val, paths=[d])
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)

    def test_token_forms_are_not_S_XC_000_without_such_a_directory(self):
        for val in self.TOKEN_FORMS:
            with self.subTest(value=val):
                # Round 7: a LEAF named like a token blocks the tokens now (a symlink is a leaf in Git), so the
                # near-miss names here are names that are not exactly a token ("rpaths", "loader_paths").
                p, q = both_codes("OTHER_LDFLAGS", val, paths=["App/rpathology/x", "rpaths", "a/b/loader_paths"])
                self.assertNotIn("S-XC-000", p)
                self.assertNotIn("S-XC-000", q)

    def test_runpath_and_install_name_settings_with_a_token_follow_the_directory_rule(self):
        pbx_list = '("$(inherited)", "@executable_path/evil.rsp")'
        for d in self.DIRS:
            with self.subTest(dir=d, key="LD_RUNPATH_SEARCH_PATHS"):
                p, _ = pbx_codes(app(("LD_RUNPATH_SEARCH_PATHS", pbx_list)), paths=[d])
                q, _ = cfg_codes("LD_RUNPATH_SEARCH_PATHS = $(inherited) @executable_path/evil.rsp\n", paths=[d])
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)
            with self.subTest(dir=d, key="LD_DYLIB_INSTALL_NAME"):
                p, q = both_codes("LD_DYLIB_INSTALL_NAME", "@rpath/evil", paths=[d])
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)
        p, _ = pbx_codes(app(("LD_RUNPATH_SEARCH_PATHS", pbx_list)))
        q, _ = cfg_codes("LD_RUNPATH_SEARCH_PATHS = $(inherited) @executable_path/evil.rsp\n")
        self.assertEqual(p, {"S-XC-001"})
        self.assertEqual(q, {"S-XC-001"})
        p, q = both_codes("LD_DYLIB_INSTALL_NAME", "@rpath/evil")
        self.assertEqual((p, q), ({"S-XC-001"}, {"S-XC-001"}))

    def test_a_runpath_list_element_after_an_option_element_is_rejected(self):
        p, _ = pbx_codes(app(("OTHER_LDFLAGS", '("-Xlinker", "-rpath", "-Xlinker", "@rpath/x")')))
        self.assertIn("S-XC-000", p)
        p, _ = pbx_codes(app(("LD_RUNPATH_SEARCH_PATHS", '("$(inherited)", "@executable_path/../Frameworks")')))
        self.assertNotIn("S-XC-000", p)

    def test_at_signs_inside_a_word_are_S_XC_000_since_round_7(self):
        for val in self.MOVED_TO_REJECTED:
            with self.subTest(value=val):
                p, q = both_codes("OTHER_LDFLAGS", val)
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)

    def test_forms_that_are_not_response_file_words_are_not_S_XC_000(self):
        for val in self.NOT_RESPONSE:
            with self.subTest(value=val):
                p, q = both_codes("OTHER_LDFLAGS", val)
                self.assertNotIn("S-XC-000", p)
                self.assertNotIn("S-XC-000", q)

    def test_at_words_in_other_names_in_both_file_types(self):
        for key in ("LD_RUNPATH_SEARCH_PATHS", "LD_DYLIB_INSTALL_NAME", "EXPORTED_SYMBOLS_FILE"):
            for val in ("@Config/link.args", "@Config/a"):
                with self.subTest(key=key, value=val):
                    p, q = both_codes(key, val)
                    self.assertIn("S-XC-000", p)
                    self.assertIn("S-XC-000", q)
        for val in ("@rpath/x", "-Wl,-rpath,@rpath/../../x"):
            with self.subTest(value=val):
                p, q = both_codes("LD_RUNPATH_SEARCH_PATHS", val, paths=["rpath/x"])
                self.assertIn("S-XC-000", p)
                self.assertIn("S-XC-000", q)

    def test_the_directory_check_looks_at_directory_segments_only_and_ignores_case(self):
        f = xc.macho_dir_present
        self.assertTrue(f(["A/Rpath/b.txt"]))
        self.assertTrue(f(["x/EXECUTABLE_PATH/y"]))
        self.assertTrue(f(["loader_path/y"]))
        # Round 7: these two were asserted False in round 6. That was the bug: Git stores a symlink as a leaf path, so
        # a symlink named rpath hid its target directory from the check. Every segment, the leaf included, counts.
        self.assertTrue(f(["rpath"]))
        self.assertTrue(f(["a/b/rpath"]))
        self.assertFalse(f(["a/rpath.txt/b"]))
        self.assertFalse(f([]))


class TestAtWordsWholeGate(R4Case):
    """Whole-gate cases in a sandbox (the scan() call gets the paths of the repository)."""

    def test_the_directory_rule_works_through_the_whole_gate(self):
        head = app(("LD_RUNPATH_SEARCH_PATHS", '("$(inherited)", "@executable_path/evil.rsp")'))
        p = self.probe(head)
        self.assertHas(p, "S-XC-001")
        self.assertLacks(p, "S-XC-000")
        p = self.probe(head, extra={"App/executable_path/evil.rsp": "x\n"})
        self.assertHas(p, "S-XC-000")
        sb, base = self.project(extra={"App/rpath/x": "x\n"})
        self.assertHas(self.change(sb, base, CFG, "OTHER_LDFLAGS = -Wl,-rpath,@rpath/x\n"), "S-XC-000")


# ---------------------------------------------------------------------------------------------------------
GROUP = ("\t\t{g} = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n\t\t\tpath = \"{gp}\";\n"
         "\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")


def anchored(rel, group_path="Config"):
    """(project text whose configuration C101 names its xcconfig as anchor + relative path, plain project)."""
    plain = insert_objects(pbx(), GROUP.format(g=oid("G001"), gp=group_path))
    attr = (f"baseConfigurationReferenceAnchor = {oid('G001')};\n\t\t\tbaseConfigurationReferenceRelativePath = "
            f"\"{rel}\";")
    return add_config_attr(plain, "C101", attr), plain


class TestAnchorBaseConfiguration(unittest.TestCase):
    # Round 7: a base configuration must be a tracked file; SRCROOT is App/, the anchor group is Config.
    TRACKED = ("App/Config/App.xcconfig", "App/Config/Other.xcconfig")

    def codes(self, head, plain):
        return pbx_codes(head, plain, self.TRACKED)[0]

    def test_bad_relative_paths_are_S_XC_000(self):
        for rel in ("Debug.txt", "../../../../tmp/x.xcconfig", "/etc/x.xcconfig", "~/x.xcconfig", "~x.xcconfig",
                    "a/../../x.xcconfig", "x.xcconfig.txt", ""):
            with self.subTest(path=rel):
                self.assertIn("S-XC-000", self.codes(*anchored(rel)))

    def test_a_plain_relative_path_is_S_XC_003_when_new_or_changed(self):
        head, plain = anchored("App.xcconfig")
        c = self.codes(head, plain)
        self.assertIn("S-XC-003", c)
        self.assertNotIn("S-XC-000", c)
        other, _ = anchored("Other.xcconfig")
        c = self.codes(other, head)
        self.assertIn("S-XC-003", c)
        self.assertNotIn("S-XC-000", c)
        self.assertEqual(self.codes(head, head), set())

    def test_an_anchor_with_an_absolute_group_path_is_S_XC_000(self):
        for gp in ("/etc", "~"):
            with self.subTest(group=gp):
                self.assertIn("S-XC-000", self.codes(*anchored("x.xcconfig", group_path=gp)))

    def test_incomplete_missing_or_doubled_attributes_are_S_XC_000(self):
        head, plain = anchored("App.xcconfig")
        no_rel = head.replace("\t\t\tbaseConfigurationReferenceRelativePath = \"App.xcconfig\";\n", "")
        no_anchor = head.replace(f"\t\t\tbaseConfigurationReferenceAnchor = {oid('G001')};\n", "")
        missing = head.replace(oid("G001") + ";", oid("G999") + ";")
        both = add_config_attr(head, "C101", f"baseConfigurationReference = {oid('G001')};")
        for label, text in (("no relative path", no_rel), ("no anchor", no_anchor), ("missing object", missing),
                            ("both forms", both)):
            with self.subTest(case=label):
                self.assertIn("S-XC-000", self.codes(text, plain))

    def test_unknown_keys_of_a_build_configuration_are_S_XC_000(self):
        for line in ("extraKey = x;", "baseConfigurationReferenceAnchors = x;", "settings = {a = b;};",
                     "buildSettingsExtra = {};", "comments = x;"):
            with self.subTest(line=line):
                text = add_config_attr(pbx(), "C101", line)
                self.assertIn("S-XC-000", self.codes(text, pbx()))

    def test_the_known_keys_are_not_S_XC_000(self):
        self.assertNotIn("S-XC-000", self.codes(pbx(), pbx()))
        head, plain = anchored("App.xcconfig")
        self.assertNotIn("S-XC-000", self.codes(head, plain))


class TestProjectRootKeys(unittest.TestCase):
    def with_line(self, line):
        return swap(pbx(), "isa = PBXProject;\n", f"isa = PBXProject;\n\t\t\t{line}\n")

    def test_non_empty_values_are_S_XC_000(self):
        for line in ('projectDirPath = "/tmp/elsewhere";', 'projectDirPath = "../../../outside";',
                     'projectRoot = "/tmp";', 'projectDirPath = "x";', 'projectRoot = " ";', "projectRoots = (a, );",
                     "projectRoot = {a = b;};"):
            with self.subTest(line=line):
                self.assertIn("S-XC-000", pbx_codes(self.with_line(line), pbx())[0])

    def test_empty_values_are_clean(self):
        for line in ('projectDirPath = "";', 'projectRoot = "";', 'projectRoots = ("", );'):
            with self.subTest(line=line):
                self.assertEqual(pbx_codes(self.with_line(line), pbx())[0], set())


# ---------------------------------------------------------------------------------------------------------
class TestSizeLimitAndRunTime(unittest.TestCase):
    def test_a_file_above_the_limit_is_S_XC_000_and_one_at_the_limit_is_read(self):
        self.assertEqual(xc.MAX_INPUT_BYTES, 8 * 1024 * 1024)
        old = xc.MAX_INPUT_BYTES
        try:
            xc.MAX_INPUT_BYTES = 200
            at_limit = b"//" + b"x" * 198
            self.assertEqual(len(at_limit), 200)
            self.assertEqual(xc.scan_xcconfig(CFG, at_limit, None), [])
            over = xc.scan_xcconfig(CFG, at_limit + b"x", None)
            self.assertEqual([x.code for x in over], ["S-XC-000"])
            self.assertIn("at most", over[0].message)
            text = pbx().encode()
            xc.MAX_INPUT_BYTES = len(text)
            self.assertNotIn("S-XC-000", {x.code for x in xc.scan_pbxproj(PBX, text, None)})
            xc.MAX_INPUT_BYTES = len(text) - 1
            self.assertEqual([x.code for x in xc.scan_pbxproj(PBX, text, None)], ["S-XC-000"])
            xc.MAX_INPUT_BYTES = len(text)
            big_base = text + b" "
            self.assertNotIn("S-XC-000", {x.code for x in xc.scan_pbxproj(PBX, text, big_base)})
        finally:
            xc.MAX_INPUT_BYTES = old

    def test_a_forty_thousand_line_xcconfig_is_scanned_in_a_few_seconds(self):
        body = "".join(f"OTHER_CFLAGS = -DX{i}\n" for i in range(40000))
        t0 = time.monotonic()
        self.assertEqual(xc.scan_xcconfig(CFG, body.encode(), body.encode()), [])
        self.assertLess(time.monotonic() - t0, 10.0)
        lines = body.splitlines(keepends=True)
        swapped = lines[:]
        swapped[10], swapped[39000] = swapped[39000], swapped[10]
        t0 = time.monotonic()
        f = xc.scan_xcconfig(CFG, "".join(swapped).encode(), body.encode())
        self.assertLess(time.monotonic() - t0, 10.0)
        self.assertEqual({x.code for x in f}, {"S-XC-003"})
        mixed = "".join(f"SOME_SETTING_{i} = {i}\nPRODUCT_NAME = n{i}\n" for i in range(20000))
        t0 = time.monotonic()
        xc.scan_xcconfig(CFG, mixed.encode(), None)
        self.assertLess(time.monotonic() - t0, 10.0)

    def test_the_largest_accepted_pbxproj_size_is_far_above_the_real_project(self):
        self.assertGreater(xc.MAX_INPUT_BYTES, 100 * len(pbx().encode()))


# ---------------------------------------------------------------------------------------------------------
class TestStatusNotes(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import sys
        sys.path.insert(0, str(REPO / "tooling" / "spec"))
        try:
            import gate
        finally:
            sys.path.pop(0)
        cls.gate = gate

    def test_the_note_forms_in_use_are_accepted(self):
        for note in ("owner, 2026-12-06", "owner, 2026-12-08", "team", "team, technical", "working assumption", "verified",
                     "same", "partial", "bootstrap", "architecture", "Arul, team-level design",
                     "human mandate, 2026-12-06 session prompt", "team; stricter wording of an owner-accepted condition",
                     "scoped-review behaviour to be verified on first PRs",
                     'owner: "choose the best recommended path"'):
            with self.subTest(note=note):
                self.assertTrue(self.gate._status_accepted(f"ACCEPTED ({note})"))
                self.assertTrue(self.gate._status_accepted(f"ACCEPTED WITH CONDITIONS ({note})"))
        self.assertTrue(self.gate._status_accepted("ACCEPTED (owner, 2026-12-06), provisional"))

    def test_other_notes_are_not_accepted(self):
        for cell in ("ACCEPTED (reversed by owner)", "ACCEPTED (rescinded)", "ACCEPTED (overruled 2026-12-08)",
                     "ACCEPTED WITH CONDITIONS (until M1), provisional",
                     "ACCEPTED (owner, see row X which reverses this)", "ACCEPTED (tentative)",
                     "ACCEPTED (conditional on legal)", "ACCEPTED (TBD)", "ACCEPTED (vetoed by owner)",
                     "ACCEPTED (denied)", "ACCEPTED (unapproved)", "ACCEPTED (owner, 2026-13-45)",
                     "ACCEPTED (owner, 2026-12-8)", "ACCEPTED (owner, 2026-12-08 )", "ACCEPTED (owner)",
                     "ACCEPTED (human, 2026-12-08)", "ACCEPTED (Owner, 2026-12-08)", "ACCEPTED ()",
                     "ACCEPTED (team, technical, maybe)"):
            with self.subTest(cell=cell):
                self.assertFalse(self.gate._status_accepted(cell))

    def test_the_logs_keep_their_accepted_counts(self):
        log = REPO / "project" / "DECISION_LOG.md"
        text = log.read_text(encoding="utf-8")
        got = self.gate.decision_log_accepted(REPO, text)
        self.assertEqual(ACCEPTED_BASELINE - got, set())  # no accepted decision of 2026-12-08 is dropped
        self.assertEqual(got, simple_accepted_ids(text))  # same set as a simpler, stricter reading; no pinned count
        # The other branches' logs are read through Git when this runs in a real clone (not in the gate's export).
        for ref, minimum in (("origin/m0/xcode-ci-f", 35), ("origin/m0/readiness-audit", 69)):
            r = subprocess.run(["git", "-C", str(REPO), "show", f"{ref}:project/DECISION_LOG.md"],
                               capture_output=True, text=True)
            if r.returncode != 0:
                continue
            with self.subTest(ref=ref):
                self.assertGreaterEqual(len(self.gate.decision_log_accepted(REPO, r.stdout)), minimum)


# ---------------------------------------------------------------------------------------------------------
class TestDecisionsRecorded(unittest.TestCase):
    def test_codeowners_004_and_xc_allow_001_are_accepted_in_decisions_toml(self):
        import tomllib
        rows = {d["id"]: d for d in tomllib.loads((REPO / "spec" / "decisions.toml").read_text())["decision"]}
        for did in ("CODEOWNERS-004", "XC-ALLOW-001"):
            with self.subTest(decision=did):
                self.assertEqual(rows[did]["status"], "ACCEPTED")
                self.assertEqual(rows[did]["approved_by"], "human product owner")
        self.assertEqual(rows["XC-ALLOW-001"]["date"], "2026-12-08")


# ---------------------------------------------------------------------------------------------------------
class TestPerFileSettingsShape(unittest.TestCase):
    def head(self, settings):
        return insert_objects(pbx(), build_file(settings))

    def codes(self, settings):
        return pbx_codes(self.head(settings), pbx())[0]

    def test_deep_nesting_and_unknown_shapes_are_S_XC_000(self):
        deep = "COMPILER_FLAGS = \"-Wl,@x\"; "
        for _ in range(10):
            deep = f"a = {{{deep}}}; "
        for label, settings in (("deep", deep), ("one level", 'a = {COMPILER_FLAGS = "-O";}; '),
                                ("list of dictionaries", "a = ({COMPILER_FLAGS = \"-O\";}, ); "),
                                ("dictionary value of an allowed name", "ATTRIBUTES = {x = y;}; ")):
            with self.subTest(case=label):
                self.assertIn("S-XC-000", self.codes(settings))

    def test_the_settings_value_itself_must_be_a_dictionary(self):
        text = self.head("x = y; ").replace("settings = {x = y; };", "settings = (x, );")
        self.assertIn("S-XC-000", pbx_codes(text, pbx())[0])

    def test_names_in_build_file_settings_follow_the_allow_list(self):
        self.assertEqual(self.codes("ATTRIBUTES = (Weak, ); "), set())
        self.assertEqual(self.codes("ASSET_TAGS = (tag, ); "), set())
        self.assertEqual(self.codes("attributes = (Public, ); "), set())
        self.assertEqual(self.codes("SOME_KEY = value; "), {"S-XC-001"})
        self.assertEqual(self.codes('COMPILER_FLAGS = "-O"; '), {"S-XC-001"})
        self.assertIn("S-XC-000", self.codes("ATTRIBUTES = (\"@x\", ); "))
        self.assertIn("S-XC-001", self.codes('ATTRIBUTES = ("-fplugin=x", ); '))

    def test_unchanged_settings_are_clean(self):
        head = self.head("SOME_KEY = value; ")
        self.assertEqual(pbx_codes(head, head)[0], set())


if __name__ == "__main__":
    unittest.main()
