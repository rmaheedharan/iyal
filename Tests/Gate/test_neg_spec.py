"""Black-box negative tests: G-1, G-2, G-3, G-9, G-10 (M0-09T, Iniya). Contract: M0-09F-GATE-FIX-PLAN.md.

# covers: ENG-BOOT-003
# covers: ENG-BOOT-010
"""
import re
import unittest

from gate_harness import ApprovalCase, GateCase, accept_decisions, line_hash, q, sha_text

DECISIONS_ACCEPTED = '[[decision]]\nid = "D-97"\nstatus = "ACCEPTED"\ntitle = "baseline"\n'
DECISIONS_PROPOSED = '[[decision]]\nid = "D-97"\nstatus = "PROPOSED"\ntitle = "baseline"\n'
BASELINE_PRI001 = ('[[known]]\ncode = "V-PRI-001"\nref = "AC-DOC-002"\nreason = "known gap"\n'
                   'decision_ref = "D-97"\n')
BASELINE_PRI002 = BASELINE_PRI001.replace("V-PRI-001", "V-PRI-002")


def set_priority(sb, cid, pri):
    """Set (or remove, pri=None) the priority of one criterion in spec/acceptance.toml."""
    parts = sb.read("spec/acceptance.toml").split("[[criterion]]")
    for i, part in enumerate(parts):
        if f'id = "{cid}"' in part:
            part = re.sub(r'priority = "P\d"\n', "" if pri is None else f'priority = "{pri}"\n', part, count=1)
            parts[i] = part
    sb.write("spec/acceptance.toml", "[[criterion]]".join(parts))


def change_wording(sb, cid="AC-DOC-001", suffix=" exactly"):
    """Edit the prose of one criterion and update its recorded hash. Returns (old_sha, new_sha)."""
    prose = "acceptance/ACCEPTANCE_SPECIFICATION.md"
    start = {"AC-DOC-001": 3, "AC-DOC-002": 6}[cid]
    end = start + 1
    old = line_hash(sb.repo / prose, start, end)
    lines = sb.read(prose).split("\n")
    lines[end - 1] = lines[end - 1].rstrip(".") + suffix + "."
    sb.write(prose, "\n".join(lines))
    new = line_hash(sb.repo / prose, start, end)
    sb.replace("spec/acceptance.toml", old, new)
    return old, new


def approval(target="AC-DOC-001", old=None, new=None, by="rmaheedharan", n=1):
    s = (f'[[approval]]\nid = "AP-{n}"\ntarget_id = {q(target)}\nchange_type = "wording"\n')
    if old:
        s += f"old_sha256 = {q(old)}\n"
    if new:
        s += f"new_sha256 = {q(new)}\n"
    return s + f'approved_by = {q(by)}\ndecision_log_ref = "D-96"\n\n'


class TestG1BaseRequired(GateCase):  # regression (already fixed in 7069514)
    def test_pr_without_base_is_usage_error(self):
        p = self.sandbox().run(["pr"])
        self.assertEqual(p.returncode, 2, p.stderr)

    def test_impacted_without_base_is_usage_error(self):
        p = self.sandbox().run(["impacted"])
        self.assertEqual(p.returncode, 2, p.stderr)

    def test_pr_and_impacted_with_base_are_not_usage_errors(self):
        sb = self.sandbox()
        for mode in ("pr", "impacted"):
            with self.subTest(mode=mode):
                self.assertNotEqual(sb.run([mode, "--base", "HEAD"]).returncode, 2)

    def test_spec_without_base_still_works(self):
        self.assertAllow(self.sandbox().run(["spec"]))


