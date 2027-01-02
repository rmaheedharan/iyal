"""Black-box tests for the inputs the Xcode checks must read exactly (GATE-OD-001, round 2 findings). (split part.)

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""

import unittest  # noqa: F401
from neg_xcode_inputs_common import *  # noqa: F401,F403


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


if __name__ == "__main__":
    unittest.main()
