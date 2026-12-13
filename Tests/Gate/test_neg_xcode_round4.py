"""Black-box tests for the round 4 fixes of the Xcode checks (GATE-OD-001, re-review of 93ab356).

Groups: flag settings (change detection and fail-closed value rules), variables in the keys the state checks read,
the Swift manifest vocabulary (top-level declarations, bare identifiers, \\u escapes), xcconfig include order,
deleted version-specific manifests, base configuration paths, the decision-log Status rule, the printed approval
snippet and the empty `cases` list of a macOS test entry.

Hostile inputs are built at runtime from small pieces. Nothing is ever run: the gate only reads text. URLs and
paths use the `.invalid` TLD or `/tmp`.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import re
import sys
import unittest
from pathlib import Path

from gate_harness import default_tests_toml
from test_neg_xcode import PBX, approval_entry, oid, pbx
from test_neg_xcode_inputs import APP_BASE, add_config_attr, insert_objects, needed
from test_neg_xcode_packages import BASE as PKG_BASE
from test_neg_xcode_round3 import CFG, PKG, R3Case
from test_neg_xcresult import XcCase, mac_entry, sample

REPO = Path(__file__).resolve().parents[2]
BS = "\\"
DQ = '"'
MANIFEST_HEAD = "// swift-tools-version: 5.9\nimport PackageDescription\n"


def app(*pairs):
    """The app target's settings: APP_BASE, with the given pairs replacing a key of the same name."""
    keys = {k for k, _ in pairs}
    return pbx(app_settings=tuple(x for x in APP_BASE if x[0] not in keys) + tuple(pairs))


def pbx_key(key):
    return f'"{key}"' if "[" in key else key


class R4Case(R3Case):
    def both(self, key, value, *codes, absent=(), base_text=None):
        """The same setting in the project file and in an xcconfig must give the codes (and not the `absent`)."""
        p = self.probe(app((pbx_key(key), f'"{value}"')), base_text=base_text)
        self.assertNotIn("cannot parse", p.stderr, "the project file must parse, or the check proves nothing")
        for c in codes:
            self.assertIn(c, p.codes, f"pbxproj {key}={value!r}: {sorted(p.codes)}\n{p.stderr}")
        for c in absent:
            self.assertNotIn(c, p.codes, f"pbxproj {key}={value!r}: {sorted(p.codes)}")
        sb, base = self.project()
        q = self.change(sb, base, CFG, f"{key} = {value}\n")
        for c in codes:
            self.assertIn(c, q.codes, f"xcconfig {key}={value!r}: {sorted(q.codes)}\n{q.stderr}")
        for c in absent:
            self.assertNotIn(c, q.codes, f"xcconfig {key}={value!r}: {sorted(q.codes)}")
        return p, q