class TestG2Priority(GateCase):
    def test_clean_priorities_allow(self):
        self.assertAllow(self.sandbox().run(["spec"]), not_codes=("V-PRI-001", "V-PRI-002"))

    def test_missing_priority_is_V_PRI_001_only(self):
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", None)
        sb.commit_all()
        p = sb.run(["spec"])
        self.assertBlock(p, 10, "V-PRI-001")
        self.assertNoCode(p, "V-PRI-002")

    def test_priority_lower_than_requirement_is_V_PRI_002_only(self):
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", "P2")  # linked requirement FR-DOC-002 is P1
        sb.commit_all()
        p = sb.run(["spec"])
        self.assertBlock(p, 10, "V-PRI-002")
        self.assertNoCode(p, "V-PRI-001")

    def test_priority_higher_than_requirement_is_allowed(self):
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", "P0")
        sb.commit_all()
        self.assertAllow(sb.run(["spec"]), not_codes=("V-PRI-002",))

    def test_V_PRI_002_is_never_baselineable(self):
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", "P2")
        sb.write("spec/baseline.toml", BASELINE_PRI002)
        sb.write("spec/decisions.toml", DECISIONS_ACCEPTED)
        sb.commit_all()
        p = sb.run(["spec"])
        self.assertBlock(p, 10, "V-PRI-002")
        for f in p.report["findings"]:
            if f["code"] == "V-PRI-002":
                self.assertEqual(f["status"], "FAIL")

    def test_V_PRI_001_baselined_with_accepted_decision_is_known_gap(self):
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", None)
        sb.write("spec/baseline.toml", BASELINE_PRI001)
        sb.write("spec/decisions.toml", DECISIONS_ACCEPTED)
        accept_decisions(sb, "D-97", toml=False)  # the log row must be in the base commit (read at the base)
        sb.commit_all()
        p = sb.run(["spec"])
        self.assertAllow(p)
        hits = [f for f in p.report["findings"] if f["code"] == "V-PRI-001"]
        self.assertTrue(hits)
        self.assertTrue(all(f["status"] == "KNOWN_GAP" for f in hits))


class TestReqLinks(GateCase):  # amendment: V-REQ-004 split from V-REQ-002
    def test_link_to_missing_requirement_is_V_REQ_004(self):
        sb = self.sandbox()
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-002"]', 'requirement_ids = ["FR-DOC-777"]')
        p = sb.run(["spec"])
        self.assertBlock(p, 10, "V-REQ-004")
        self.assertNoCode(p, "V-REQ-002")

    def test_empty_requirement_ids_is_V_REQ_002_not_004(self):
        sb = self.sandbox()
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-002"]', "requirement_ids = []")
        p = sb.run(["spec"])
        self.assertBlock(p, 10, "V-REQ-002")
        self.assertNoCode(p, "V-REQ-004")

    def test_V_REQ_004_is_never_baselineable(self):
        sb = self.sandbox(commit=False)
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-002"]', 'requirement_ids = ["FR-DOC-777"]')
        sb.write("spec/baseline.toml", BASELINE_PRI001.replace("V-PRI-001", "V-REQ-004"))
        sb.write("spec/decisions.toml", DECISIONS_ACCEPTED)
        sb.commit_all()
        self.assertBlock(sb.run(["spec"]), 10, "V-REQ-004")


class TestG2BaselineRatchet(GateCase):
    def _base_without_priority(self, baseline_in_base):
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", None)
        sb.write("spec/decisions.toml", DECISIONS_ACCEPTED)
        accept_decisions(sb, "D-97", toml=False)  # the log row must be in the base commit (read at the base)
        if baseline_in_base:
            sb.write("spec/baseline.toml", BASELINE_PRI001)
        sb.commit_all()
        return sb

    def test_unchanged_baseline_vs_base_is_allowed(self):
        sb = self._base_without_priority(True)
        self.assertAllow(sb.run(["spec", "--base", "HEAD"]), not_codes=("V-GATE-006",))

    def test_baseline_entry_added_since_base_is_V_GATE_006(self):
        sb = self._base_without_priority(False)
        sb.write("spec/baseline.toml", BASELINE_PRI001)  # entry is new relative to --base
        p = sb.run(["spec", "--base", "HEAD"])
        self.assertBlock(p, 10, "V-GATE-006")

    def test_baseline_entry_added_to_empty_baseline_file_is_V_GATE_006(self):
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", None)
        sb.write("spec/decisions.toml", DECISIONS_ACCEPTED)
        sb.write("spec/baseline.toml", "# empty baseline\n")
        sb.commit_all()
        sb.write("spec/baseline.toml", BASELINE_PRI001)
        self.assertBlock(sb.run(["spec", "--base", "HEAD"]), 10, "V-GATE-006")

    def test_baseline_entry_added_in_working_tree_default_base(self):
        sb = self._base_without_priority(False)
        sb.write("spec/baseline.toml", BASELINE_PRI001)
        p = sb.run(["spec"])  # default base is HEAD
        self.assertBlock(p, 10, "V-GATE-006")


