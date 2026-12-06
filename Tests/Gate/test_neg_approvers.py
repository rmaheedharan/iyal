"""Black-box tests for GATE-APPR-001 (approvers from the base, accepted decision refs, kind = human, duplicate
approval ids) and GATE-LINK-001 / the GOV requirement family (requirement_ids changes need an approval).

# covers: ENG-BOOT-003
# covers: ENG-BOOT-010
"""
import re
import unittest

from gate_harness import DECISION_LOG_HEAD, ApprovalCase, accept_decisions, q
from test_neg_spec import change_wording
from test_neg_xcode import PBX, SCRIPT_ID, XcodeCase, approval_entry, pbx, script_hash, script_obj


def appr(n, by="rmaheedharan", ref="D-96", target="AC-DOC-001", change="wording", old=None, new=None, extra=""):
    s = f'[[approval]]\nid = "AP-{n}"\ntarget_id = {q(target)}\nchange_type = {q(change)}\n'
    if old is not None:
        s += f"old = {q(old)}\n"
    if new is not None:
        s += f"new = {q(new)}\n"
    return s + f'approved_by = {q(by)}\ndecision_log_ref = {q(ref)}\n{extra}\n'


APPROVERS_HUMAN = '[[approver]]\nid = "rmaheedharan"\nkind = "human"\n\n'
WAIVER = ('[[waiver]]\nwaiver_id = "W-1"\nac_id = "AC-DOC-002"\nreason_not_automatable = "visual judgement"\n'
          'automated_part_test_ids = ["T-DOC-2"]\nhuman_review = "owner reviews screenshots"\n'
          'approved_by = "{by}"\napproval_ref = "D-96"\nexpires = "2099-01-01"\n')
QUARANTINE = ('[[quarantine]]\nid = "Q-1"\ntest_id = "T-DOC-2"\nowner = "iniya"\nissue = "ISSUE-1"\n'
              'reason = "flaky timing"\nroot_cause = "race in watcher"\naffected_ac = ["AC-DOC-002"]\n'
              'compensating_verification = "T-DOC-1"\ncreated = "2099-01-01"\nexpiry = "2099-01-10"\n'
              'approved_by = "{by}"\napproval_ref = "D-96"\n')