# ---------------------------------------------------------------------------------------------------------
class TestFlagSettings(R4Case):
    """Round 4 item 1: every FLAGS setting is change-detected; odd values fail closed."""

    KEYS = ("OTHER_SWIFT_FLAGS", "OTHER_CFLAGS", "OTHER_CPLUSPLUSFLAGS", "OTHER_LDFLAGS", "WARNING_CFLAGS",
            "PER_ARCH_CFLAGS_arm64", "OTHER_LDFLAGS_normal", "OTHER_SWIFT_FLAGS[sdk=macosx*]")

    def test_any_new_flag_value_is_a_change_finding_in_both_file_types(self):
        for key in self.KEYS:
            with self.subTest(key=key):
                p, q = self.both(key, "-O", "S-XC-001", absent=("S-XC-000",))

    def test_a_flag_setting_that_is_unchanged_from_the_base_is_clean(self):
        for key in ("WARNING_CFLAGS", "OTHER_LDFLAGS_normal"):
            with self.subTest(key=key, file="pbxproj"):
                p = self.probe(app((key, '"-O"')), base_text=app((key, '"-O"')))
                self.assertAllow(p)
                self.assertNoXC(p)
            with self.subTest(key=key, file="xcconfig"):
                sb, base = self.project(extra={CFG: f"{key} = -O\n"})
                sb.write("README.md", "x\n")
                sb.commit_all("unrelated")
                self.assertNoXC(sb.run(["static", "--base", base]))

    def test_a_changed_or_removed_flag_value_is_a_change_finding(self):
        p = self.probe(app(("WARNING_CFLAGS", '"-Os"')), base_text=app(("WARNING_CFLAGS", '"-O"')))
        self.assertHas(p, "S-XC-001")
        p = self.probe(app(), base_text=app(("WARNING_CFLAGS", '"-O"')))
        self.assertHas(p, "S-XC-001")
        sb, base = self.project(extra={CFG: "WARNING_CFLAGS = -O\n"})
        self.assertHas(self.change(sb, base, CFG, "WARNING_CFLAGS = -Os\n"), "S-XC-001")

    def test_an_array_value_in_the_project_file_is_judged_per_element(self):
        p = self.probe(app(("OTHER_LDFLAGS", '("-ObjC", "-lz")')))
        self.assertHas(p, "S-XC-001")
        self.assertLacks(p, "S-XC-000")
        p = self.probe(app(("OTHER_LDFLAGS", '("-ObjC", "-Xclang", "-load")')))
        self.assertHas(p, "S-XC-001")

    def test_change_finding_can_be_approved_once(self):
        sb, base = self.project()
        p = self.change(sb, base, PBX, app(("WARNING_CFLAGS", '"-O"')))
        wanted = needed(p, "S-XC-001")
        self.assertEqual(len(wanted), 2, p.stderr)  # Debug and Release
        self.assertAllow(self.approve_every(sb, base, p, "S-XC-001", PBX), not_codes=("S-XC-001",))

    # ---- fail closed ----
    def test_a_flag_split_over_variables_is_S_XC_000_in_every_flag_key(self):
        for key in ("WARNING_CFLAGS", "OTHER_CFLAGS", "PER_ARCH_CFLAGS_arm64", "OTHER_LDFLAGS_normal"):
            with self.subTest(key=key):
                self.both(key, "$(FA)$(FB)", "S-XC-000")

    def test_a_bare_variable_is_S_XC_000(self):
        for value in ("$FA$FB x.dylib", "$FA", "-O $", "-D$$X"):
            with self.subTest(value=value):
                self.both("OTHER_SWIFT_FLAGS", value, "S-XC-000")

    def test_a_braced_variable_other_than_the_allowed_ones_is_S_XC_000(self):
        self.both("OTHER_CFLAGS", "${FA}", "S-XC-000")
        self.both("OTHER_CFLAGS", "$(FA:default=x)", "S-XC-000")

    def test_a_word_starting_with_at_is_S_XC_000(self):
        for key in ("OTHER_SWIFT_FLAGS", "OTHER_CFLAGS", "WARNING_CFLAGS", "OTHER_LDFLAGS", "PER_ARCH_CFLAGS_x86_64"):
            with self.subTest(key=key):
                self.both(key, "@flags.rsp", "S-XC-000")
                self.both(key, "-O @flags.rsp", "S-XC-000")

    def test_a_quote_or_backslash_inside_a_word_is_S_XC_000(self):
        self.assertHas(self.probe(app(("OTHER_SWIFT_FLAGS", '"-load-plu\\"gin\\"-library x.dylib"'))), "S-XC-000")
        self.assertHas(self.probe(app(("OTHER_SWIFT_FLAGS", '"-fplu' + BS * 2 + 'gin=x.so"'))), "S-XC-000")
        sb, base = self.project()
        for text in ('OTHER_SWIFT_FLAGS = -load-plu"gin"-library x.dylib\n', "OTHER_CFLAGS = -fplu" + BS + "gin=x.so\n",
                     "OTHER_CFLAGS = -fplu'gin'=x.so\n", 'OTHER_CFLAGS = "-Xcl"ang -load\n'):
            with self.subTest(text=text):
                self.assertHas(self.change(sb, base, CFG, text), "S-XC-000")

    def test_one_pair_of_quotes_around_the_whole_xcconfig_value_is_allowed(self):
        sb, base = self.project()
        p = self.change(sb, base, CFG, 'OTHER_LDFLAGS = "-ObjC -lz"\n')
        self.assertLacks(p, "S-XC-000")
        self.assertHas(p, "S-XC-001")

    def test_allowed_variables_stay_allowed_in_flag_keys(self):
        for value in ("$(inherited) -lz", "-L$(SRCROOT)/x -I${PROJECT_DIR}/y"):
            with self.subTest(value=value):
                self.both("OTHER_LDFLAGS", value, "S-XC-001", absent=("S-XC-000",))

    # ---- dangerous options (whole words) ----
    def test_linker_and_compiler_tool_options_are_findings(self):
        for value in ("-Wl,-lto_library,x.dylib", "-Xlinker -lto_library -Xlinker x.dylib", "-mllvm -load=/tmp/x.so",
                      "-Wl,-mllvm,-load=/tmp/x.so", "--prefix=/tmp/x", "--prefix /tmp/x", "-Xclang -load"):
            with self.subTest(value=value):
                self.both("OTHER_LDFLAGS", value, "S-XC-001")
                self.both("MYF", value, "S-XC-001")  # also in a key the gate does not watch by name

    def test_text_that_merely_contains_a_flag_name_is_not_a_finding(self):
        # XC-ALLOW-001 (round 6): MYSETTING is not on the allow-list, so a new MYSETTING is an approvable S-XC-001
        # finding by its NAME. The text alone is still not judged as a flag (never S-XC-000, same as before).
        for key, value in (("PRODUCT_BUNDLE_IDENTIFIER", "com.example.my-plugins"),
                           ("PRODUCT_NAME", "Xclang-notes"), ("MYSETTING", "a-plugin b-Xclang")):
            with self.subTest(key=key):
                named = key == "MYSETTING"
                p = self.probe(app((key, f'"{value}"')))
                if named:
                    self.assertHas(p, "S-XC-001")
                    self.assertLacks(p, "S-XC-000")
                else:
                    self.assertAllow(p)
                    self.assertNoXC(p)
                sb, base = self.project()
                p = self.change(sb, base, CFG, f"{key} = {value}\n")
                if named:
                    self.assertHas(p, "S-XC-001")
                    self.assertLacks(p, "S-XC-000")
                else:
                    self.assertAllow(p)
                    self.assertNoXC(p)

    # ---- entitlements path ----
    def test_a_bare_variable_in_the_entitlements_path_is_S_XC_000(self):
        for val in ("$FOO/App.entitlements", "$HOME/x.entitlements", "$$/x.entitlements"):
            with self.subTest(value=val):
                p = self.probe(pbx(app_settings=(("ENABLE_HARDENED_RUNTIME", "YES"),
                                                 ("CODE_SIGN_ENTITLEMENTS", f'"{val}"'))))
                self.assertHas(p, "S-XC-000")
                sb, base = self.project()
                self.assertHas(self.change(sb, base, CFG, f"CODE_SIGN_ENTITLEMENTS = {val}\n"), "S-XC-000")