class TestG2DecisionRef(GateCase):
    def _sb(self, decisions):
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", None)
        sb.write("spec/baseline.toml", BASELINE_PRI001)
        if decisions is not None:
            sb.write("spec/decisions.toml", decisions)
        if decisions == DECISIONS_ACCEPTED:
            accept_decisions(sb, "D-97", toml=False)  # the log row must be in the base commit (read at the base)
        sb.commit_all()
        return sb

    def test_accepted_decision_is_allowed(self):
        p = self._sb(DECISIONS_ACCEPTED).run(["spec"])
        self.assertAllow(p, not_codes=("V-GATE-007",))

    def test_proposed_decision_is_V_GATE_007(self):
        self.assertBlock(self._sb(DECISIONS_PROPOSED).run(["spec"]), 10, "V-GATE-007")

    def test_decision_missing_from_file_is_V_GATE_007(self):
        other = '[[decision]]\nid = "D-1"\nstatus = "ACCEPTED"\n'
        self.assertBlock(self._sb(other).run(["spec"]), 10, "V-GATE-007")

    def test_no_decisions_file_is_V_GATE_007(self):
        self.assertBlock(self._sb(None).run(["spec"]), 10, "V-GATE-007")


class TestG3Approval(ApprovalCase):
    def _changed(self):
        sb = self.sandbox()
        old, new = change_wording(sb)
        return sb, old, new

    def test_unapproved_wording_change_is_V_SPC_001(self):
        sb, _, _ = self._changed()
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-001")

    def test_exact_old_new_approval_allows(self):
        sb, old, new = self._changed()
        sb.write("spec/approvals.toml", approval(old=old, new=new))
        self.assertAllow(sb.run(["spec"]), not_codes=("V-SPC-001", "V-SPC-004"))

    def test_approval_without_old_new_is_V_SPC_004(self):
        sb, _, _ = self._changed()
        sb.write("spec/approvals.toml", approval())
        p = sb.run(["spec"])
        self.assertBlock(p, 15, "V-SPC-004")
        self.assertIn("V-SPC-001", p.codes)  # and it approves nothing

    def test_approval_with_only_old_is_V_SPC_004(self):
        sb, old, _ = self._changed()
        sb.write("spec/approvals.toml", approval(old=old))
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-004")

    def test_approval_with_only_new_is_V_SPC_004(self):
        sb, _, new = self._changed()
        sb.write("spec/approvals.toml", approval(new=new))
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-004")

    def test_approval_for_other_change_does_not_approve_this_one(self):
        sb = self.sandbox()
        old, new1 = change_wording(sb, suffix=" exactly")
        # the approval names the old->new1 change; the file actually carries a different wording
        sb.write("spec/approvals.toml", approval(old=old, new=new1))
        sb.write("acceptance/ACCEPTANCE_SPECIFICATION.md", sb.read("acceptance/ACCEPTANCE_SPECIFICATION.md")
                 .replace("exactly.", "differently."))
        new2 = line_hash(sb.repo / "acceptance/ACCEPTANCE_SPECIFICATION.md", 3, 4)
        sb.replace("spec/acceptance.toml", new1, new2)
        p = sb.run(["spec"])
        self.assertBlock(p, 15, "V-SPC-001")
        # (V-SPC-004 means only "approval lacks id/old/new" after the plan amendment; not asserted here)

    def test_approval_for_other_criterion_does_not_approve_this_one(self):
        sb, old, new = self._changed()
        sb.write("spec/approvals.toml", approval(target="AC-DOC-002", old=old, new=new))
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-001")

    def test_approval_reused_for_second_change_after_commit(self):
        """Commit change 1 with its approval; a later change 2 must not be covered by the old approval."""
        sb = self.sandbox()
        old, new1 = change_wording(sb, suffix=" exactly")
        sb.write("spec/approvals.toml", approval(old=old, new=new1))
        sb.commit_all("change 1 approved")
        _, new2 = change_wording(sb, suffix=" always")
        p = sb.run(["spec"])
        self.assertBlock(p, 15, "V-SPC-001")
        self.assertNoCode(p, "V-GATE-009")

    def test_approval_already_present_at_base_is_single_use(self):
        sb = self.sandbox(commit=False)
        prose = "acceptance/ACCEPTANCE_SPECIFICATION.md"
        old = line_hash(sb.repo / prose, 3, 4)
        # compute the "new" hash the change below will produce, and pre-record the approval in the BASE
        sb2 = self.sandbox()
        _, new = change_wording(sb2)
        sb.write("spec/approvals.toml", approval(old=old, new=new))
        sb.commit_all("approval recorded in advance")
        change_wording(sb)
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-001")

    def test_same_approval_added_with_the_change_is_accepted(self):
        sb = self.sandbox()
        old, new = change_wording(sb)
        sb.write("spec/approvals.toml", approval(old=old, new=new))
        self.assertAllow(sb.run(["spec"]))

    def test_agent_cannot_approve(self):
        sb, old, new = self._changed()
        sb.write("spec/approvals.toml", approval(old=old, new=new, by="Arul"))
        p = sb.run(["spec"])
        self.assertNotEqual(p.returncode, 0, p.stderr)
        self.assertTrue({"V-SPC-001", "V-SPC-003"} & p.codes, p.codes)


