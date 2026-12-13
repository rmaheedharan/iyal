"""Black-box tests for the round 3 fixes of the Xcode checks (GATE-OD-001, re-review of 2026-12-06/07).

Groups: variables and tool-path flags, includes, the Package.swift token stream, signing-path and entitlement
details, deleted files, line-ending characters, the Package.swift lexer, replay of state approvals (owner object id,
product type, configuration list), the printed approval line, and a few source-level checks.

Hostile inputs are built at runtime from small pieces (never stored as one literal). URLs and paths use the
`.invalid` TLD or `/tmp`, and nothing is ever run: the gate only reads text.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import ast
import re
import sys
import unittest
from pathlib import Path

from gate_harness import PROTECTED_GLOBS, codeowners_text
from test_neg_xcode import (APP_TYPE, ENT, GOOD_ENT, PBX, SB_KEY, TEST_TYPE, H, app_scope, approval_entry,
                            entitlements, oid, pbx, scope)
from test_neg_xcode_inputs import (APP_BASE, InputCase, add_config_attr, ent_raw, insert_objects, needed, swap)
from test_neg_xcode_packages import BASE as PKG_BASE, PASSING as PKG_PASSING, with_lib_args, with_target, edit

REPO = Path(__file__).resolve().parents[2]
CR, VT, FF, NEL, LS, PS = "\r", "\x0b", "\x0c", "\x85", " ", " "
CFG = "Config/App.xcconfig"
PKG = "Packages/Lib/Package.swift"
EVIL_URL = "https://evil." + "invalid/x.git"
APPEND_DEP = 'package.dependencies.append(.package(url: "' + EVIL_URL + '", from: "1.0.0"))'
HR_NO = "ENABLE_HARDENED_RUNTIME = NO;"
PROJECT_NO = (("SDKROOT", "macosx"), ("ENABLE_HARDENED_RUNTIME", "NO"))


def app(*pairs):
    return pbx(app_settings=APP_BASE + tuple(pairs))


def codes_of(p):
    return set(p.codes)


class R3Case(InputCase):
    def probe(self, text, path=PBX, base_text=None, extra=None):
        """Commit `text` over a clean (or given) base and run static. Returns the process."""
        sb, base = self.project(base_text, extra=extra) if path == PBX else self.project(extra=extra)
        return self.change(sb, base, path, text)

    def assertHas(self, p, *codes):
        self.assertNotEqual(p.returncode, 0, p.stderr)
        for c in codes:
            self.assertIn(c, p.codes, f"codes={sorted(p.codes)}\n{p.stderr}")

    def assertLacks(self, p, *codes):
        for c in codes:
            self.assertNotIn(c, p.codes, f"codes={sorted(p.codes)}\n{p.stderr}")


# ---------------------------------------------------------------------------------------------------------
class TestVariablesAndToolFlags(R3Case):
    """Items 1-4: a variable cannot carry a flag past the check; tool-path flags are findings."""

    MOVED = '"-Xfrontend -load-plugin-library -Xfrontend /tmp/e.dylib"'

    def test_flag_moved_into_a_variable_in_the_project_file(self):
        base = app(("OTHER_SWIFT_FLAGS", '"$(MYF)"'))
        p = self.probe(app(("OTHER_SWIFT_FLAGS", '"$(MYF)"'), ("MYF", self.MOVED)), base_text=base)
        self.assertHas(p, "S-XC-000", "S-XC-001")

    def test_flag_moved_into_a_variable_in_an_xcconfig(self):
        sb, base = self.project(extra={CFG: "OTHER_SWIFT_FLAGS = $(MYF)\n"})
        p = self.change(sb, base, CFG, "OTHER_SWIFT_FLAGS = $(MYF)\nMYF = -Xfrontend -load-plugin-library "
                                       "-Xfrontend /tmp/e.dylib\n")
        self.assertHas(p, "S-XC-000", "S-XC-001")

    def test_foreign_variable_in_a_watched_key_is_S_XC_000(self):
        p = self.probe(app(("CC", '"$(MYCC)"')))
        self.assertHas(p, "S-XC-000")
        sb, base = self.project()
        self.assertHas(self.change(sb, base, CFG, "CC = $(MYCC)\n"), "S-XC-000")

    def test_tool_path_flags_are_S_XC_001_in_a_project_file_and_in_an_xcconfig(self):
        cases = (("OTHER_LDFLAGS", "-fuse-ld=/tmp/e"), ("OTHER_LDFLAGS", "--ld-path=/tmp/e"),
                 ("OTHER_LDFLAGS", "-B/tmp/e"), ("OTHER_SWIFT_FLAGS", "-tools-directory /tmp/e"))
        for key, val in cases:
            for where_key in (key, "MYF"):  # also stored in a key the gate does not watch by name
                with self.subTest(key=where_key, value=val, file="pbxproj"):
                    self.assertHas(self.probe(app((where_key, f'"{val}"'))), "S-XC-001")
                with self.subTest(key=where_key, value=val, file="xcconfig"):
                    sb, base = self.project()
                    self.assertHas(self.change(sb, base, CFG, f"{where_key} = {val}\n"), "S-XC-001")

    def test_allowed_flag_spellings_are_clean(self):
        # Round 4: every FLAGS setting is change-detected, so a new value is an approvable S-XC-001 change
        # finding. These spellings are plain values: never S-XC-000, and clean when unchanged from the base.
        for val in ('"$(inherited) -lfoo"', '"-Wl,-bundle"', '"-L$(SRCROOT)/x"', '"-lfoo"'):
            with self.subTest(value=val, file="pbxproj"):
                p = self.probe(app(("OTHER_LDFLAGS", val)))
                self.assertLacks(p, "S-XC-000")
                self.assertHas(p, "S-XC-001")
                self.assertAllow(self.probe(app(("OTHER_LDFLAGS", val)), base_text=app(("OTHER_LDFLAGS", val))))
            with self.subTest(value=val, file="xcconfig"):
                sb, base = self.project()
                p = self.change(sb, base, "Config/Other.xcconfig", f"OTHER_LDFLAGS = {val.strip(chr(34))}\n")
                self.assertLacks(p, "S-XC-000")
                self.assertHas(p, "S-XC-001")
                sb, base = self.project(extra={"Config/Other.xcconfig": f"OTHER_LDFLAGS = {val.strip(chr(34))}\n"})
                sb.write("README.md", "x\n")
                sb.commit_all("unrelated")
                p = sb.run(["static", "--base", base])
                self.assertAllow(p)
                self.assertNoXC(p)


# ---------------------------------------------------------------------------------------------------------
class TestIncludes(R3Case):
    """Items 5-7."""

    REF = (f"\t\t{oid('R001')} = {{\n\t\t\tisa = PBXFileReference;\n\t\t\tpath = \"%s\";\n\t\t}};\n")

    def test_include_of_a_file_that_is_not_an_xcconfig_is_S_XC_000(self):
        sb, base = self.project()
        self.assertHas(self.change(sb, base, CFG, '#include "hr.inc"\n'), "S-XC-000")

    def test_base_configuration_reference_to_a_non_xcconfig_file_is_S_XC_000(self):
        plain = insert_objects(pbx(), self.REF % "Config/hr.inc")
        head = add_config_attr(plain, "C101", f"baseConfigurationReference = {oid('R001')};")
        self.assertHas(self.probe(head, base_text=plain), "S-XC-000")

    def test_upper_case_xcconfig_suffix_is_accepted(self):
        inc = '#include "Other.XCCONFIG"\n'
        sb, base = self.project(extra={"Config/Debug.xcconfig": inc})
        p = self.change(sb, base, "Config/Debug.xcconfig", inc + "PRODUCT_NAME = X\n")
        self.assertAllow(p)
        self.assertNoXC(p)
        plain = insert_objects(pbx(), self.REF % "Config/App.XCCONFIG")
        with_ref = add_config_attr(plain, "C101", f"baseConfigurationReference = {oid('R001')};")
        # Round 7: a base configuration must be a tracked file (SRCROOT is App/), so the file is committed too.
        self.assertLacks(self.probe(with_ref, base_text=with_ref + "\n", extra={"App/Config/App.XCCONFIG": "\n"}),
                         "S-XC-000")

    def test_new_include_line_is_a_change_finding_and_can_be_approved_once(self):
        tests_cfg = "Config/Tests.xcconfig"
        sb, base = self.project(extra={CFG: "PRODUCT_NAME = X\n", tests_cfg: "PRODUCT_NAME = T\n"})
        head = 'PRODUCT_NAME = X\n#include "Tests.xcconfig"\n'
        p = self.change(sb, base, CFG, head)
        self.assertXC(p, "S-XC-003")
        wanted = needed(p, "S-XC-003")
        self.assertEqual(len(wanted), 1, p.stderr)
        sb.write("spec/approvals.toml", approval_entry("S-XC-003", CFG, wanted[0]))
        c1 = sb.commit_all("approve the include")
        self.assertAllow(sb.run(["static", "--base", base]), not_codes=("S-XC-003",))
        # the same include line, unchanged in a later commit: no finding
        sb.write("README.md", "x\n")
        c2 = sb.commit_all("unrelated")
        self.assertAllow(sb.run(["static", "--base", c1]), not_codes=("S-XC-003",))
        # removing the include line is a finding
        sb.write(CFG, "PRODUCT_NAME = X\n")
        c3 = sb.commit_all("remove the include")
        self.assertXC(sb.run(["static", "--base", c2]), "S-XC-003")
        # adding it back is a finding again, and the approval id of the first use cannot be used a second time
        sb.write(CFG, head)
        sb.commit_all("add it back")
        self.assertXC(sb.run(["static", "--base", c3]), "S-XC-003")


# ---------------------------------------------------------------------------------------------------------
class TestManifestTokenStream(R3Case):
    """Items 8-10: a manifest that holds constructs outside the vocabulary is reviewed on any code change."""

    CODE = ('import PackageDescription\nlet p = Process()\np.executableURL = URL(fileURLWithPath: "%s")\n'
            'try? p.run()\nlet package = Package(name: "A")\n')

    def _manifest(self, base, head):
        sb, b = self.project(extra={PKG: base})
        return self.change(sb, b, PKG, head)

    def test_changed_path_inside_an_approved_unknown_construct_is_a_finding(self):
        p = self._manifest(self.CODE % "/bin/true", self.CODE % "/tmp/evil.sh")
        self.assertXC(p, "S-XC-001")

    def test_changed_condition_in_a_manifest_that_holds_a_conditional_is_a_finding(self):
        text = '#if os(Linux)\nlet package = Package(name: "A")\n#endif\n'
        self.assertXC(self._manifest(text, text.replace("Linux", "macOS")), "S-XC-001")

    def test_comment_only_change_in_such_a_manifest_is_clean(self):
        base = self.CODE % "/bin/true"
        p = self._manifest(base, base.replace("let package", "// a note\nlet package"))
        self.assertAllow(p, not_codes=("S-XC-001",))
        text = '#if os(Linux)\nlet package = Package(name: "A")\n#endif\n'
        self.assertAllow(self._manifest(text, "// a note\n" + text), not_codes=("S-XC-001",))

    def test_plain_target_added_to_a_vocabulary_only_manifest_is_clean(self):
        p = self._manifest(PKG_BASE, PKG_PASSING["plain target added"])
        self.assertAllow(p, not_codes=("S-XC-001",))


# ---------------------------------------------------------------------------------------------------------
class TestSigningPathsAndEntitlementValues(R3Case):
    """Items 11, 12, 14."""

    def test_entitlements_path_that_the_gate_cannot_scan_is_S_XC_000(self):
        for val in ("$(SRCROOT)/../../tmp/x.entitlements", "/tmp/x.entitlements", "$(FOO)/x.entitlements"):
            with self.subTest(value=val, file="pbxproj"):
                self.assertHas(self.probe(pbx(app_settings=(("ENABLE_HARDENED_RUNTIME", "YES"),
                                                            ("CODE_SIGN_ENTITLEMENTS", f'"{val}"')))), "S-XC-000")
            with self.subTest(value=val, file="xcconfig"):
                sb, base = self.project()
                self.assertHas(self.change(sb, base, CFG, f"CODE_SIGN_ENTITLEMENTS = {val}\n"), "S-XC-000")

    def test_entitlements_path_below_srcroot_is_not_S_XC_000(self):
        val = "$(SRCROOT)/App/x.entitlements"
        p = self.probe(pbx(app_settings=(("ENABLE_HARDENED_RUNTIME", "YES"), ("CODE_SIGN_ENTITLEMENTS", f'"{val}"'))))
        self.assertLacks(p, "S-XC-000")
        sb, base = self.project()
        self.assertLacks(self.change(sb, base, CFG, f"CODE_SIGN_ENTITLEMENTS = {val}\n"), "S-XC-000")

    def _with_sandbox_value(self, xml):
        return ent_raw("\t<key>com.apple.security.network.client</key>\n\t<true/>\n").replace(
            f"<key>{SB_KEY}</key>\n\t<true/>", f"<key>{SB_KEY}</key>\n\t{xml}", 1)

    def test_sandbox_value_that_is_not_true_is_S_XC_004(self):
        for xml in ("<string>NO</string>", "<integer>0</integer>", "<false/>", "<string>YES</string>"):
            with self.subTest(value=xml):
                sb, base = self.project()
                self.assertXC(self.change(sb, base, ENT, self._with_sandbox_value(xml)), "S-XC-004")

    def test_sandbox_value_true_is_clean(self):
        sb, base = self.project()
        p = self.change(sb, base, ENT, self._with_sandbox_value("<true/>"))
        self.assertAllow(p)
        self.assertNoXC(p)

    def test_native_target_without_a_product_type_is_an_unknown_product_type(self):
        no_type = swap(pbx(), f'\t\t\tproductType = "{APP_TYPE}";\n', "")
        p = self.probe(no_type + "\n", base_text=no_type)
        self.assertXC(p, "S-XC-003")
        self.assertIn("unknown product type", p.stderr)


# ---------------------------------------------------------------------------------------------------------
class TestDeletedFiles(R3Case):
    """Item 13: deleting a pinned or protective file is a finding in commit, pr and push mode."""

    RESOLVED = "Packages/Lib/Package.resolved"
    PLAN = "App/App.xctestplan"

    def _setup(self):
        return self.project(extra={self.RESOLVED: "{}\n", self.PLAN: "{}\n", PKG: PKG_PASSING["comment only"]})

    def _delete_and_run(self, path, mode):
        sb, base = self._setup()
        (sb.repo / path).unlink()
        if mode == "commit":
            sb.stage(path)
            return sb.run(["commit"])
        sb.commit_all("delete")
        if mode == "pr":
            return sb.run(["pr", "--base", base])
        return sb.run(["push", "--base", base, "--head", "HEAD"])

    def test_deleting_package_resolved_or_a_test_plan_is_S_XC_001_in_every_mode(self):
        for mode in ("commit", "pr", "push"):
            for path in (self.RESOLVED, self.PLAN):
                with self.subTest(mode=mode, path=path):
                    p = self._delete_and_run(path, mode)
                    self.assertHas(p, "S-XC-001")
                    self.assertIn(path, p.stderr)

    def test_deleting_an_entitlements_file_is_S_XC_004_in_every_mode(self):
        for mode in ("commit", "pr", "push"):
            with self.subTest(mode=mode):
                p = self._delete_and_run(ENT, mode)
                self.assertHas(p, "S-XC-004")
                self.assertIn(ENT, p.stderr)

    def test_a_rename_is_a_deletion_finding_and_a_new_file_finding(self):
        sb, base = self._setup()
        new = "Packages/Other/Package.resolved"
        (sb.repo / "Packages/Other").mkdir(parents=True)
        (sb.repo / self.RESOLVED).rename(sb.repo / new)
        sb.commit_all("rename")
        p = sb.run(["static", "--base", base])
        self.assertXC(p, "S-XC-001")
        lines = [l for l in p.stderr.splitlines() if l.startswith("S-XC-001")]
        self.assertTrue(any(self.RESOLVED in l and "deleted" in l for l in lines), p.stderr)
        self.assertTrue(any(new in l and "deleted" not in l for l in lines), p.stderr)

    def test_deleting_package_swift_is_not_an_S_XC_finding(self):
        sb, base = self._setup()
        (sb.repo / PKG).unlink()
        sb.commit_all("delete the manifest")
        p = sb.run(["static", "--base", base])
        self.assertNoXC(p)

    def test_deleted_file_approval_is_a_single_use_change_approval(self):
        sb, base = self._setup()
        (sb.repo / self.RESOLVED).unlink()
        sb.commit_all("delete")
        p = sb.run(["static", "--base", base])
        wanted = needed(p, "S-XC-001")
        self.assertEqual(len(wanted), 1, p.stderr)
        sb.write("spec/approvals.toml", approval_entry("S-XC-001", self.RESOLVED, wanted[0]))
        sb.commit_all("approve")
        self.assertAllow(sb.run(["static", "--base", base]), not_codes=("S-XC-001",))


# ---------------------------------------------------------------------------------------------------------
class TestLineEndingCharacters(R3Case):
    """Items 17, 18: readers disagree on where a comment ends, so only LF and CRLF are accepted."""

    def test_text_hidden_after_a_lone_cr_in_a_project_file_is_S_XC_000(self):
        hidden = (f"// note{CR} S1 = {{isa = PBXShellScriptBuildPhase; shellPath = /bin/sh; "
                  "shellScript = \"echo x\";};\n")
        self.assertHas(self.probe(insert_objects(pbx(), hidden)), "S-XC-000")

    def test_second_setting_hidden_after_a_lone_cr_is_S_XC_000(self):
        text = swap(pbx(), "\t\t\t\tENABLE_HARDENED_RUNTIME = YES;\n",
                    f"\t\t\t\tENABLE_HARDENED_RUNTIME = YES; // x{CR} ENABLE_HARDENED_RUNTIME = NO;\n")
        self.assertHas(self.probe(text), "S-XC-000")

    def test_odd_line_ending_characters_anywhere_in_a_project_file_are_S_XC_000(self):
        for name, ch in (("CR", CR), ("VT", VT), ("FF", FF), ("NEL", NEL), ("LS", LS), ("PS", PS)):
            with self.subTest(char=name, where="comment"):
                self.assertHas(self.probe(swap(pbx(), "// !$*UTF8*$!\n", f"// !$*UTF8*$!{ch} x\n")), "S-XC-000")
            with self.subTest(char=name, where="string"):
                text = pbx(project_settings=(("SDKROOT", "macosx"), ("PRODUCT_NAME", f'"a{ch}b"')))
                self.assertHas(self.probe(text), "S-XC-000")

    def test_crlf_project_file_gives_the_same_findings_as_the_lf_file(self):
        lf = pbx(project_settings=PROJECT_NO)
        sb1, b1 = self.project()
        p1 = self.change(sb1, b1, PBX, lf)
        sb2, b2 = self.project()
        p2 = self.change(sb2, b2, PBX, lf.replace("\n", "\r\n"))
        self.assertXC(p1, "S-XC-003")
        self.assertXC(p2, "S-XC-003")
        self.assertEqual(sorted(needed(p1, "S-XC-003")), sorted(needed(p2, "S-XC-003")), p2.stderr)
        self.assertEqual(p1.codes, p2.codes)

    def test_odd_line_ending_characters_in_an_xcconfig_are_S_XC_000(self):
        for name, ch in (("CR", CR), ("VT", VT), ("FF", FF), ("LS", LS)):
            with self.subTest(char=name):
                sb, base = self.project()
                p = self.change(sb, base, CFG, f"PRODUCT_NAME = X // c{ch}ENABLE_HARDENED_RUNTIME = NO\n")
                self.assertHas(p, "S-XC-000")

    def test_crlf_xcconfig_still_raises_its_setting(self):
        sb, base = self.project()
        self.assertXC(self.change(sb, base, CFG, "ENABLE_HARDENED_RUNTIME = NO\r\nPRODUCT_NAME = X\r\n"), "S-XC-003")


# ---------------------------------------------------------------------------------------------------------
class TestManifestLexer(R3Case):
    """Items 19-22, 27."""

    def _new(self, text, path=PKG):
        sb, base = self.project()
        return self.change(sb, base, path, text)

    def _changed(self, text, base=PKG_BASE, path=PKG):
        sb, b = self.project(extra={path: base})
        return self.change(sb, b, path, text)

    def test_code_after_a_lone_cr_comment_cannot_be_classified(self):
        p = self._changed(PKG_BASE + f"// note{CR}" + APPEND_DEP + "\n")
        self.assertXC(p, "S-XC-001")
        self.assertIn("cannot be classified", p.stderr)

    def test_regex_literals_and_slashes_cannot_be_classified(self):
        head6 = "// swift-tools-version:6.0\nimport PackageDescription\n"
        base6 = head6 + 'let package = Package(name: "A")\n'
        forms = ("let name = /C\\//; " + APPEND_DEP + "\n", "let name = #/x/#\n", "let a = b / c\n")
        for body in forms:
            with self.subTest(body=body[:24]):
                p = self._changed(head6 + 'let package = Package(name: "A")\n' + body, base=base6)
                self.assertXC(p, "S-XC-001")
                self.assertIn("cannot be classified", p.stderr)

    def test_versioned_manifest_gets_the_same_rule(self):
        path = "Packages/Lib/Package@swift-6.0.swift"
        for label, text in (("cr comment", PKG_BASE + f"// note{CR}" + APPEND_DEP + "\n"),
                            ("regex", "// swift-tools-version:6.0\nimport PackageDescription\nlet name = /C\\//; "
                             + APPEND_DEP + "\n")):
            with self.subTest(label):
                self.assertXC(self._new(text, path), "S-XC-001")

    def test_package_at_swift_glob_is_code_owned_and_in_the_protected_list(self):
        glob = "**/Package@swift-*.swift"
        self.assertIn(glob, PROTECTED_GLOBS)
        self.assertIn(glob + " @rmaheedharan", (REPO / ".github/CODEOWNERS").read_text().splitlines())
        sb = self.sandbox(codeowners=False, commit=False)
        sb.write(".github/CODEOWNERS", codeowners_text(skip=(glob,)))
        sb.commit_all()
        p = sb.run(["pr", "--base", "HEAD"])
        self.assertIn("S-PP-002", p.codes, p.stderr)
        self.assertTrue(any(glob in f["message"] or glob in f["ref"]
                            for f in p.report["findings"] if f["code"] == "S-PP-002"), p.stderr)
        self.assertNoCode(self.sandbox().run(["pr", "--base", "HEAD"]), "S-PP-002")

    def test_gate_and_harness_protected_lists_agree(self):
        sys.path.insert(0, str(REPO / "tooling" / "spec"))
        try:
            import static_checks
        finally:
            sys.path.pop(0)
        self.assertEqual(sorted(static_checks.PROTECTED_GLOBS), sorted(PROTECTED_GLOBS))

    def test_crlf_manifest_edits_are_judged_like_lf(self):
        crlf = lambda s: s.replace("\n", "\r\n")
        p = self._changed(crlf(PKG_PASSING["plain target added"]), base=crlf(PKG_BASE))
        self.assertAllow(p, not_codes=("S-XC-001",))
        p = self._changed(crlf(PKG_PASSING["comment only"]), base=crlf(PKG_BASE))
        self.assertAllow(p, not_codes=("S-XC-001",))
        p = self._changed(crlf(edit('from: "1.0.0"', 'from: "2.0.0"')), base=crlf(PKG_BASE))
        self.assertXC(p, "S-XC-001")

    def test_raw_string_with_interpolation_is_risky(self):
        head = with_lib_args('path: #"Sources/\\#(Context.packageDirectory)"#')
        self.assertXC(self._changed(head), "S-XC-001")

    def test_tools_version_change_is_a_finding(self):
        self.assertXC(self._changed(edit("swift-tools-version: 5.9", "swift-tools-version: 6.0")), "S-XC-001")

    def test_pkg_config_and_header_search_path_are_findings(self):
        for label, text in (("pkgConfig", with_target('.systemLibrary(name: "S", pkgConfig: "x")')),
                            ("headerSearchPath", with_lib_args('cSettings: [.headerSearchPath("inc")]'))):
            with self.subTest(label):
                self.assertXC(self._changed(text), "S-XC-001")

    def test_non_ascii_identifier_outside_strings_cannot_be_classified(self):
        p = self._changed(PKG_BASE + "let " + chr(0xE9) + " = 1\n")
        self.assertXC(p, "S-XC-001")
        self.assertIn("cannot be classified", p.stderr)

    def test_non_ascii_text_inside_strings_and_comments_is_still_fine(self):
        text = PKG_BASE.replace("import PackageDescription\n", "import PackageDescription\n// " + chr(0xE9) + "\n", 1)
        self.assertAllow(self._changed(text), not_codes=("S-XC-001",))


# ---------------------------------------------------------------------------------------------------------
class TestReplayOfStateApprovals(R3Case):
    """Items 23-26: an approved state setting must not be moved onto another target or list."""

    TEST_NO = (("PRODUCT_NAME", "AppTests"), ("ENABLE_HARDENED_RUNTIME", "NO"))

    def _test_scope(self):
        return scope("target", "AppTests", "F002", TEST_TYPE)

    def _approved_test_target(self):
        """Base is clean; c1 = the test target sets HR=NO with an approval for both configurations."""
        sb, base = self.project()
        a = (approval_entry("S-XC-003", PBX, H("S-XC-003", self._test_scope(), "Debug", oid("C102"), HR_NO), n=1)
             + approval_entry("S-XC-003", PBX, H("S-XC-003", self._test_scope(), "Release", oid("C202"), HR_NO), n=2))
        sb.write("spec/approvals.toml", a)
        c1 = self.change(sb, base, PBX, pbx(test_settings=self.TEST_NO))
        self.assertAllow(c1, not_codes=("S-XC-003",))
        return sb, sb.git("rev-parse", "HEAD").strip(), pbx(test_settings=self.TEST_NO)

    def test_changed_product_type_voids_the_approval_and_is_a_change_finding(self):
        sb, c1, text = self._approved_test_target()
        sb.write(PBX, swap(text, f'productType = "{TEST_TYPE}"', f'productType = "{APP_TYPE}"'))
        sb.commit_all("make the test target an application")
        p = sb.run(["static", "--base", c1])
        self.assertXC(p, "S-XC-003")
        self.assertIn("changed product type", p.stderr)
        old = {H("S-XC-003", self._test_scope(), "Debug", oid("C102"), HR_NO),
               H("S-XC-003", self._test_scope(), "Release", oid("C202"), HR_NO)}
        got = set(needed(p, "S-XC-003"))
        self.assertTrue(got, p.stderr)
        self.assertFalse(old & got, "the old approval hashes must not be asked for again as if unchanged")
        new_scope = scope("target", "AppTests", "F002", APP_TYPE)
        self.assertIn(H("S-XC-003", new_scope, "Debug", oid("C102"), HR_NO), got)

    def test_pointing_the_app_at_the_test_targets_list_is_S_XC_000_and_a_change_finding(self):
        sb, c1, text = self._approved_test_target()
        sb.write(PBX, swap(text, f"buildConfigurationList = {oid('L001')};", f"buildConfigurationList = {oid('L002')};"))
        sb.commit_all("share the list")
        p = sb.run(["static", "--base", c1])
        self.assertXC(p, "S-XC-000")
        self.assertIn("more than one owner", p.stderr)
        self.assertIn("S-XC-003", p.codes, p.stderr)
        self.assertIn("changed product type or configuration list", p.stderr)

    def test_a_configuration_in_two_lists_is_S_XC_000(self):
        text = swap(pbx(), f"\t\t\t\t{oid('C102')},\n", f"\t\t\t\t{oid('C102')},\n\t\t\t\t{oid('C101')},\n")
        p = self.probe(text)
        self.assertHas(p, "S-XC-000")
        self.assertIn("more than one configuration list", p.stderr)

    def test_same_name_in_two_targets_gives_different_printed_hashes(self):
        extra = ""
        for suffix, name in (("C104", "Debug"), ("C204", "Release")):
            extra += (f"\t\t{oid(suffix)} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n"
                      f"\t\t\t\tENABLE_HARDENED_RUNTIME = NO;\n\t\t\t}};\n\t\t\tname = {name};\n\t\t}};\n")
        extra += (f"\t\t{oid('L004')} = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n"
                  f"\t\t\t\t{oid('C104')},\n\t\t\t\t{oid('C204')},\n\t\t\t);\n\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n"
                  f"\t\t{oid('F003')} = {{\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = {oid('L004')};\n"
                  f"\t\t\tbuildPhases = (\n\t\t\t);\n\t\t\tname = App;\n\t\t\tproductName = App;\n"
                  f"\t\t\tproductType = \"{APP_TYPE}\";\n\t\t}};\n")
        two = insert_objects(pbx(app_settings=(("ENABLE_HARDENED_RUNTIME", "NO"),)), extra)
        p = self.probe(two)
        self.assertXC(p, "S-XC-003")
        got = needed(p, "S-XC-003")
        self.assertEqual(len(got), 4, p.stderr)
        self.assertEqual(len(set(got)), 4, "same name and line in two targets must not share a hash")
        for owner, ids in (("F001", ("C101", "C201")), ("F003", ("C104", "C204"))):
            for cid, name in zip(ids, ("Debug", "Release")):
                self.assertIn(H("S-XC-003", scope("target", "App", owner, APP_TYPE), name, oid(cid), HR_NO), got)
        self.assertIn(oid("F003"), p.stderr)


# ---------------------------------------------------------------------------------------------------------
class TestPrintedApprovalLine(R3Case):
    """Item 31."""

    LINE = re.compile(r"^  approval line: type=xcode_setting code=(S-XC-00\d) file=(\S+) sha256=([0-9a-f]{64})(?: (\(.*\)))?$",
                      re.M)

    def _weak_entitlement(self, sb, base, mode):
        text = entitlements(**{SB_KEY: True, "com.apple.security.get-task-allow": True})
        if mode == "commit":
            sb.write(ENT, text)
            sb.stage(ENT)
            return sb.run(["commit"])
        sb.write(ENT, text)
        sb.commit_all("weaken")
        return sb.run(["pr", "--base", base])

    def test_state_finding_prints_an_approval_line_with_a_note_in_commit_and_pr_mode(self):
        for mode in ("commit", "pr"):
            with self.subTest(mode=mode):
                sb, base = self.project()
                p = self._weak_entitlement(sb, base, mode)
                self.assertHas(p, "S-XC-004")
                found = [m for m in self.LINE.finditer(p.stderr) if m.group(1) == "S-XC-004"]
                self.assertEqual(len(found), 1, p.stderr)
                self.assertEqual(found[0].group(2), ENT)
                self.assertIn("state approval", found[0].group(4) or "", p.stderr)

    def test_change_finding_prints_an_approval_line_without_the_state_note(self):
        sb, base = self.project()
        p = self.change(sb, base, PBX, app(("OTHER_CODE_SIGN_FLAGS", '"-o runtime"')))
        found = [m for m in self.LINE.finditer(p.stderr) if m.group(1) == "S-XC-003"]
        self.assertTrue(found, p.stderr)
        self.assertTrue(all(m.group(4) is None for m in found), p.stderr)

    def test_other_codes_print_an_approval_line_too(self):
        sb, base = self.project()
        from test_neg_xcode import script_obj, SCRIPT_ID
        p = self.change(sb, base, PBX, pbx(scripts=[(SCRIPT_ID, script_obj("echo hello"))]))
        self.assertEqual([m.group(1) for m in self.LINE.finditer(p.stderr)], ["S-XC-001"], p.stderr)

    def test_S_XC_000_prints_no_approval_line(self):
        sb, base = self.project()
        p = self.change(sb, base, PBX, "{ broken\n")
        self.assertXC(p, "S-XC-000")
        self.assertNotIn("approval line", p.stderr)
        self.assertNotIn("owner approval needed", p.stderr)

    def test_printed_hash_is_accepted_when_copied_into_an_approval(self):
        sb, base = self.project()
        p = self._weak_entitlement(sb, base, "pr")
        wanted = [m.group(3) for m in self.LINE.finditer(p.stderr) if m.group(1) == "S-XC-004"]
        sb.write("spec/approvals.toml", approval_entry("S-XC-004", ENT, wanted[0]))
        sb.commit_all("approve")
        self.assertAllow(sb.run(["static", "--base", base]), not_codes=("S-XC-004",))


# ---------------------------------------------------------------------------------------------------------
class TestSourceLevel(unittest.TestCase):
    """Item 15: the approval check cannot fall back to a module-global list of accepted decisions."""

    def test_validate_has_no_module_global_accepted_and_approved_needs_accepted(self):
        src = (REPO / "tooling/spec/validate.py").read_text(encoding="utf-8")
        self.assertIsNone(re.search(r"\b_ACCEPTED\b", src), "a module global _ACCEPTED is back")
        fn = [n for n in ast.walk(ast.parse(src)) if isinstance(n, ast.FunctionDef) and n.name == "_approved"]
        self.assertEqual(len(fn), 1)
        args = fn[0].args
        names = [a.arg for a in args.args]
        self.assertIn("accepted", names)
        n_default = len(args.defaults)
        required = names[:len(names) - n_default] if n_default else names
        self.assertIn("accepted", required, "`accepted` must have no default value")


if __name__ == "__main__":
    unittest.main()