# ---------------------------------------------------------------------------------------------------------
class TestStateKeysRejectForeignVariables(R4Case):
    """Round 4 item 2: the keys the state checks read must hold plain text."""

    def test_a_variable_in_a_state_key_is_S_XC_000_in_both_file_types(self):
        cases = (("ENABLE_HARDENED_RUNTIME", "$(HR)"), ("ENABLE_HARDENED_RUNTIME", "$HR"),
                 ("ENABLE_APP_SANDBOX", "$(SB)"), ("ENABLE_APP_SANDBOX", "${SB}"),
                 ("RUNTIME_EXCEPTION_ALLOW_JIT", "$(X)"), ("RUNTIME_EXCEPTION_DEBUGGING_TOOL", "$X"))
        for key, value in cases:
            with self.subTest(key=key, value=value):
                self.both(key, value, "S-XC-000")

    def test_a_state_setting_cannot_be_moved_behind_a_variable(self):
        base_text = app(("ENABLE_APP_SANDBOX", "NO"))
        sb, base = self.project(base_text)
        head = app(("ENABLE_APP_SANDBOX", '"$(SB)"'), ("SB", "NO"))
        p = self.change(sb, base, PBX, head)
        self.assertHas(p, "S-XC-000")

    def test_inherited_and_plain_values_are_not_S_XC_000(self):
        for key, value in (("ENABLE_HARDENED_RUNTIME", "$(inherited)"), ("ENABLE_APP_SANDBOX", "YES"),
                           ("RUNTIME_EXCEPTION_ALLOW_JIT", "NO")):
            with self.subTest(key=key):
                p = self.probe(app((key, f'"{value}"')))
                self.assertLacks(p, "S-XC-000")

    def test_other_watched_keys_reject_a_variable_too(self):
        for key in ("CODE_SIGN_STYLE", "CODE_SIGN_INJECT_BASE_ENTITLEMENTS", "OTHER_CODE_SIGN_FLAGS", "LD",
                    "ENABLE_USER_SCRIPT_SANDBOXING", "CODE_SIGN_IDENTITY"):
            with self.subTest(key=key):
                self.both(key, "$(X)", "S-XC-000")

    def test_signing_identity_is_free_text(self):
        p = self.probe(app(("CODE_SIGN_IDENTITY", '"Developer ID Application: Bob\'s Co (ABCDE12345)"')))
        self.assertLacks(p, "S-XC-000")