def pri_approval(old, new, target="AC-DOC-002", n=1):
    return (f'[[approval]]\nid = "AP-{n}"\ntarget_id = {q(target)}\nchange_type = "priority_below_requirement"\n'
            f'old = {q(old)}\nnew = {q(new)}\napproved_by = "rmaheedharan"\ndecision_log_ref = "D-96"\n\n')


class TestPriorityBelowRequirementApproval(ApprovalCase):
    def _sb(self, approval_text):
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", "P2")  # linked requirement FR-DOC-002 is P1
        sb.commit_all()
        if approval_text:
            sb.write("spec/approvals.toml", approval_text)
        return sb

    def test_without_approval_is_V_PRI_002(self):
        self.assertBlock(self._sb(None).run(["spec"]), 10, "V-PRI-002")

    def test_exact_approval_added_since_base_allows(self):
        p = self._sb(pri_approval("P1", "P2")).run(["spec"])
        self.assertAllow(p, not_codes=("V-PRI-002",))

    def test_approval_with_wrong_old_value_does_not_approve(self):
        self.assertBlock(self._sb(pri_approval("P0", "P2")).run(["spec"]), 10, "V-PRI-002")

    def test_approval_with_wrong_new_value_does_not_approve(self):
        self.assertBlock(self._sb(pri_approval("P1", "P1")).run(["spec"]), 10, "V-PRI-002")

    def test_approval_for_other_criterion_does_not_approve(self):
        self.assertBlock(self._sb(pri_approval("P1", "P2", target="AC-DOC-001")).run(["spec"]), 10, "V-PRI-002")

    def test_state_approval_stays_valid_when_already_at_base(self):
        """R2-1: priority_below_requirement is a STATE approval, valid while its exact old/new holds."""
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", "P2")
        sb.write("spec/approvals.toml", pri_approval("P1", "P2"))
        sb.commit_all()
        self.assertAllow(sb.run(["spec"]), not_codes=("V-PRI-002",))

    def test_state_approval_stops_applying_when_values_change(self):
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", "P2")
        sb.write("spec/approvals.toml", pri_approval("P0", "P2"))  # names a different old value
        sb.commit_all()
        self.assertBlock(sb.run(["spec"]), 10, "V-PRI-002")


def priority_change_approval(old, new, n=7):
    return (f'[[approval]]\nid = "AP-{n}"\ntarget_id = "AC-DOC-002"\nchange_type = "priority"\n'
            f'old = {q(old)}\nnew = {q(new)}\napproved_by = "rmaheedharan"\ndecision_log_ref = "D-96"\n\n')


class TestPriorityChangeApprovalIsSingleUse(ApprovalCase):
    def test_priority_change_with_new_approval_is_allowed(self):
        sb = self.sandbox()
        set_priority(sb, "AC-DOC-002", "P0")
        sb.write("spec/approvals.toml", priority_change_approval("P1", "P0"))
        self.assertAllow(sb.run(["spec"]), not_codes=("V-SPC-002",))

    def test_priority_change_without_approval_is_V_SPC_002(self):
        sb = self.sandbox()
        set_priority(sb, "AC-DOC-002", "P0")
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-002")

    def test_priority_change_approval_already_at_base_cannot_approve_again(self):
        sb = self.sandbox(commit=False)
        sb.write("spec/approvals.toml", priority_change_approval("P1", "P0"))
        sb.commit_all("approval recorded in advance")
        set_priority(sb, "AC-DOC-002", "P0")
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-002")