class TestApproverRules(ApprovalCase):
    """GATE-APPR-001: approvers come from the BASE; bootstrap only for human CODEOWNERS owners; every approval's
    decision_log_ref must be ACCEPTED at base (decisions.toml) and in project/DECISION_LOG.md; kind = human."""

    def _changed(self):
        sb = self.sandbox()
        old, new = change_wording(sb)
        return sb, old, new

    def assertBlockedWith(self, p, code):
        self.assertNotEqual(p.returncode, 0, p.stderr)
        self.assertIn(code, p.codes, f"codes={sorted(p.codes)}\n{p.stderr}")

    def test_control_listed_human_with_accepted_ref_approves(self):
        sb, old, new = self._changed()
        sb.write("spec/approvals.toml", appr(1, old=old, new=new))
        self.assertAllow(sb.run(["spec"]), not_codes=("V-SPC-001", "V-SPC-003"))

    # ---- approvers read from the base ----
    def test_approver_added_only_at_head_is_ignored_when_base_has_approvers(self):
        sb, old, new = self._changed()
        sb.write("spec/approvers.toml", APPROVERS_HUMAN + '[[approver]]\nid = "newguy"\nkind = "human"\n')
        sb.write("spec/approvals.toml", appr(1, by="newguy", old=old, new=new))
        p = sb.run(["spec"])
        self.assertBlockedWith(p, "V-SPC-001")
        self.assertIn("V-SPC-003", p.codes)

    def test_approver_added_at_head_cannot_approve_a_waiver(self):
        sb = self.sandbox(commit=False)
        sb.commit_all("base")
        sb.write("spec/approvers.toml", APPROVERS_HUMAN + '[[approver]]\nid = "newguy"\nkind = "human"\n')
        sb.write("spec/waivers.toml", WAIVER.format(by="newguy"))
        self.assertBlockedWith(sb.run(["spec"]), "V-WVR-001")

    def test_waiver_approved_by_a_base_approver_is_clean(self):
        sb = self.sandbox()
        sb.write("spec/waivers.toml", WAIVER.format(by="rmaheedharan"))
        self.assertAllow(sb.run(["spec"]), not_codes=("V-WVR-001",))

    def test_approver_added_at_head_cannot_approve_a_quarantine(self):
        sb = self.sandbox()
        sb.write("spec/approvers.toml", APPROVERS_HUMAN + '[[approver]]\nid = "newguy"\nkind = "human"\n')
        sb.write("spec/quarantine.toml", QUARANTINE.format(by="newguy"))
        self.assertBlockedWith(sb.run(["spec"]), "V-QUA-003")

    def test_quarantine_approved_by_a_base_approver_is_clean(self):
        sb = self.sandbox()
        sb.write("spec/quarantine.toml", QUARANTINE.format(by="rmaheedharan"))
        self.assertNoCode(sb.run(["spec"]), "V-QUA-003", "V-QUA-001", "V-QUA-005")

    def test_approver_removed_at_head_still_counts_from_base(self):
        sb, old, new = self._changed()
        sb.write("spec/approvers.toml", "# nobody\n")
        sb.write("spec/approvals.toml", appr(1, old=old, new=new))
        self.assertAllow(sb.run(["spec"]), not_codes=("V-SPC-001", "V-SPC-003"))

    # ---- bootstrap: the base has no approvers.toml ----
    def _bootstrap(self, head_approvers):
        sb = self.sandbox(commit=False)
        (sb.repo / "spec/approvers.toml").unlink()
        sb.commit_all("base without approvers")
        old, new = change_wording(sb)
        sb.write("spec/approvers.toml", head_approvers)
        sb.write("spec/approvals.toml", appr(1, by=re.search(r'id = "([^"]+)"', head_approvers).group(1), old=old, new=new))
        return sb

    def test_bootstrap_with_a_codeowners_human_is_an_approver_with_evidence(self):
        p = self._bootstrap(APPROVERS_HUMAN).run(["spec"])
        self.assertAllow(p, not_codes=("V-SPC-001", "V-SPC-003"))
        ids = [r["id"] for r in p.report["results"]]
        self.assertIn("approvers-introduced", ids)

    def test_no_approvers_introduced_evidence_when_base_has_approvers(self):
        sb, old, new = self._changed()
        sb.write("spec/approvals.toml", appr(1, old=old, new=new))
        p = sb.run(["spec"])
        self.assertNotIn("approvers-introduced", [r["id"] for r in p.report["results"]])

    def test_bootstrap_with_a_non_owner_id_is_not_an_approver(self):
        p = self._bootstrap('[[approver]]\nid = "mallory"\nkind = "human"\n').run(["spec"])
        self.assertBlockedWith(p, "V-SPC-003")
        self.assertIn("V-SPC-001", p.codes)

    def test_bootstrap_mixing_owner_and_non_owner_flags_the_non_owner(self):
        p = self._bootstrap(APPROVERS_HUMAN + '[[approver]]\nid = "mallory"\nkind = "human"\n').run(["spec"])
        self.assertBlockedWith(p, "V-SPC-003")

    # ---- decision_log_ref must be accepted ----
    def test_unknown_decision_ref_is_V_SPC_003(self):
        sb, old, new = self._changed()
        sb.write("spec/approvals.toml", appr(1, ref="D-555", old=old, new=new))
        p = sb.run(["spec"])
        self.assertBlockedWith(p, "V-SPC-003")
        self.assertIn("V-SPC-001", p.codes)  # and it approves nothing

    def test_forged_approved_by_with_a_ref_that_is_not_accepted_is_blocked(self):
        sb = self.sandbox(commit=False)
        accept_decisions(sb, "D-77", toml_status="PROPOSED")
        sb.commit_all("base")
        old, new = change_wording(sb)
        sb.write("spec/approvals.toml", appr(1, by="rmaheedharan", ref="D-77", old=old, new=new))
        p = sb.run(["spec"])
        self.assertBlockedWith(p, "V-SPC-003")
        self.assertIn("V-SPC-001", p.codes)

    def test_ref_accepted_in_toml_but_not_in_the_log_is_not_accepted(self):
        sb = self.sandbox(commit=False)
        accept_decisions(sb, "D-78", log=False)
        sb.commit_all("base")
        old, new = change_wording(sb)
        sb.write("spec/approvals.toml", appr(1, ref="D-78", old=old, new=new))
        self.assertBlockedWith(sb.run(["spec"]), "V-SPC-003")

    def test_ref_accepted_in_the_log_but_proposed_in_toml_is_not_accepted(self):
        sb = self.sandbox(commit=False)
        accept_decisions(sb, "D-79", toml_status="PROPOSED")
        sb.commit_all("base")
        old, new = change_wording(sb)
        sb.write("spec/approvals.toml", appr(1, ref="D-79", old=old, new=new))
        self.assertBlockedWith(sb.run(["spec"]), "V-SPC-003")

    def test_ref_accepted_only_at_head_is_not_accepted(self):
        sb = self.sandbox()
        old, new = change_wording(sb)
        accept_decisions(sb, "D-80")  # a change must not accept its own decision
        sb.write("spec/approvals.toml", appr(1, ref="D-80", old=old, new=new))
        self.assertBlockedWith(sb.run(["spec"]), "V-SPC-003")

    # ---- kind = human ----
    def test_approver_without_kind_is_not_human(self):
        sb = self.sandbox(commit=False)
        sb.write("spec/approvers.toml", '[[approver]]\nid = "rmaheedharan"\n')
        sb.commit_all("base")
        old, new = change_wording(sb)
        sb.write("spec/approvals.toml", appr(1, old=old, new=new))
        p = sb.run(["spec"])
        self.assertBlockedWith(p, "V-SPC-001")

    def test_approver_with_kind_agent_is_not_human(self):
        sb = self.sandbox(commit=False)
        sb.write("spec/approvers.toml", '[[approver]]\nid = "rmaheedharan"\nkind = "agent"\n')
        sb.commit_all("base")
        old, new = change_wording(sb)
        sb.write("spec/approvals.toml", appr(1, old=old, new=new))
        self.assertBlockedWith(sb.run(["spec"]), "V-SPC-001")

    # ---- duplicate approval ids ----
    def test_duplicate_approval_ids_are_V_SPC_004(self):
        sb, old, new = self._changed()
        sb.write("spec/approvals.toml", appr(1, old=old, new=new) + appr(1, target="AC-DOC-002", old=old, new=new))
        self.assertBlockedWith(sb.run(["spec"]), "V-SPC-004")

    def test_distinct_approval_ids_are_not_V_SPC_004(self):
        sb, old, new = self._changed()
        sb.write("spec/approvals.toml", appr(1, old=old, new=new) + appr(2, target="AC-DOC-002", old=old, new=new))
        p = sb.run(["spec"])
        self.assertNotIn("V-SPC-004", p.codes)