# ---------------------------------------------------------------------------------------------------------
class TestManifestVocabulary(R4Case):
    """Round 4 item 3: only `import PackageDescription` and `let package = Package(` are inside the vocabulary at
    the top level; a bare identifier used as a value in a risky entry, and a \\u escape, cannot be classified."""

    GOOD = "https://good." + "invalid/d.git"
    EVIL = "https://evil." + "invalid/d.git"

    def _manifest(self, base, head):
        sb, b = self.project(extra={PKG: base})
        return self.change(sb, b, PKG, head)

    def _indirect(self, name, url):
        return (MANIFEST_HEAD + f'let {name} = "{url}"\nlet package = Package(name: "A", dependencies: '
                f'[.package(url: {name}, from: "1.0.0")])\n')

    def test_a_changed_value_bound_to_a_top_level_name_is_a_finding(self):
        for name in ("url", "v1", "u", "dep"):
            with self.subTest(name=name):
                p = self._manifest(self._indirect(name, self.GOOD), self._indirect(name, self.EVIL))
                self.assertXC(p, "S-XC-001")

    def test_a_flag_hidden_behind_a_name_and_a_unicode_escape_is_a_finding(self):
        def text(value):
            return (MANIFEST_HEAD + f'let name = "{value}"\nlet package = Package(name: "A", targets: '
                    '[.target(name: "A", swiftSettings: [.unsafeFlags([name])])])\n')
        p = self._manifest(text("-O"), text("\\u{2D}Xfrontend"))
        self.assertXC(p, "S-XC-001")

    def test_a_bare_identifier_as_a_value_in_a_risky_entry_is_a_finding_even_in_a_new_file(self):
        head = (MANIFEST_HEAD + 'let package = Package(name: "A", dependencies: [.package(url: dep, from: "1.0.0")])\n')
        self.assertXC(self._manifest(PKG_BASE, head), "S-XC-001")
        flags = (MANIFEST_HEAD + 'let package = Package(name: "A", targets: [.target(name: "A", '
                                 'swiftSettings: [.unsafeFlags([flag])])])\n')
        self.assertXC(self._manifest(PKG_BASE, flags), "S-XC-001")

    def test_a_unicode_escape_in_a_risky_entry_is_a_finding(self):
        head = (MANIFEST_HEAD + 'let package = Package(name: "A", targets: [.target(name: "A", swiftSettings: '
                                '[.unsafeFlags(["' + BS + 'u{2D}Xfrontend"])])])\n')
        self.assertXC(self._manifest(PKG_BASE, head), "S-XC-001")
        again = head + "// note\n"
        self.assertXC(self._manifest(head, again), "S-XC-001")  # unclassifiable stays a finding on any edit

    def test_an_extra_top_level_statement_is_outside_the_vocabulary(self):
        base = MANIFEST_HEAD + 'let helper = 1\nlet package = Package(name: "A")\n'
        self.assertXC(self._manifest(PKG_BASE, base), "S-XC-001")
        self.assertXC(self._manifest(base, base.replace("= 1", "= 2")), "S-XC-001")
        self.assertXC(self._manifest(PKG_BASE, PKG_BASE + 'package.targets.append(.target(name: "X"))\n'), "S-XC-001")

    def test_a_comment_only_change_in_such_a_manifest_is_clean(self):
        base = MANIFEST_HEAD + 'let helper = 1\nlet package = Package(name: "A")\n'
        p = self._manifest(base, base.replace("let helper", "// a note\nlet helper"))
        self.assertAllow(p, not_codes=("S-XC-001",))

    def test_plain_manifest_edits_still_pass(self):
        head = PKG_BASE.replace('.testTarget(name: "LibTests", dependencies: ["Lib"]),',
                                '.testTarget(name: "LibTests", dependencies: ["Lib"]),\n'
                                '        .target(name: "Extra", path: "Sources/Extra"),')
        self.assertAllow(self._manifest(PKG_BASE, head), not_codes=("S-XC-001",))


