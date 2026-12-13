"""Black-box tests for the inputs the Xcode checks must read exactly (GATE-OD-001, round 2 findings).

Groups: project-file parser strictness, file name case and Git submodules, exact hardened-runtime values and product
types, build settings that produce signing or entitlements, entitlement files, xcconfig files, scheme XML, Swift
package and test plan files, build-time object change detection, unresolvable base.

Inputs that depend on escapes or odd spellings are built at runtime in small helpers. Every case expects a blocking
exit 11 with the named code, or a clean result for the "must stay allowed" cases.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import plistlib
import re
import subprocess
import unittest

from test_neg_xcode import (ENT, GOOD_ENT, PBX, SB_KEY, SCHEME, SCRIPT_ID, XcodeCase, H, app_scope,
                            approval_entry, entitlements, oid, pbx, script_obj, text_sha)

APP_BASE = (("ENABLE_HARDENED_RUNTIME", "YES"), ("CODE_SIGN_ENTITLEMENTS", "App/App.entitlements"))
BS = "\\"  # one backslash, so the escapes below are built rather than written as literals
TASK = "com.apple.security.get-task-allow"
RISKY_MANIFEST = ("import PackageDescription\nlet package = Package(name: \"x\", dependencies: "
                  "[.package(url: \"https://example.invalid/d\", from: \"1.0.0\")])\n")


# ---------------------------------------------------------------- text helpers
def insert_objects(text, objs):
    return text.replace("\t};\n\trootObject", objs + "\t};\n\trootObject", 1)


def span(text, suffix):
    a = text.index(f"\t\t{oid(suffix)} /*")
    return a, text.index("\n\t\t};\n", a)


def add_setting(text, suffix, key, value):
    a, b = span(text, suffix)
    seg = text[a:b]
    seg = seg.replace("buildSettings = {\n", f"buildSettings = {{\n\t\t\t\t{key} = {value};\n", 1)
    return text[:a] + seg + text[b:]


def drop_setting(text, suffix, key):
    a, b = span(text, suffix)
    seg = re.sub(rf"\t\t\t\t{re.escape(key)} = [^\n]*;\n", "", text[a:b], count=1)
    return text[:a] + seg + text[b:]


def add_config_attr(text, suffix, line):
    a, b = span(text, suffix)
    seg = text[a:b].replace("isa = XCBuildConfiguration;\n", f"isa = XCBuildConfiguration;\n\t\t\t{line}\n", 1)
    return text[:a] + seg + text[b:]


def swap(text, old, new):
    assert old in text, old
    return text.replace(old, new, 1)


def script_with(body=None, **replace):
    """script_obj with pieces replaced, e.g. script_with(shellPath='/bin/zsh') (key -> new raw value)."""
    t = script_obj() if body is None else script_obj(body)
    for k, v in replace.items():
        t = re.sub(rf"({k} = )[^\n]*;", lambda m: m.group(1) + v + ";", t, count=1)
    return t


def ent_raw(body):
    return ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
            "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<dict>\n"
            f"\t<key>{SB_KEY}</key>\n\t<true/>\n{body}</dict>\n</plist>\n")


def ent_kv(key, value_xml):
    return f"\t<key>{key}</key>\n\t{value_xml}\n"


def needed(p, code):
    return re.findall(rf"^  approval line: type=xcode_setting code={code} file=\S+ sha256=([0-9a-f]{{64}})(?: \(.*\))?$", p.stderr, re.M)


class InputCase(XcodeCase):
    def expect(self, text, *codes, path=PBX, base_text=None, exit_code=11):
        sb, base = self.project(base_text)
        p = self.change(sb, base, path, text)
        self.assertEqual(p.returncode, exit_code, f"{p.stderr}\n{sorted(p.codes)}")
        for c in codes:
            self.assertIn(c, p.codes, p.stderr)
        return p

    def clean(self, text, path=PBX, base_text=None, also=None):
        sb, base = self.project(base_text, **(also or {}))
        p = self.change(sb, base, path, text)
        self.assertAllow(p)
        self.assertNoXC(p)
        return p

    def approve_every(self, sb, base, p, code, path, first=1):
        entries = "".join(approval_entry(code, path, h, n=first + i) for i, h in enumerate(needed(p, code)))
        sb.write("spec/approvals.toml", entries)
        sb.commit_all("approvals")
        return sb.run(["static", "--base", base])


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


# ---------------------------------------------------------------- hardened runtime values and product types
class TestHardenedRuntimeValues(InputCase):
    def _app(self, value):
        return pbx(app_settings=(("ENABLE_HARDENED_RUNTIME", value), ("CODE_SIGN_ENTITLEMENTS", "App/App.entitlements")))

    def test_only_the_exact_value_YES_counts(self):
        for value in ('" YES"', "yes", "Yes", '"YES "', "1", '"$(FOO)"', "TRUE"):
            with self.subTest(value=value):
                self.expect(self._app(value), "S-XC-003")

    def test_inherited_at_the_target_with_YES_at_the_project_is_clean(self):
        t = pbx(project_settings=(("SDKROOT", "macosx"), ("ENABLE_HARDENED_RUNTIME", "YES")),
                app_settings=(("ENABLE_HARDENED_RUNTIME", '"$(inherited)"'), ("CODE_SIGN_ENTITLEMENTS", "App/App.entitlements")))
        self.clean(t)

    def test_inherited_with_no_project_value_is_reported_as_missing(self):
        p = self.expect(self._app('"$(inherited)"'), "S-XC-003")
        self.assertIn("<missing>", p.stderr)

    def test_conditional_NO_is_refused_and_conditional_YES_is_clean(self):
        key = '"ENABLE_HARDENED_RUNTIME[sdk=macosx*]"'
        self.expect(pbx(project_settings=(("SDKROOT", "macosx"), (key, "NO"))), "S-XC-003")
        self.clean(pbx(project_settings=(("SDKROOT", "macosx"), (key, "YES"))))

    def _typed(self, ptype, hr):
        t = swap(pbx(test_settings=(("PRODUCT_NAME", "AppTests"),) + ((("ENABLE_HARDENED_RUNTIME", "YES"),) if hr else ())),
                 "com.apple.product-type.bundle.unit-test", ptype)
        return t

    def test_executable_product_types_need_hardened_runtime(self):
        # The base holds the same product type, so a product type change (its own finding) does not mix in.
        for t in ("xpc-service", "app-extension", "extensionkit-extension", "system-extension", "driver-extension",
                  "application.on-demand-install-capable", "tool"):
            ptype = "com.apple.product-type." + t
            with self.subTest(type=ptype, hardened=False):
                self.expect(self._typed(ptype, False) + "\n", "S-XC-003", base_text=self._typed(ptype, False))
            with self.subTest(type=ptype, hardened=True):
                self.clean(self._typed(ptype, True) + "\n", base_text=self._typed(ptype, True))

    def test_known_non_executable_product_types_are_exempt(self):
        for t in ("bundle.unit-test", "bundle.ui-testing", "framework", "library.dynamic", "library.static", "bundle"):
            with self.subTest(type=t):
                ptype = "com.apple.product-type." + t
                self.clean(self._typed(ptype, False) + "\n", base_text=self._typed(ptype, False))

    def test_unknown_product_type_is_refused(self):
        ptype = "com.apple.product-type.weird"
        p = self.expect(self._typed(ptype, False) + "\n", "S-XC-003", base_text=self._typed(ptype, False))
        self.assertIn("unknown product type", p.stderr)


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


# ---------------------------------------------------------------- entitlement files
class TestEntitlementFiles(InputCase):
    def _ent(self, body):
        sb, base = self.project()
        return self.change(sb, base, ENT, ent_raw(body))

    def test_more_weakening_entitlements_are_raised(self):
        cases = {
            "cs.debugger": ent_kv("com.apple.security.cs.debugger", "<true/>"),
            "temporary exception array": ent_kv("com.apple.security.temporary-exception.files.absolute-path.read-write",
                                                "<array><string>/</string></array>"),
            "apple events": ent_kv("com.apple.security.automation.apple-events", "<true/>"),
            "keychain groups": ent_kv("keychain-access-groups", "<array><string>x</string></array>"),
            "task allow integer": ent_kv(TASK, "<integer>1</integer>"),
            "task allow string": ent_kv(TASK, "<string>YES</string>"),
        }
        for label, body in cases.items():
            with self.subTest(label):
                self.assertXC(self._ent(body), "S-XC-004")

    def test_weakening_entitlement_set_to_false_is_clean(self):
        p = self._ent(ent_kv("com.apple.security.cs.allow-jit", "<false/>"))
        self.assertAllow(p, not_codes=("S-XC-004",))

    def test_removing_the_sandbox_entitlement_is_a_change(self):
        sb, base = self.project()
        p = self.change(sb, base, ENT, ent_raw("").replace(f"\t<key>{SB_KEY}</key>\n\t<true/>\n", ""))
        self.assertXC(p, "S-XC-004")
        self.assertIn("<removed>", p.stderr)

    def test_sandbox_entitlement_absent_before_and_after_is_clean(self):
        bare = ent_raw("").replace(f"\t<key>{SB_KEY}</key>\n\t<true/>\n", "")
        sb, base = self.project(ent_text=bare)
        p = self.change(sb, base, PBX, pbx(project_settings=(("SDKROOT", "macosx"), ("SWIFT_VERSION", "6.0"))))
        self.assertAllow(p, not_codes=("S-XC-004",))

    def test_sandbox_entitlement_false_is_raised(self):
        sb, base = self.project()
        p = self.change(sb, base, ENT, ent_raw("").replace(f"<key>{SB_KEY}</key>\n\t<true/>", f"<key>{SB_KEY}</key>\n\t<false/>"))
        self.assertXC(p, "S-XC-004")

    def test_ambiguous_or_unreadable_entitlement_files_are_refused(self):
        cases = {
            "duplicate key": ent_kv("com.apple.security.cs.allow-jit", "<true/>") +
                             ent_kv("com.apple.security.cs.allow-jit", "<false/>"),
            "comment": "\t<!-- note -->\n",
        }
        for label, body in cases.items():
            with self.subTest(label):
                self.assertXC(self._ent(body), "S-XC-000")

    def test_entity_declaration_is_refused(self):
        text = ent_raw("").replace("<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
                                   "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">", '<!DOCTYPE plist [ <!ENTITY x "y"> ]>')
        sb, base = self.project()
        self.assertXC(self.change(sb, base, ENT, text), "S-XC-000")

    def test_utf16_entitlement_file_is_refused(self):
        sb, base = self.project()
        sb.write(ENT, ent_raw("").replace('encoding="UTF-8"', 'encoding="UTF-16"').encode("utf-16"), binary=True)
        sb.commit_all("c")
        self.assertXC(sb.run(["static", "--base", base]), "S-XC-000")

    def test_binary_plist_entitlements_file_is_refused(self):
        # GATE-OD-002 OD2-1: was "raised as S-XC-004"; a binary entitlements file is now S-XC-000 (still blocking).
        sb, base = self.project()
        sb.write(ENT, plistlib.dumps({SB_KEY: True, TASK: True}, fmt=plistlib.FMT_BINARY), binary=True)
        sb.commit_all("c")
        self.assertXC(sb.run(["static", "--base", base]), "S-XC-000")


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


# ---------------------------------------------------------------- scheme XML
def action(title="Run Script", text="echo pre"):
    return ("<ExecutionAction ActionType = \"Xcode.IDEStandardExecutionActionsCore.ExecutionActionType.ShellScriptAction\">"
            f"<ActionContent title = \"{title}\" scriptText = \"{text}\"></ActionContent></ExecutionAction>")


def xs(build_pre="", test_post="", launch="", head="<Scheme version = \"1.7\">", doctype=""):
    return ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" + doctype + head +
            f"<BuildAction>{'<PreActions>' + build_pre + '</PreActions>' if build_pre else ''}</BuildAction>"
            f"<TestAction>{'<PostActions>' + test_post + '</PostActions>' if test_post else ''}</TestAction>"
            f"<LaunchAction>{launch}</LaunchAction></Scheme>\n")


class TestSchemeXml(InputCase):
    def _scheme(self, text, base_text=None):
        sb, base = self.project(scheme_text=base_text)
        return self.change(sb, base, SCHEME, text)

    def test_scheme_with_a_default_namespace_is_still_scanned(self):
        p = self._scheme(xs(build_pre=action(), head='<Scheme xmlns="urn:x" version = "1.7">'))
        self.assertXC(p, "S-XC-002")

    def test_same_action_moved_to_another_phase_is_a_change(self):
        base_text = xs(build_pre=action())
        self.assertXC(self._scheme(xs(test_post=action()), base_text), "S-XC-002")

    def test_same_action_in_the_same_place_is_clean(self):
        p = self._scheme(xs(build_pre=action()), xs(build_pre=action()))
        self.assertAllow(p, not_codes=("S-XC-002",))

    def test_dyld_variable_and_path_runnable_are_raised_and_an_ordinary_variable_is_clean(self):
        env = '<EnvironmentVariables><EnvironmentVariable key = "{k}" value = "x" isEnabled = "YES"></EnvironmentVariable></EnvironmentVariables>'
        self.assertXC(self._scheme(xs(launch=env.format(k="DYLD_INSERT_LIBRARIES"))), "S-XC-002")
        self.assertXC(self._scheme(xs(launch='<PathRunnable runnableDebuggingMode = "0" FilePath = "/bin/x"></PathRunnable>')),
                      "S-XC-002")
        self.assertAllow(self._scheme(xs(launch=env.format(k="FOO"))), not_codes=("S-XC-002",))

    def test_unreadable_scheme_encodings_and_entities_are_refused(self):
        sb, base = self.project()
        sb.write(SCHEME, xs(build_pre=action()).replace('encoding="UTF-8"', 'encoding="UTF-16"').encode("utf-16"), binary=True)
        sb.commit_all("c")
        self.assertXC(sb.run(["static", "--base", base]), "S-XC-000")
        cases = {
            "entity declaration": xs(build_pre=action(), doctype='<!DOCTYPE x [<!ENTITY a "b">]>'),
            "declared UTF-16 in UTF-8 bytes": xs(build_pre=action()).replace('encoding="UTF-8"', 'encoding="UTF-16"'),
        }
        for label, text in cases.items():
            with self.subTest(label):
                self.assertXC(self._scheme(text), "S-XC-000")

    def test_plain_doctype_still_parses(self):
        p = self._scheme(xs(build_pre=action(), doctype="<!DOCTYPE Scheme>"))
        self.assertXC(p, "S-XC-002")
        self.assertNotIn("S-XC-000", p.codes)


# ---------------------------------------------------------------- packages, plugins, test plans
class TestPackagesAndTestPlans(InputCase):
    OBJS = {
        "remote package": ("XCRemoteSwiftPackageReference",
                           'isa = XCRemoteSwiftPackageReference;\n\t\t\trepositoryURL = "https://example.invalid/x";\n'
                           "\t\t\trequirement = {\n\t\t\t\tkind = exactVersion;\n\t\t\t\tversion = 1.0.0;\n\t\t\t};"),
        "local package": ("XCLocalSwiftPackageReference", "isa = XCLocalSwiftPackageReference;\n\t\t\trelativePath = ../Pkg;"),
        "package product": ("XCSwiftPackageProductDependency", "isa = XCSwiftPackageProductDependency;\n\t\t\tproductName = Lib;"),
        "plugin product": ("XCSwiftPackageProductDependency",
                           'isa = XCSwiftPackageProductDependency;\n\t\t\tproductName = "plugin:Evil";'),
    }

    def _add(self, body):
        return insert_objects(pbx(), f"\t\t{oid('P001')} = {{\n\t\t\t{body}\n\t\t}};\n")

    def test_package_references_new_are_S_XC_001_and_quiet_when_unchanged(self):
        for label, (_isa, body) in self.OBJS.items():
            with self.subTest(label):
                sb, base = self.project()
                p = self.change(sb, base, PBX, self._add(body))
                self.assertXC(p, "S-XC-001")
                head = sb.git("rev-parse", "HEAD").strip()
                sb.write("README.md", "x\n")
                sb.commit_all("unrelated")
                self.assertAllow(sb.run(["static", "--base", head]), not_codes=("S-XC-001",))

    def test_lock_file_and_test_plan_new_or_changed_are_S_XC_001(self):
        for path in ("Packages/X/Package.resolved", "Plans/T.xctestplan"):
            with self.subTest(path=path, kind="new"):
                sb, base = self.project()
                self.assertXC(self.change(sb, base, path, "{}\n"), "S-XC-001")
            with self.subTest(path=path, kind="whitespace only"):
                sb, base = self.project(extra={path: "{}\n"})
                self.assertXC(self.change(sb, base, path, "{ }\n"), "S-XC-001")
            with self.subTest(path=path, kind="unchanged"):
                sb, base = self.project(extra={path: "{}\n"})
                sb.write("README.md", "x\n")
                sb.commit_all("unrelated")
                self.assertAllow(sb.run(["static", "--base", base]), not_codes=("S-XC-001",))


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
