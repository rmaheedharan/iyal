"""Black-box tests for the owner approvals of Xcode findings (GATE-OD-001, owner decision XC-EXC-001).

A "state" finding (hardened runtime not YES, a weakening entitlement, a weakening entitlement setting) is raised on
every run while the flagged setting exists. An approval for it stays valid on later commits while the exact setting
is unchanged. The approval hash covers the scope, the configuration name, the object id and the setting line, so a
change of any of them needs a new approval. A "change" finding (new or changed script, tool path, package) is raised
once; its approval is single use.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
"""
import hashlib
import re
import unittest

from test_neg_xcode import (APP_TYPE, ENT, GOOD_ENT, PBX, SB_KEY, SCRIPT_ID, TEST_TYPE, XcodeCase, H, app_scope,
                            approval_entry, entitlements, oid, pbx, project_scope, scope, script_hash, script_obj)

HR_LINE = "ENABLE_HARDENED_RUNTIME = NO;"
JIT = "com.apple.security.cs.allow-jit"
TASK = "com.apple.security.get-task-allow"


def project_hr_hash(suffix, name, line=HR_LINE):
    return H("S-XC-003", project_scope(), name, oid(suffix), line)


def target_hr_hash(suffix, name, target="App", line=HR_LINE, owner="F001", ptype=APP_TYPE):
    return H("S-XC-003", scope("target", target, owner, ptype), name, oid(suffix), line)