# ---------------------------------------------------------------------------------------------------------
class TestIncludeOrder(R4Case):
    """Round 4 item 5: the order of includes and their position relative to checked settings is change-detected."""

    SOFT = "Config/Soft.xcconfig"
    HARD = "Config/Hard.xcconfig"

    def _run(self, base_text, head_text):
        sb, base = self.project(extra={CFG: base_text, self.SOFT: "PRODUCT_NAME = S\n", self.HARD: "PRODUCT_NAME = H\n"})
        return self.change(sb, base, CFG, head_text)

    def _moved(self, p):
        return "directive line" in p.stderr and "S-XC-003" in p.codes

    def test_moving_an_include_below_a_checked_setting_is_a_finding(self):
        a = '#include "Soft.xcconfig"\nENABLE_HARDENED_RUNTIME = YES\n'
        b = 'ENABLE_HARDENED_RUNTIME = YES\n#include "Soft.xcconfig"\n'
        p = self._run(a, b)
        self.assertTrue(self._moved(p), p.stderr)
        self.assertIn("order or position changed", p.stderr)

    def test_swapping_two_includes_is_a_finding(self):
        a = '#include "Soft.xcconfig"\n#include "Hard.xcconfig"\n'
        b = '#include "Hard.xcconfig"\n#include "Soft.xcconfig"\n'
        p = self._run(a, b)
        self.assertTrue(self._moved(p), p.stderr)
        self.assertIn("order or position changed", p.stderr)

    def test_the_approval_of_a_reorder_is_for_that_order_only(self):
        a = '#include "Soft.xcconfig"\n#include "Hard.xcconfig"\n'
        b = '#include "Hard.xcconfig"\n#include "Soft.xcconfig"\n'
        sb, base = self.project(extra={CFG: a, self.SOFT: "A = 1\n", self.HARD: "A = 2\n"})
        p = self.change(sb, base, CFG, b)
        wanted = needed(p, "S-XC-003")
        self.assertEqual(len(wanted), 1, p.stderr)
        sb.write("spec/approvals.toml", approval_entry("S-XC-003", CFG, wanted[0]))
        sb.commit_all("approve")
        self.assertAllow(sb.run(["static", "--base", base]), not_codes=("S-XC-003",))

    def test_comments_blank_lines_and_other_settings_do_not_count(self):
        a = '#include "Soft.xcconfig"\nPRODUCT_NAME = X\n'
        b = '// note\n\n#include "Soft.xcconfig"\nPRODUCT_NAME = Y\nPRODUCT_MODULE_NAME = Z\n'
        p = self._run(a, b)
        self.assertNotIn("directive line", p.stderr)
        self.assertNoXC(p)

    def test_a_file_without_includes_has_no_directive_finding_when_a_setting_is_added(self):
        p = self._run("PRODUCT_NAME = X\n", "PRODUCT_NAME = X\nENABLE_APP_SANDBOX = YES\n")
        self.assertNotIn("directive line", p.stderr)


