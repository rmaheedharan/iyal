"""Black-box tests for the inputs the Xcode checks must read exactly (GATE-OD-001, round 2 findings). (split part.)

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""

import unittest  # noqa: F401
from neg_xcode_inputs_common import *  # noqa: F401,F403


# ---------------------------------------------------------------- names and submodules
class TestFileNamesAndSubmodules(InputCase):
    def test_project_file_with_the_wrong_case_is_refused_and_still_scanned(self):
        sb, base = self.project()
        sb.write("A/A.xcodeproj/project.PBXPROJ", pbx(scripts=[(SCRIPT_ID, script_obj())]))
        sb.commit_all("c")
        p = sb.run(["static", "--base", base])
        self.assertXC(p, "S-XC-000")
        self.assertIn("S-XC-001", p.codes, p.stderr)

    def test_xcode_files_are_found_whatever_their_case(self):
        cases = (
            ("App/App.Entitlements", entitlements(**{SB_KEY: True, TASK: True}), "S-XC-004"),
            ("App/App.xcodeproj/xcshareddata/xcschemes/X.XCScheme", self._scheme(), "S-XC-002"),
            ("Package.SWIFT", RISKY_MANIFEST, "S-XC-001"),
            ("PACKAGE.RESOLVED", "{}\n", "S-XC-001"),
            ("Plans/T.XCTESTPLAN", "{}\n", "S-XC-001"),
            ("Config/App.XCCONFIG", "ENABLE_HARDENED_RUNTIME = NO\n", "S-XC-003"),
        )
        for path, text, code in cases:
            with self.subTest(path=path):
                sb, base = self.project()
                self.assertXC(self.change(sb, base, path, text), code)

    @staticmethod
    def _scheme():
        from test_neg_xcode import scheme
        return scheme(pre=("Run Script", "echo pre"))

    def test_two_paths_that_differ_only_by_case_are_refused(self):
        sb, base = self.project()
        # Built in the Git index, not the working tree: a case-insensitive file system (the default on macOS) would
        # make the second write replace the first and hide the very commit that a Linux machine can create.
        for name, body in (("App/a.txt", "one\n"), ("App/A.txt", "two\n")):
            blob = self._blob(sb, body)
            sb.git_raw("update-index", "--add", "--cacheinfo", f"100644,{blob},{name}")
        sb.git_raw("-c", "core.hooksPath=/dev/null", "commit", "-q", "-m", "c")
        p = sb.run(["static", "--base", base])
        self.assertXC(p, "S-XC-000")
        self.assertIn("differs only by case", p.stderr)

    @staticmethod
    def _blob(sb, body):
        r = subprocess.run(["git", "-C", str(sb.repo), "hash-object", "-w", "--stdin"], input=body, text=True,
                           capture_output=True, env=sb.genv(), check=True, timeout=60)
        return r.stdout.strip()

    def _submodule(self, sb):
        sha = sb.git("rev-parse", "HEAD").strip()
        sb.git_raw("update-index", "--add", "--cacheinfo", f"160000,{sha},Sub")

    def test_submodule_is_refused_in_commit_mode(self):
        sb, base = self.project()
        self._submodule(sb)
        p = sb.run(["commit"])
        self.assertNotEqual(p.returncode, 0, p.stderr)
        self.assertIn("S-XC-000", p.codes)
        self.assertIn("submodule", p.stderr.lower())

    def test_submodule_is_refused_in_pr_and_push_modes(self):
        sb, base = self.project()
        self._submodule(sb)
        sb.git_raw("-c", "core.hooksPath=/dev/null", "commit", "-q", "-m", "add submodule")
        for args in (["pr", "--base", base], ["push", "--base", base, "--head", "HEAD"]):
            with self.subTest(mode=args[0]):
                p = sb.run(args)
                self.assertNotEqual(p.returncode, 0, p.stderr)
                self.assertIn("S-XC-000", p.codes, p.stderr)
                self.assertIn("submodule", p.stderr.lower())

# ---------------------------------------------------------------- xcconfig files
class TestXcconfigFiles(InputCase):
    CFG = "Config/App.xcconfig"

    def _cfg(self, text, path=CFG, extra=None):
        sb, base = self.project(extra=extra)
        return sb, base, self.change(sb, base, path, text)

    def test_watched_settings_in_an_xcconfig_are_raised_without_any_project_change(self):
        cases = (("ENABLE_HARDENED_RUNTIME = NO", "S-XC-003"), ("OTHER_CODE_SIGN_FLAGS = -o runtime", "S-XC-003"),
                 ("CODE_SIGN_IDENTITY = -", "S-XC-003"), ("CODE_SIGN_ENTITLEMENTS = App/App.entitlements", "S-XC-004"),
                 ("RUNTIME_EXCEPTION_X = YES", "S-XC-004"), ("ENABLE_APP_SANDBOX = NO", "S-XC-004"), ("CC = x", "S-XC-001"))
        for line, code in cases:
            with self.subTest(line=line):
                _, _, p = self._cfg(line + "\n")
                self.assertXC(p, code)

    def test_xcconfig_with_ordinary_settings_and_comments_is_clean(self):
        _, _, p = self._cfg("// a comment\nPRODUCT_NAME = X\n", path="Config/Other.xcconfig")
        self.assertAllow(p)
        self.assertNoXC(p)

    def test_xcconfig_name_is_matched_whatever_the_case(self):
        _, _, p = self._cfg("ENABLE_HARDENED_RUNTIME = NO\n", path="Config/APP.XCCONFIG")
        self.assertXC(p, "S-XC-003")

    def test_includes_that_leave_the_repository_or_use_variables_are_refused(self):
        for inc in ('#include "../x.xcconfig"', '#include "/abs.xcconfig"', '#include "$(SRCROOT)/x.xcconfig"',
                    "this line is garbage"):
            with self.subTest(inc=inc):
                _, _, p = self._cfg(inc + "\n", path="Config/Other.xcconfig")
                self.assertXC(p, "S-XC-000")

    def test_include_of_a_sibling_file_is_clean(self):
        # The base already holds the include line, so the include itself is not a change (a new one is, see below).
        inc = '#include "Other.xcconfig"\n'
        _, _, p = self._cfg(inc + "PRODUCT_NAME = X\n", path="Config/Debug.xcconfig",
                            extra={"Config/Debug.xcconfig": inc})
        self.assertAllow(p)
        self.assertNoXC(p)

    def test_base_configuration_reference_new_or_changed_is_a_change(self):
        ref1 = (f"\t\t{oid('R001')} = {{\n\t\t\tisa = PBXFileReference;\n\t\t\tpath = \"Config/App.xcconfig\";\n\t\t}};\n"
                f"\t\t{oid('R002')} = {{\n\t\t\tisa = PBXFileReference;\n\t\t\tpath = \"Config/Other.xcconfig\";\n\t\t}};\n")
        plain = insert_objects(pbx(), ref1)
        with_ref = add_config_attr(plain, "C101", f"baseConfigurationReference = {oid('R001')};")
        p = self.expect(with_ref, "S-XC-003", base_text=plain)
        self.assertIn("Config/App.xcconfig", p.stderr)
        other = add_config_attr(plain, "C101", f"baseConfigurationReference = {oid('R002')};")
        p = self.expect(other, "S-XC-003", base_text=with_ref)
        self.assertIn("Config/Other.xcconfig", p.stderr)

    def test_xcconfig_approval_stays_valid_on_the_next_commit(self):
        sb, base = self.project()
        digest = H("S-XC-003", self.CFG, "ENABLE_HARDENED_RUNTIME = NO;")
        sb.write("spec/approvals.toml", approval_entry("S-XC-003", self.CFG, digest))
        p = self.change(sb, base, self.CFG, "ENABLE_HARDENED_RUNTIME = NO\n")
        self.assertAllow(p, not_codes=("S-XC-003",))
        head = sb.git("rev-parse", "HEAD").strip()
        sb.write("README.md", "x\n")
        sb.commit_all("unrelated")
        self.assertAllow(sb.run(["static", "--base", head]), not_codes=("S-XC-003",))

# ---------------------------------------------------------------- build-time objects
class TestBuildTimeObjectChanges(InputCase):
    def test_script_that_reads_its_input_files_is_changed_when_the_input_list_changes(self):
        def make(inp):
            return pbx(scripts=[(SCRIPT_ID, script_with('$SCRIPT_INPUT_FILE_0').replace(
                "files = (\n\t\t\t);", f"files = (\n\t\t\t);\n\t\t\tinputPaths = (\n\t\t\t\t{inp},\n\t\t\t);"))])
        self.expect(make("evil.sh"), "S-XC-001", base_text=make("ok.sh"))

    def test_copy_of_an_existing_script_under_a_new_id_is_new(self):
        other = "B0000000000000000000A002"
        both = pbx(scripts=[(SCRIPT_ID, script_obj()), (other, script_obj(sid=other))])
        p = self.expect(both, "S-XC-001", base_text=pbx(scripts=[(SCRIPT_ID, script_obj())]))
        self.assertIn(other, p.stderr)
        self.assertNotIn(f"object {SCRIPT_ID})", p.stderr)

    def test_same_script_owned_by_a_second_target_is_a_change(self):
        one = pbx(scripts=[(SCRIPT_ID, script_obj())])
        two = swap(one, "buildConfigurationList = B0000000000000000000L002;\n\t\t\tbuildPhases = (\n\t\t\t);",
                   "buildConfigurationList = B0000000000000000000L002;\n\t\t\tbuildPhases = (\n"
                   f"\t\t\t\t{SCRIPT_ID} /* Run Script */,\n\t\t\t);")
        self.expect(two, "S-XC-001", base_text=one)

    def test_changing_only_a_script_flag_or_shell_is_a_change(self):
        base_text = pbx(scripts=[(SCRIPT_ID, script_obj())])
        for label, obj in (("deployment flag", script_with(runOnlyForDeploymentPostprocessing="1")),
                           ("shell path", script_with(shellPath="/bin/zsh"))):
            with self.subTest(label):
                self.expect(pbx(scripts=[(SCRIPT_ID, obj)]), "S-XC-001", base_text=base_text)

    def test_build_rule_with_a_script_is_new_build_time_code(self):
        rule = (f"\t\t{oid('R100')} = {{\n\t\t\tisa = PBXBuildRule;\n\t\t\tcompilerSpec = com.apple.compilers.proxy.script;\n"
                "\t\t\tfilePatterns = \"*.x\";\n\t\t\tfileType = pattern.proxy;\n\t\t\tscript = \"echo hi\";\n\t\t};\n")
        self.expect(insert_objects(pbx(), rule), "S-XC-001")

    def test_legacy_target_is_new_build_time_code(self):
        legacy = (f"\t\t{oid('G100')} = {{\n\t\t\tisa = PBXLegacyTarget;\n\t\t\tbuildToolPath = /usr/bin/make;\n"
                  "\t\t\tname = Legacy;\n\t\t};\n")
        self.expect(insert_objects(pbx(), legacy), "S-XC-001")

# ---------------------------------------------------------------- unresolvable base
class TestUnresolvableBase(InputCase):
    ZERO = "0" * 40

    def test_pr_and_push_with_an_unknown_base_and_a_project_never_pass(self):
        sb, _ = self.project()
        sb.write("README.md", "x\n")
        sb.commit_all("c")
        for args in (["pr", "--base", self.ZERO], ["push", "--base", self.ZERO, "--head", "HEAD"]):
            with self.subTest(mode=args[0]):
                p = sb.run(args)
                self.assertNotIn(p.returncode, (0, 11), p.stderr)
                self.assertNotEqual(p.returncode, 0)


if __name__ == "__main__":
    unittest.main()