class TestRequirementLinkChanges(ApprovalCase):
    """GATE-LINK-001 / GOV family: requirement_ids of a base criterion cannot change without an approval."""

    def _link_change(self, new_ids='["FR-DOC-001", "FR-DOC-002"]'):
        sb = self.sandbox()
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-001"]', f"requirement_ids = {new_ids}")
        return sb

    def test_GOV_TEAM_001_is_a_valid_requirement_id(self):
        sb = self.sandbox(commit=False)
        sb.replace("spec/requirements.toml", 'id = "FR-DOC-002"', 'id = "GOV-TEAM-001"')
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-002"]', 'requirement_ids = ["GOV-TEAM-001"]')
        sb.commit_all("base")
        p = sb.run(["spec"])
        self.assertAllow(p, not_codes=("V-ID-002", "V-REQ-004"))

    def test_unknown_family_prefix_is_still_an_invalid_requirement_id(self):
        sb = self.sandbox(commit=False)
        sb.replace("spec/requirements.toml", 'id = "FR-DOC-002"', 'id = "GOVX-TEAM-001"')
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-002"]', 'requirement_ids = ["GOVX-TEAM-001"]')
        sb.commit_all("base")
        self.assertBlock(sb.run(["spec"]), 10, "V-ID-002")

    def test_changed_requirement_ids_without_approval_is_blocked(self):
        p = self._link_change().run(["spec"])
        self.assertBlock(p, 15, "V-SPC-002")

    def test_changed_requirement_ids_with_exact_sorted_approval_is_allowed(self):
        sb = self._link_change()
        sb.write("spec/approvals.toml", appr(1, change="requirement_ids", old="FR-DOC-001", new="FR-DOC-001,FR-DOC-002"))
        self.assertAllow(sb.run(["spec"]), not_codes=("V-SPC-002",))

    def test_approval_with_unsorted_new_value_does_not_approve(self):
        sb = self._link_change()
        sb.write("spec/approvals.toml", appr(1, change="requirement_ids", old="FR-DOC-001", new="FR-DOC-002,FR-DOC-001"))
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-002")

    def test_approval_with_wrong_old_value_does_not_approve(self):
        sb = self._link_change()
        sb.write("spec/approvals.toml", appr(1, change="requirement_ids", old="FR-DOC-002", new="FR-DOC-001,FR-DOC-002"))
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-002")

    def test_approval_with_unaccepted_decision_ref_does_not_approve(self):
        sb = self._link_change()
        sb.write("spec/approvals.toml", appr(1, ref="D-555", change="requirement_ids", old="FR-DOC-001",
                                             new="FR-DOC-001,FR-DOC-002"))
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-002")

    def test_approval_for_another_criterion_does_not_approve(self):
        sb = self._link_change()
        sb.write("spec/approvals.toml", appr(1, target="AC-DOC-002", change="requirement_ids", old="FR-DOC-001",
                                             new="FR-DOC-001,FR-DOC-002"))
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-002")

    def test_removing_a_link_needs_an_approval_too(self):
        sb = self.sandbox(commit=False)
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-001"]', 'requirement_ids = ["FR-DOC-001", "FR-DOC-002"]')
        sb.commit_all("base with two links")
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-001", "FR-DOC-002"]', 'requirement_ids = ["FR-DOC-001"]')
        self.assertBlock(sb.run(["spec"]), 15, "V-SPC-002")

    def test_reordering_the_same_links_is_not_a_change(self):
        sb = self.sandbox(commit=False)
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-001"]', 'requirement_ids = ["FR-DOC-001", "FR-DOC-002"]')
        sb.commit_all("base with two links")
        sb.replace("spec/acceptance.toml", 'requirement_ids = ["FR-DOC-001", "FR-DOC-002"]', 'requirement_ids = ["FR-DOC-002", "FR-DOC-001"]')
        self.assertAllow(sb.run(["spec"]), not_codes=("V-SPC-002",))

    def test_unchanged_requirement_ids_need_no_approval(self):
        self.assertAllow(self.sandbox().run(["spec"]), not_codes=("V-SPC-002",))