# ---------------------------------------------------------------------------------------------------------
class TestDeletedManifestsAndBaseConfig(R4Case):
    """Round 4 item 8."""

    def test_deleting_a_version_specific_manifest_is_a_finding(self):
        path = "Packages/Lib/Package@swift-5.9.swift"
        sb, base = self.project(extra={path: MANIFEST_HEAD + 'let package = Package(name: "A")\n'})
        (sb.repo / path).unlink()
        sb.commit_all("delete")
        self.assertXC(sb.run(["static", "--base", base]), "S-XC-001")

    def test_deleting_package_swift_itself_is_still_no_finding(self):
        sb, base = self.project(extra={PKG: PKG_BASE})
        (sb.repo / PKG).unlink()
        sb.commit_all("delete")
        self.assertNoXC(sb.run(["static", "--base", base]))

    GROUPS = ("\t\t{g1} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = ({r});\n\t\t\tpath = \"{gp}\";\n"
              "\t\t\tsourceTree = \"<group>\";\n\t\t}};\n"
              "\t\t{r} = {{\n\t\t\tisa = PBXFileReference;\n\t\t\tpath = \"{fp}\";\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")

    def _with_ref(self, group_path, file_path):
        objs = self.GROUPS.format(g1=oid("G001"), r=oid("R001"), gp=group_path, fp=file_path)
        plain = insert_objects(pbx(), objs)
        return add_config_attr(plain, "C101", f"baseConfigurationReference = {oid('R001')};"), plain

    def test_the_path_is_resolved_through_the_parent_group(self):
        head, plain = self._with_ref("Config", "App.xcconfig")
        p = self.probe(head, base_text=plain)
        self.assertIn("S-XC-003", p.codes, p.stderr)
        self.assertIn("Config/App.xcconfig", p.stderr)

    def test_moving_the_group_changes_the_resolved_path_and_is_a_finding(self):
        head, _ = self._with_ref("Config", "App.xcconfig")
        moved, _ = self._with_ref("Other", "App.xcconfig")
        p = self.probe(moved, base_text=head)
        self.assertIn("S-XC-003", p.codes, p.stderr)

    def test_a_group_path_that_leaves_the_repository_is_S_XC_000(self):
        head, plain = self._with_ref("..", "App.xcconfig")
        self.assertHas(self.probe(head, base_text=plain), "S-XC-000")