class TestG9Fixtures(GateCase):
    def test_fixture_with_sha_is_allowed(self):
        self.assertAllow(self.sandbox().run(["spec"]), not_codes=("V-FIX-002", "V-FIX-003"))

    def test_fixture_entry_without_sha256_is_V_FIX_002(self):
        sb = self.sandbox()
        txt = sb.read("spec/fixtures.toml")
        sb.write("spec/fixtures.toml", re.sub(r'sha256 = "[0-9a-f]{64}"\n', "", txt))
        self.assertBlock(sb.run(["spec"]), 10, "V-FIX-002")

    def test_unlisted_file_under_fixtures_is_V_FIX_003(self):
        sb = self.sandbox()
        sb.write("Tests/Fixtures/Markdown/extra.md", "# extra\n")
        self.assertBlock(sb.run(["spec"]), 10, "V-FIX-003")

    def test_unlisted_tamil_named_fixture_is_V_FIX_003(self):
        sb = self.sandbox()
        sb.write("Tests/Fixtures/Markdown/ஆவணம்.md", "# x\n")
        self.assertBlock(sb.run(["spec"]), 10, "V-FIX-003")

    def test_fixture_entry_pointing_at_a_directory_is_V_FIX_001(self):
        sb = self.sandbox()
        sb.write("spec/fixtures.toml", sb.read("spec/fixtures.toml") +
                 '\n[[fixture]]\nid = "FX-DIR"\nversion = "1"\npath = "Tests/Fixtures/Markdown"\n'
                 f'sha256 = {q(sha_text("x"))}\nowner = "iniya"\n')
        self.assertBlock(sb.run(["spec"]), 10, "V-FIX-001")

    def test_unlisted_file_under_fixtures_gate_is_V_FIX_003(self):
        sb = self.sandbox()
        sb.write("Tests/Fixtures/Gate/sample.txt", "data\n")
        self.assertBlock(sb.run(["spec"]), 10, "V-FIX-003")

    def test_listed_file_under_fixtures_gate_is_allowed(self):
        sb = self.sandbox()
        body = "data\n"
        sb.write("Tests/Fixtures/Gate/sample.txt", body)
        sb.write("spec/fixtures.toml", sb.read("spec/fixtures.toml") +
                 '\n[[fixture]]\nid = "FX-GATE-01"\nversion = "1"\npath = "Tests/Fixtures/Gate/sample.txt"\n'
                 f'sha256 = {q(sha_text(body))}\nowner = "iniya"\n')
        self.assertAllow(sb.run(["spec"]), not_codes=("V-FIX-001", "V-FIX-003"))

    def test_listed_extra_fixture_is_allowed(self):
        sb = self.sandbox()
        body = "# extra\n"
        sb.write("Tests/Fixtures/Markdown/extra.md", body)
        sb.write("spec/fixtures.toml", sb.read("spec/fixtures.toml") +
                 f'\n[[fixture]]\nid = "FX-MD-02"\nversion = "1"\npath = "Tests/Fixtures/Markdown/extra.md"\n'
                 f'sha256 = {q(sha_text(body))}\nowner = "iniya"\n')
        self.assertAllow(sb.run(["spec"]), not_codes=("V-FIX-002", "V-FIX-003"))


class TestG10InternalError(GateCase):
    CRASHES = {
        "requirement_ids-not-a-list": ("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-001"]',
                                       "requirement_ids = 5"),
        "priority-is-a-list": ("spec/acceptance.toml", 'priority = "P0"', 'priority = ["P0"]'),
        "covers-not-a-list": ("spec/tests.toml", 'covers = ["AC-DOC-002"]', "covers = 5"),
    }

    def test_clean_run_has_no_internal_error(self):
        self.assertNoCode(self.sandbox().run(["spec"]), "V-GATE-009")

    def test_internal_error_writes_report_and_exits_16(self):
        for name, (rel, old, new) in self.CRASHES.items():
            with self.subTest(case=name):
                sb = self.sandbox()
                sb.replace(rel, old, new)
                p = sb.run(["spec"])
                self.assertIsNotNone(p.report, "no report written after an internal error\n" + p.stderr)
                self.assertBlock(p, 16, "V-GATE-009")
                self.assertEqual(p.report["decision"], "BLOCK")
                self.assertNotIn("Traceback", p.stdout)

    def test_internal_error_never_allows_in_commit_mode(self):
        sb = self.sandbox()
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-001"]', "requirement_ids = 5")
        sb.stage("spec")
        p = sb.run(["commit"])
        self.assertNotEqual(p.returncode, 0)
        self.assertEqual(p.returncode, 16, p.stderr)

    def test_safety_net_any_failing_finding_blocks(self):
        """Invariant over several broken repos: a FAIL finding must never coexist with ALLOW / exit 0."""
        scenarios = []
        sb = self.sandbox(commit=False)
        set_priority(sb, "AC-DOC-002", None)
        sb.commit_all()
        scenarios.append((sb, ["spec"]))
        sb = self.sandbox()
        change_wording(sb)
        scenarios.append((sb, ["spec"]))
        sb = self.sandbox()
        sb.write("Tests/Fixtures/Markdown/extra.md", "x\n")
        scenarios.append((sb, ["spec"]))
        for sb, args in scenarios:
            p = sb.run(args)
            self.assertIsNotNone(p.report)
            fails = [f for f in p.report["findings"] if f["status"] == "FAIL"]
            self.assertTrue(fails)
            self.assertNotEqual(p.returncode, 0)
            self.assertEqual(p.report["decision"], "BLOCK")


if __name__ == "__main__":
    unittest.main()