TABLE_NO_STATUS = "| ID | Decision | Owner | Notes |\n|---|---|---|---|\n"
TABLE_STATUS_SECOND = "| ID | Status | Decision |\n|---|---|---|\n"


class TestDecisionLogStatusColumn(XcodeCase):
    """GATE-APPR-001: a decision counts as accepted in project/DECISION_LOG.md only when the Status column (found
    from the table header) of its row starts with ACCEPTED, and spec/decisions.toml agrees at the base."""

    def _toml(self, ids, status="ACCEPTED"):
        return "".join(f'[[decision]]\nid = {q(i)}\nstatus = {q(status)}\ntitle = "t"\n\n' for i in ["D-96"] + list(ids))

    def _script_probe(self, log, ref, toml_status="ACCEPTED"):
        """Exit code of a script approval that cites `ref`, with `log` as the decision log at the base."""
        sb, base = self.project(extra={"project/DECISION_LOG.md": log, "spec/decisions.toml": self._toml([ref], toml_status)})
        sb.write("spec/approvals.toml", approval_entry("S-XC-001", PBX, script_hash("echo hello"), ref=ref))
        return self.change(sb, base, PBX, pbx(scripts=[(SCRIPT_ID, script_obj("echo hello"))]))

    def _wording_probe(self, log, ref):
        sb = self.sandbox(commit=False)
        sb.write("project/DECISION_LOG.md", log)
        sb.write("spec/decisions.toml", self._toml([ref]))
        sb.commit_all("base")
        old, new = change_wording(sb)
        sb.write("spec/approvals.toml", appr(1, ref=ref, old=old, new=new))
        return sb.run(["spec"])

    def _accepted(self, log, ref):
        p = self._script_probe(log, ref)
        self.assertEqual(p.returncode, 0, f"{ref} should count as accepted\n{p.stderr}")
        return p

    def _not_accepted(self, log, ref, **kw):
        p = self._script_probe(log, ref, **kw)
        self.assertXC(p, "S-XC-001")
        return p

    def _rows(self, *rows, head=DECISION_LOG_HEAD):
        return head + "".join(r + "\n" for r in rows)

    def test_the_word_accepted_in_the_decision_text_does_not_count(self):
        self._not_accepted(self._rows("| D-1 | title says ACCEPTED in the text | PROPOSED | x | y |"), "D-1")

    def test_accepted_only_in_the_owner_or_notes_cell_does_not_count(self):
        self._not_accepted(self._rows("| D-4 | t | PROPOSED | ACCEPTED | y |"), "D-4")
        self._not_accepted(self._rows("| D-5 | t | PROPOSED | x | ACCEPTED |"), "D-5")

    def test_accepted_with_a_note_or_in_bold_counts(self):
        for ref, cell in (("D-2", "ACCEPTED"), ("D-3", "ACCEPTED (owner, 2026-12-06)"), ("D-7", "**ACCEPTED**")):
            with self.subTest(cell=cell):
                self._accepted(self._rows(f"| {ref} | t | {cell} | x | y |"), ref)

    def test_negated_forms_do_not_count(self):
        for ref, cell in (("D-6", "ACCEPTED NOT yet"), ("D-8", "ACCEPTED BY NOT the owner"), ("D-9", "NOT ACCEPTED"),
                          ("D-10", "PROPOSED")):
            with self.subTest(cell=cell):
                self._not_accepted(self._rows(f"| {ref} | t | {cell} | x | y |"), ref)

    def test_table_without_a_status_column_counts_nothing(self):
        self._not_accepted(TABLE_NO_STATUS + "| D-11 | t | ACCEPTED | y |\n", "D-11")

    def test_status_column_is_found_per_table(self):
        log = (TABLE_NO_STATUS + "| D-12 | t | ACCEPTED | y |\n\n" + TABLE_STATUS_SECOND +
               "| D-13 | ACCEPTED | t |\n| D-14 | PROPOSED | t |\n")
        self._accepted(log, "D-13")
        self._not_accepted(log, "D-12")
        self._not_accepted(log, "D-14")

    def test_pipe_inside_a_code_span_does_not_shift_the_status_column(self):
        self._accepted(self._rows("| D-15 | uses `a|b` in the text | ACCEPTED | x | y |"), "D-15")
        self._not_accepted(self._rows("| D-16 | uses `a|b` in the text | PROPOSED | ACCEPTED | y |"), "D-16")

    def test_blank_line_between_rows_does_not_break_the_table(self):
        log = self._rows("| D-17 | t | ACCEPTED | x | y |", "", "| D-18 | t | ACCEPTED | x | y |")
        self._accepted(log, "D-18")

    def test_row_accepted_in_the_log_but_not_in_decisions_toml_does_not_count(self):
        self._not_accepted(self._rows("| D-19 | t | ACCEPTED | x | y |"), "D-19", toml_status="PROPOSED")

    def test_spec_approval_is_judged_by_the_status_column_too(self):
        bad = self._wording_probe(self._rows("| D-1 | says ACCEPTED here | PROPOSED | x | y |"), "D-1")
        self.assertNotEqual(bad.returncode, 0, bad.stderr)
        self.assertIn("V-SPC-003", bad.codes, bad.stderr)
        good = self._wording_probe(self._rows("| D-2 | t | ACCEPTED | x | y |"), "D-2")
        self.assertAllow(good, not_codes=("V-SPC-001", "V-SPC-003"))


if __name__ == "__main__":
    unittest.main()