# ---------------------------------------------------------------------------------------------------------
class TestStatusRule(unittest.TestCase):
    """Round 4 item 6: negative or conditional text after ACCEPTED voids the acceptance."""

    @classmethod
    def setUpClass(cls):
        sys.path.insert(0, str(REPO / "tooling" / "spec"))
        try:
            import gate
        finally:
            sys.path.pop(0)
        cls.gate = gate

    def test_negative_or_conditional_tails_are_not_acceptances(self):
        for cell in ("ACCEPTED " + chr(0x2014) + " pending owner sign-off", "ACCEPTED: not yet",
                     "ACCEPTED - NOT ACCEPTED", "ACCEPTED (by owner) " + chr(0x2014) + " awaiting legal",
                     "ACCEPTED, provisional " + chr(0x2014) + " expires 2026-01-01", "ACCEPTED; on hold",
                     "ACCEPTED " + chr(0x2014) + " suspended", "ACCEPTED " + chr(0x2014) + " draft",
                     "ACCEPTED " + chr(0x2014) + " proposed only", "ACCEPTED: no longer"):
            with self.subTest(cell=cell):
                self.assertFalse(self.gate._status_accepted(cell))

    def test_ordinary_acceptances_and_the_existing_tail_still_count(self):
        for cell in ("ACCEPTED", "ACCEPTED (owner, 2026-12-06)", "**ACCEPTED**", "ACCEPTED WITH CONDITIONS (team)",
                     "ACCEPTED, provisional", "ACCEPTED (owner, 2026-12-06): CI uses Xcode 26.6 on `macos-26`, "
                     "minimum macOS 26; no Xcode 27-only features until GitHub ships Xcode 27",
                     "ACCEPTED " + chr(0x2014) + " as confirmed existing requirement"):
            with self.subTest(cell=cell):
                self.assertTrue(self.gate._status_accepted(cell))

    def test_a_later_table_without_a_status_column_cancels_an_earlier_acceptance(self):
        head = "| ID | Decision | Status |\n|---|---|---|\n| D-60 | t | ACCEPTED |\n\n"
        later = "Notes\n\n| ID | Note |\n|---|---|\n| D-60 | t |\n"
        self.assertEqual(self.gate.decision_log_accepted(REPO, head), {"D-60"})
        self.assertEqual(self.gate.decision_log_accepted(REPO, head + later), set())


# ---------------------------------------------------------------------------------------------------------
class TestApprovalSnippet(R4Case):
    """Round 4 item 7: the gate prints a TOML snippet with quoted values."""

    def test_snippet_is_valid_toml_with_quoted_values(self):
        import tomllib
        sb, base = self.project()
        p = self.change(sb, base, PBX, app(("OTHER_CODE_SIGN_FLAGS", '"-o runtime"')))
        m = re.search(r"^    \[\[approval\]\]\n((?:    .*\n?)+)", p.stderr, re.M)
        self.assertIsNotNone(m, p.stderr)
        data = tomllib.loads("[[approval]]\n" + "\n".join(l.strip() for l in m.group(1).splitlines()
                                                          if not l.strip().startswith("#")) + "\n")
        a = data["approval"][0]
        self.assertEqual((a["type"], a["code"], a["file"]), ("xcode_setting", "S-XC-003", PBX))
        self.assertRegex(a["sha256"], r"^[0-9a-f]{64}$")

    def test_file_names_with_odd_characters_are_escaped(self):
        import tomllib
        sys.path.insert(0, str(REPO / "tooling" / "spec"))
        try:
            import gate
        finally:
            sys.path.pop(0)
        for name in ('a b/"c".entitlements', "a" + BS + "b.entitlements", "n\nl.entitlements", "é\U0001F600.x"):
            with self.subTest(name=name):
                self.assertEqual(tomllib.loads(f"f = {gate._toml_quote(name)}\n")["f"], name)


# ---------------------------------------------------------------------------------------------------------
class TestMacosEntryWithoutCases(XcCase):
    """Round 4 item 8: a macOS test entry that lists no cases is V-TST-009 (like the Linux runners), not V-SKP-001."""

    def test_empty_cases_is_V_TST_009(self):
        e = mac_entry("T-MAC-1", ["AC-DOC-002"], [])
        sb, xc_dir, shim = self.setup_xc(sample(), tests_toml=default_tests_toml(e), swift=True)
        p = self.pr(sb, xc_dir, shim)
        self.assertIn("V-TST-009", p.codes, p.all_text)
        self.assertNotIn("V-SKP-001", p.codes, p.all_text)


if __name__ == "__main__":
    unittest.main()
