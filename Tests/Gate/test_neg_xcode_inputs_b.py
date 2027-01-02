"""Black-box tests for the inputs the Xcode checks must read exactly (GATE-OD-001, round 2 findings). (split part.)

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""

import unittest  # noqa: F401
from neg_xcode_inputs_common import *  # noqa: F401,F403


# ---------------------------------------------------------------- project file parser
class TestProjectParser(InputCase):
    def _hr(self, value):
        return pbx(project_settings=(("SDKROOT", "macosx"), ("ENABLE_HARDENED_RUNTIME", value)))

    def test_comment_opener_inside_an_unquoted_value_is_refused(self):
        for opener in ("//x", "/*x*/"):
            with self.subTest(opener=opener):
                self.expect(self._hr("YES" + opener), "S-XC-000")

    def test_comment_opener_inside_a_quoted_value_is_data(self):
        # Round 7: PRODUCT_NAME has a value shape (no slash), so `a//b /* c */` is no longer a clean value there. The
        # point of the test (a quoted comment opener is data, the file still parses) is kept with a setting that is
        # not allow-listed: it is read as a new-setting finding that shows the whole text, never as a parse failure.
        sb, base = self.project()
        p = self.change(sb, base, PBX, pbx(project_settings=(("SDKROOT", "macosx"), ("SOME_NOTE", '"a//b /* c */"'))))
        self.assertNotIn("S-XC-000", p.codes, p.stderr)
        self.assertIn("S-XC-001", p.codes)
        self.assertIn("a//b /* c */", p.stderr)

    def test_short_unicode_escape_in_a_value_is_refused(self):
        t = swap(pbx(scripts=[(SCRIPT_ID, script_obj())]), "isa = PBXShellScriptBuildPhase;",
                 'isa = "PBXShellScriptBuildPhas' + BS + 'U65";')
        self.expect(t, "S-XC-000")

    def test_short_unicode_escape_in_a_key_is_refused(self):
        t = swap(pbx(scripts=[(SCRIPT_ID, script_obj())]), "isa = PBXShellScriptBuildPhase;",
                 '"is' + BS + 'U61" = PBXShellScriptBuildPhase;')
        self.expect(t, "S-XC-000")

    def test_four_digit_unicode_escape_in_a_key_is_decoded(self):
        t = swap(pbx(scripts=[(SCRIPT_ID, script_obj())]), "isa = PBXShellScriptBuildPhase;",
                 '"is' + BS + 'U0061" = PBXShellScriptBuildPhase;')
        p = self.expect(t, "S-XC-001")
        self.assertNotIn("S-XC-000", p.codes)

    def test_duplicate_key_after_decoding_is_refused(self):
        t = self._hr("YES").replace("ENABLE_HARDENED_RUNTIME = YES;\n",
                                    'ENABLE_HARDENED_RUNTIME = YES;\n\t\t\t\t"ENABLE_HARDENED_RUNTIM' + BS + 'U0045" = NO;\n')
        self.expect(t, "S-XC-000")

    def test_duplicate_top_level_key_after_decoding_is_refused(self):
        t = swap(pbx(), "\t};\n\trootObject", '\t};\n\t"object' + BS + 'U0073" = {\n\t};\n\trootObject')
        self.expect(t, "S-XC-000")

    def test_duplicate_key_in_one_dictionary_is_refused(self):
        self.expect(pbx(project_settings=(("SDKROOT", "macosx"), ("SDKROOT", "macosx"))), "S-XC-000")

    def test_escapes_xcode_does_not_write_are_refused(self):
        forms = {"lowercase u": BS + "u0041", "unknown letter": BS + "q", "digit": BS + "0", "bell": BS + "a",
                 "short big U": BS + "U41", "backslash newline": BS + "\n"}
        for label, esc in forms.items():
            with self.subTest(label):
                self.expect(pbx(project_settings=(("SDKROOT", "macosx"), ("PRODUCT_NAME", f'"x{esc}y"'))), "S-XC-000")

    def test_escapes_xcode_writes_still_parse(self):
        body = BS + '"a' + BS + '"' + BS + "nb " + BS + BS + " c" + BS + "td" + BS + "re"
        p = self.expect(pbx(scripts=[(SCRIPT_ID, script_obj(body))]), "S-XC-001")
        self.assertNotIn("S-XC-000", p.codes)

    def test_four_digit_unicode_escape_in_a_value_still_parses(self):
        p = self.expect(pbx(scripts=[(SCRIPT_ID, script_obj("echo " + BS + "U0041"))]), "S-XC-001")
        self.assertNotIn("S-XC-000", p.codes)

    def test_unquoted_character_outside_the_accepted_set_is_refused(self):
        self.expect(pbx(project_settings=(("SDKROOT", "macosx"), ("PRODUCT_NAME", "Foo+Bar"))), "S-XC-000")

    def test_quoted_name_with_a_plus_is_accepted(self):
        self.clean(pbx(project_settings=(("SDKROOT", "macosx"), ("PRODUCT_NAME", '"Foo+Bar"'))))

# ---------------------------------------------------------------- build settings that sign or add entitlements
class TestSigningAndEntitlementSettings(InputCase):
    """All in the app target (Debug C101, Release C201) with hardened runtime YES and a clean base."""

    def _with(self, *pairs, base=None):
        return pbx(app_settings=APP_BASE + tuple(pairs))

    def test_other_code_sign_flags_new_is_a_change_finding_that_can_be_approved_once(self):
        sb, base = self.project()
        c1 = self.change(sb, base, PBX, self._with(("OTHER_CODE_SIGN_FLAGS", '"-o runtime"')))
        self.assertXC(c1, "S-XC-003")
        self.assertEqual(len(needed(c1, "S-XC-003")), 2, c1.stderr)  # Debug and Release
        approved = self.approve_every(sb, base, c1, "S-XC-003", PBX)
        self.assertAllow(approved, not_codes=("S-XC-003",))
        head = sb.git("rev-parse", "HEAD").strip()
        sb.write("README.md", "x\n")
        sb.commit_all("unrelated")
        self.assertAllow(sb.run(["static", "--base", head]), not_codes=("S-XC-003",))

    def test_other_code_sign_flags_changed_value_needs_a_new_approval(self):
        sb, base = self.project(pbx(app_settings=APP_BASE + (("OTHER_CODE_SIGN_FLAGS", '"-o runtime"'),)))
        p = self.change(sb, base, PBX, self._with(("OTHER_CODE_SIGN_FLAGS", '"--entitlements x.plist"')))
        self.assertXC(p, "S-XC-003")

    def test_other_code_sign_flags_removed_is_a_change(self):
        sb, base = self.project(pbx(app_settings=APP_BASE + (("OTHER_CODE_SIGN_FLAGS", '"-o runtime"'),)))
        p = self.change(sb, base, PBX, self._with())
        self.assertXC(p, "S-XC-003")
        self.assertIn("<removed>", p.stderr)

    def test_signing_identity_and_style_new_or_changed(self):
        for key, value in (("CODE_SIGN_IDENTITY", "-"), ("CODE_SIGN_STYLE", "Manual")):
            with self.subTest(key=key, kind="new"):
                sb, base = self.project()
                self.assertXC(self.change(sb, base, PBX, self._with((key, value))), "S-XC-003")
            with self.subTest(key=key, kind="changed"):
                sb, base = self.project(self._with((key, value)))
                self.assertXC(self.change(sb, base, PBX, self._with((key, '"Other"'))), "S-XC-003")

    def test_entitlement_producing_settings_new_are_S_XC_004(self):
        for key in ("CODE_SIGN_INJECT_BASE_ENTITLEMENTS", "CODE_SIGN_ALLOW_ENTITLEMENTS_MODIFICATION"):
            with self.subTest(key=key):
                sb, base = self.project()
                self.assertXC(self.change(sb, base, PBX, self._with((key, "YES"))), "S-XC-004")

    def test_entitlement_exception_setting_YES_is_raised_on_every_run(self):
        key = "RUNTIME_EXCEPTION_DISABLE_LIBRARY_VALIDATION"
        sb, base = self.project()
        self.assertXC(self.change(sb, base, PBX, self._with((key, "YES"))), "S-XC-004")
        head = sb.git("rev-parse", "HEAD").strip()
        sb.write("README.md", "x\n")
        sb.commit_all("unrelated")
        self.assertXC(sb.run(["static", "--base", head]), "S-XC-004")

    def test_entitlement_exception_setting_NO_is_clean(self):
        self.clean(self._with(("RUNTIME_EXCEPTION_DISABLE_LIBRARY_VALIDATION", "NO")))

    def test_app_sandbox_setting_NO_is_raised_and_YES_is_clean(self):
        self.expect(self._with(("ENABLE_APP_SANDBOX", "NO")), "S-XC-004")
        self.clean(self._with(("ENABLE_APP_SANDBOX", "YES")))

    def test_settings_that_change_which_tool_runs_are_S_XC_001(self):
        cases = (("ENABLE_USER_SCRIPT_SANDBOXING", "NO"), ("CC", "./evil.sh"), ("SWIFT_EXEC", "./evil.sh"),
                 ("LD", "./evil.sh"), ("OTHER_SWIFT_FLAGS", '"-Xfrontend -load-plugin-executable x"'),
                 ("OTHER_CFLAGS", '"-fplugin=x"'))
        for key, value in cases:
            with self.subTest(key=key):
                sb, base = self.project()
                self.assertXC(self.change(sb, base, PBX, self._with((key, value))), "S-XC-001")

    def test_ordinary_compiler_flags_are_clean(self):
        # Round 4: a new or changed FLAGS value is an S-XC-001 change finding (approvable); unchanged it is clean.
        head = self._with(("OTHER_SWIFT_FLAGS", '"-DDEBUG"'))
        sb, base = self.project()
        p = self.change(sb, base, PBX, head)
        self.assertXC(p, "S-XC-001")
        self.assertNotIn("S-XC-000", p.codes, p.stderr)
        self.clean(head, base_text=head)

    def test_changed_settings_of_one_configuration_and_code_are_one_finding_with_one_hash(self):
        keys = ("CODE_SIGN_ALLOW_ENTITLEMENTS_MODIFICATION", "CODE_SIGN_INJECT_BASE_ENTITLEMENTS")
        sb, base = self.project()
        p = self.change(sb, base, PBX, self._with(*[(k, "YES") for k in keys]))
        self.assertXC(p, "S-XC-004")
        got = needed(p, "S-XC-004")
        self.assertEqual(len(got), 2, p.stderr)  # one per configuration, not one per key
        lines = [f"{k} = YES;" for k in keys]
        self.assertIn(H("S-XC-004", app_scope(), "Debug", oid("C101"), *lines), got)
        self.assertIn(H("S-XC-004", app_scope(), "Release", oid("C201"), *lines), got)
        self.assertAllow(self.approve_every(sb, base, p, "S-XC-004", PBX), not_codes=("S-XC-004",))

    def test_entitlements_file_name_must_end_in_dot_entitlements(self):
        p = self.expect(pbx(app_settings=(("ENABLE_HARDENED_RUNTIME", "YES"), ("CODE_SIGN_ENTITLEMENTS", "App/Sign.plist"))),
                        "S-XC-000")
        self.assertIn("Sign.plist", p.stderr)

    def test_entitlements_file_name_problem_cannot_be_approved(self):
        sb, base = self.project()
        t = pbx(app_settings=(("ENABLE_HARDENED_RUNTIME", "YES"), ("CODE_SIGN_ENTITLEMENTS", "App/Sign.plist")))
        sb.write("spec/approvals.toml", approval_entry("S-XC-000", PBX, text_sha("x")))
        self.assertXC(self.change(sb, base, PBX, t), "S-XC-000")

    def test_moving_the_entitlements_file_setting_between_configurations_is_a_change(self):
        only_hr = pbx(app_settings=(("ENABLE_HARDENED_RUNTIME", "YES"),))
        in_debug = add_setting(only_hr, "C101", "CODE_SIGN_ENTITLEMENTS", "App/App.entitlements")
        in_release = add_setting(only_hr, "C201", "CODE_SIGN_ENTITLEMENTS", "App/App.entitlements")
        self.expect(in_release, "S-XC-004", base_text=in_debug)

    def test_removing_the_entitlements_file_setting_is_a_change(self):
        p = self.expect(pbx(app_settings=(("ENABLE_HARDENED_RUNTIME", "YES"),)), "S-XC-004")
        self.assertIn("<removed>", p.stderr)


if __name__ == "__main__":
    unittest.main()