def _sha(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def project_no_approvals(by="rmaheedharan", ref="D-96", first=1):
    return (approval_entry("S-XC-003", PBX, project_hr_hash("C103", "Debug"), n=first, by=by, ref=ref)
            + approval_entry("S-XC-003", PBX, project_hr_hash("C203", "Release"), n=first + 1, by=by, ref=ref))


PROJECT_NO = (("SDKROOT", "macosx"), ("ENABLE_HARDENED_RUNTIME", "NO"))
PROJECT_NO_PLUS = PROJECT_NO + (("SWIFT_VERSION", "6.0"),)


def needed_hashes(p, code):
    """sha256 values the gate asks an approval for, for one finding code (the two-pass method)."""
    return re.findall(rf"^  approval line: type=xcode_setting code={code} file=\S+ sha256=([0-9a-f]{{64}})(?: \(.*\))?$", p.stderr, re.M)


class StateCase(XcodeCase):
    def commit(self, sb, **files):
        """files: path -> text, passed as write=[(path, text), ...]. Returns the new commit."""
        for path, text in files.get("write", []):
            sb.write(path, text)
        return sb.commit_all("c")

    def static(self, sb, base):
        return sb.run(["static", "--base", base])


class TestStateApprovalsSurviveLaterCommits(StateCase):
    def test_hardened_runtime_approval_stays_valid_on_the_next_commits(self):
        sb, base = self.project()
        c1 = self.commit(sb, write=[("spec/approvals.toml", project_no_approvals()), (PBX, pbx(project_settings=PROJECT_NO))])
        self.assertAllow(self.static(sb, base), not_codes=("S-XC-003",))
        c2 = self.commit(sb, write=[("README.md", "notes\n")])
        p2 = self.static(sb, c1)
        self.assertAllow(p2, not_codes=("S-XC-003", "S-XC-004"))
        self.commit(sb, write=[("README.md", "more notes\n")])
        self.assertAllow(self.static(sb, c2), not_codes=("S-XC-003", "S-XC-004"))
        self.assertAllow(self.static(sb, c1), not_codes=("S-XC-003", "S-XC-004"))

    def test_hardened_runtime_approval_stays_valid_when_an_unrelated_setting_changes(self):
        sb, base = self.project()
        c1 = self.commit(sb, write=[("spec/approvals.toml", project_no_approvals()), (PBX, pbx(project_settings=PROJECT_NO))])
        self.commit(sb, write=[(PBX, pbx(project_settings=PROJECT_NO_PLUS))])
        self.assertAllow(self.static(sb, c1), not_codes=("S-XC-003",))

    def test_entitlement_approval_stays_valid_on_the_next_commits(self):
        sb, base = self.project()
        ent = entitlements(**{SB_KEY: True, TASK: True})
        c1 = self.commit(sb, write=[("spec/approvals.toml", approval_entry("S-XC-004", ENT, _sha(f"{TASK} = true;"))),
                                    (ENT, ent)])
        self.assertAllow(self.static(sb, base), not_codes=("S-XC-004",))
        c2 = self.commit(sb, write=[(PBX, pbx(project_settings=(("SDKROOT", "macosx"), ("SWIFT_VERSION", "6.0"))))])
        self.assertAllow(self.static(sb, c1), not_codes=("S-XC-004",))
        self.commit(sb, write=[("README.md", "x\n")])
        self.assertAllow(self.static(sb, c2), not_codes=("S-XC-004",))

    def test_state_approval_stays_valid_in_pr_mode_on_a_later_commit(self):
        sb, base = self.project()
        c1 = self.commit(sb, write=[("spec/approvals.toml", project_no_approvals()), (PBX, pbx(project_settings=PROJECT_NO))])
        self.commit(sb, write=[("README.md", "x\n")])
        p = sb.run(["pr", "--base", c1])
        self.assertNotIn("S-XC-003", p.codes, p.stderr)

    def test_state_approval_stays_valid_in_push_mode_over_the_whole_range(self):
        sb, base = self.project()
        self.commit(sb, write=[("spec/approvals.toml", project_no_approvals()), (PBX, pbx(project_settings=PROJECT_NO))])
        self.commit(sb, write=[("README.md", "x\n")])
        p = sb.run(["push", "--base", base, "--head", "HEAD"])
        self.assertNotIn("S-XC-003", p.codes, p.stderr)

    def test_removing_the_approval_entry_blocks_again(self):
        sb, base = self.project()
        c1 = self.commit(sb, write=[("spec/approvals.toml", project_no_approvals()), (PBX, pbx(project_settings=PROJECT_NO))])
        self.commit(sb, write=[("spec/approvals.toml", "")])
        self.assertXC(self.static(sb, c1), "S-XC-003")


class TestStateApprovalInvalidAfterChange(StateCase):
    def test_changed_hardened_runtime_line_needs_a_new_approval(self):
        sb, base = self.project()
        c1 = self.commit(sb, write=[("spec/approvals.toml", project_no_approvals()), (PBX, pbx(project_settings=PROJECT_NO))])
        self.commit(sb, write=[(PBX, pbx(project_settings=(("SDKROOT", "macosx"), ("ENABLE_HARDENED_RUNTIME", '"NO "'))))])
        p = self.static(sb, c1)
        self.assertXC(p, "S-XC-003")
        self.assertEqual(len(needed_hashes(p, "S-XC-003")), 2, p.stderr)
        self.assertNotIn(project_hr_hash("C103", "Debug"), needed_hashes(p, "S-XC-003"))

    def test_a_new_approval_for_the_changed_line_clears_it_again(self):
        sb, base = self.project()
        c1 = self.commit(sb, write=[("spec/approvals.toml", project_no_approvals()), (PBX, pbx(project_settings=PROJECT_NO))])
        line = 'ENABLE_HARDENED_RUNTIME = NO ;'
        new = (approval_entry("S-XC-003", PBX, project_hr_hash("C103", "Debug", line), n=3)
               + approval_entry("S-XC-003", PBX, project_hr_hash("C203", "Release", line), n=4))
        self.commit(sb, write=[("spec/approvals.toml", project_no_approvals() + new),
                               (PBX, pbx(project_settings=(("SDKROOT", "macosx"), ("ENABLE_HARDENED_RUNTIME", '"NO "'))))])
        self.assertAllow(self.static(sb, c1), not_codes=("S-XC-003",))

    def test_a_second_weakening_entitlement_in_the_same_file_needs_its_own_approval(self):
        sb, base = self.project()
        c1 = self.commit(sb, write=[("spec/approvals.toml", approval_entry("S-XC-004", ENT, _sha(f"{TASK} = true;"))),
                                    (ENT, entitlements(**{SB_KEY: True, TASK: True}))])
        self.commit(sb, write=[(ENT, entitlements(**{SB_KEY: True, TASK: True, JIT: True}))])
        p = self.static(sb, c1)
        self.assertXC(p, "S-XC-004")
        self.assertEqual(needed_hashes(p, "S-XC-004"), [_sha(f"{JIT} = true;")], p.stderr)

    def test_entitlement_approval_is_per_file(self):
        sb, base = self.project()
        other = "App/Other/Other.entitlements"
        bad = entitlements(**{SB_KEY: True, TASK: True})
        sb.write(other, entitlements(**GOOD_ENT))
        base = sb.commit_all("second entitlements file")
        c1 = self.commit(sb, write=[("spec/approvals.toml", approval_entry("S-XC-004", ENT, _sha(f"{TASK} = true;"))),
                                    (ENT, bad), (other, bad)])
        p = self.static(sb, base)
        self.assertXC(p, "S-XC-004")
        self.assertIn(other, p.stderr)
        self.assertNotIn(f"{ENT}: ", p.stderr)


class TestStateApprovalScope(StateCase):
    """The hash covers scope, configuration name and object id, so the same text elsewhere never matches."""

    def test_old_text_only_hash_no_longer_clears_a_hardened_runtime_finding(self):
        sb, base = self.project()
        sb.write("spec/approvals.toml", approval_entry("S-XC-003", PBX, _sha(HR_LINE), n=1)
                 + approval_entry("S-XC-003", PBX, _sha(HR_LINE), n=2))
        self.assertXC(self.change(sb, base, PBX, pbx(project_settings=PROJECT_NO)), "S-XC-003")

    def test_debug_approval_does_not_clear_the_release_configuration(self):
        sb, base = self.project()
        sb.write("spec/approvals.toml", approval_entry("S-XC-003", PBX, project_hr_hash("C103", "Debug")))
        p = self.change(sb, base, PBX, pbx(project_settings=PROJECT_NO))
        self.assertXC(p, "S-XC-003")
        self.assertEqual(needed_hashes(p, "S-XC-003"), [project_hr_hash("C203", "Release")], p.stderr)

    def test_project_level_approval_does_not_clear_the_same_line_in_a_target(self):
        sb, base = self.project()
        sb.write("spec/approvals.toml", project_no_approvals())
        app_no = (("ENABLE_HARDENED_RUNTIME", "NO"), ("CODE_SIGN_ENTITLEMENTS", "App/App.entitlements"))
        p = self.change(sb, base, PBX, pbx(project_settings=PROJECT_NO, app_settings=app_no))
        self.assertXC(p, "S-XC-003")
        self.assertIn(oid("C101"), p.stderr)
        self.assertIn(oid("C201"), p.stderr)
        self.assertNotIn(oid("C103"), p.stderr)

    def test_target_approval_clears_only_that_target_configuration(self):
        sb, base = self.project()
        app_no = (("ENABLE_HARDENED_RUNTIME", "NO"), ("CODE_SIGN_ENTITLEMENTS", "App/App.entitlements"))
        sb.write("spec/approvals.toml", approval_entry("S-XC-003", PBX, target_hr_hash("C101", "Debug"), n=1)
                 + approval_entry("S-XC-003", PBX, target_hr_hash("C201", "Release"), n=2))
        self.assertAllow(self.change(sb, base, PBX, pbx(app_settings=app_no)), not_codes=("S-XC-003",))

    def test_same_line_in_the_test_target_is_a_different_scope(self):
        sb, base = self.project()
        sb.write("spec/approvals.toml", approval_entry("S-XC-003", PBX, target_hr_hash("C102", "Debug", "App"), n=1)
                 + approval_entry("S-XC-003", PBX, target_hr_hash("C202", "Release", "App"), n=2))
        p = self.change(sb, base, PBX, pbx(test_settings=(("ENABLE_HARDENED_RUNTIME", "NO"),)))
        self.assertXC(p, "S-XC-003")  # the hash names target App; the finding is in target AppTests


class TestStateApprovalNeedsAcceptedDecision(StateCase):
    """The approver and the decision reference are checked at every run, also for a state approval."""

    CASES = (("an unaccepted decision ref", "rmaheedharan", "D-555"),
             ("an unlisted approver", "newguy", "D-96"),
             ("an agent approver", "Arul", "D-96"))

    def test_invalid_state_approval_blocks_on_the_change_and_on_the_next_commit(self):
        for label, by, ref in self.CASES:
            with self.subTest(label):
                sb, base = self.project()
                c1 = self.commit(sb, write=[("spec/approvals.toml", project_no_approvals(by=by, ref=ref)),
                                            (PBX, pbx(project_settings=PROJECT_NO))])
                self.assertXC(self.static(sb, base), "S-XC-003")
                self.commit(sb, write=[("README.md", "x\n")])
                self.assertXC(self.static(sb, c1), "S-XC-003")

    def test_state_approval_for_another_code_or_file_does_not_survive_either(self):
        sb, base = self.project()
        wrong = (approval_entry("S-XC-004", PBX, project_hr_hash("C103", "Debug"), n=1)
                 + approval_entry("S-XC-003", "Other/project.pbxproj", project_hr_hash("C203", "Release"), n=2))
        c1 = self.commit(sb, write=[("spec/approvals.toml", wrong), (PBX, pbx(project_settings=PROJECT_NO))])
        self.commit(sb, write=[("README.md", "x\n")])
        self.assertXC(self.static(sb, c1), "S-XC-003")


class TestChangeApprovalStaysSingleUse(StateCase):
    def test_change_approval_clears_once_and_the_unchanged_script_stays_clean(self):
        sb, base = self.project()
        c1 = self.commit(sb, write=[("spec/approvals.toml", approval_entry("S-XC-001", PBX, script_hash("echo hello"))),
                                    (PBX, pbx(scripts=[(SCRIPT_ID, script_obj("echo hello"))]))])
        self.assertAllow(self.static(sb, base), not_codes=("S-XC-001",))
        self.commit(sb, write=[("README.md", "x\n")])
        self.assertAllow(self.static(sb, c1), not_codes=("S-XC-001",))

    def test_second_script_cannot_reuse_the_approval_id_of_the_first(self):
        sb, base = self.project()
        c1 = self.commit(sb, write=[("spec/approvals.toml", approval_entry("S-XC-001", PBX, script_hash("echo hello"))),
                                    (PBX, pbx(scripts=[(SCRIPT_ID, script_obj("echo hello"))]))])
        second = "B0000000000000000000A002"
        both = pbx(scripts=[(SCRIPT_ID, script_obj("echo hello")), (second, script_obj("echo two", second, "Two"))])
        sb.write(PBX, both)
        sb.commit_all("add a second script")
        first = self.static(sb, c1)
        self.assertXC(first, "S-XC-001")
        wanted = needed_hashes(first, "S-XC-001")
        self.assertEqual(len(wanted), 1, first.stderr)
        # the same approval id, now carrying the hash of the second script: the id exists at the base
        sb.write("spec/approvals.toml", approval_entry("S-XC-001", PBX, wanted[0]))
        sb.commit_all("reuse the approval id")
        self.assertXC(self.static(sb, c1), "S-XC-001")

    def test_second_script_with_a_new_approval_id_is_cleared(self):
        sb, base = self.project()
        c1 = self.commit(sb, write=[("spec/approvals.toml", approval_entry("S-XC-001", PBX, script_hash("echo hello"))),
                                    (PBX, pbx(scripts=[(SCRIPT_ID, script_obj("echo hello"))]))])
        second = "B0000000000000000000A002"
        both = pbx(scripts=[(SCRIPT_ID, script_obj("echo hello")), (second, script_obj("echo two", second, "Two"))])
        sb.write(PBX, both)
        sb.commit_all("add a second script")
        wanted = needed_hashes(self.static(sb, c1), "S-XC-001")
        sb.write("spec/approvals.toml", approval_entry("S-XC-001", PBX, script_hash("echo hello"), n=1)
                 + approval_entry("S-XC-001", PBX, wanted[0], n=2))
        sb.commit_all("approve the second script")
        self.assertAllow(self.static(sb, c1), not_codes=("S-XC-001",))


if __name__ == "__main__":
    unittest.main()
