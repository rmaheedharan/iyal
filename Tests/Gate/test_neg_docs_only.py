"""Docs-only PRs skip the macOS build/test job (owner decision CI-DOCS-SKIP-001, task CI-RUNNER-01, Aravind).

# covers: ENG-BOOT-004
# covers: ENG-BOOT-006

`quality-gate pr --docs-only` accepts no xcresult only when the gate itself finds that every path changed in
base..HEAD is on the strict allow-list in tooling/spec/docs_only.py. Anything else fails closed (V-GATE-010, exit 16).
Without --docs-only nothing changes: a missing xcresult is still V-GATE-009. The macOS profile is reached on any OS
with the same sitecustomize shim as test_neg_xcresult.py.
"""
import os
import sys
import unittest

from gate_harness import GATE_ROOT, default_tests_toml
from test_neg_xcresult import DROP, XcCase, mac_entry, sample

sys.path.insert(0, str(GATE_ROOT / "tooling" / "spec"))
import docs_only  # noqa: E402
import static_checks  # noqa: E402

CHOICE = "${{ needs.changes.outputs.docs_only == 'true' && 'ubuntu-24.04' || 'macos-26' }}"


def lint_runs_on(value):
    wf = ("name: ci\non:\n  pull_request:\npermissions:\n  contents: read\njobs:\n  build:\n"
          f"    runs-on: {value}\n    steps:\n      - run: echo ok\n")
    return [c for c, _, _ in static_checks.workflow_lint(GATE_ROOT, read=lambda _p: wf.encode(), paths=["w.yml"])
            if c == "S-WF-011"]

MAC = "${{ fromJSON(needs.changes.outputs.mac_runner || '\"macos-26\"') }}"


class TestRunsOnMacLint(unittest.TestCase):
    """CI-SELFHOSTED-001: one runs-on form may come from a shell step; its fallback must be a hosted label."""

    def test_mac_form_is_clean(self):
        self.assertEqual(lint_runs_on(MAC), [])

    def test_other_forms_are_refused(self):
        for v in (MAC.replace("macos-26", "self-hosted"), MAC.replace("macos-26", "iyal-mac"),
                  MAC.replace("mac_runner", "other"), MAC.replace("needs.changes", "needs.build"),
                  MAC.replace(" || ", " && "), MAC.replace("mac_runner ||", "mac_runner || 'self-hosted' ||"),
                  "${{ fromJSON(github.event.pull_request.title) }}", "${{ vars.RUNNER }}"):
            with self.subTest(value=v):
                self.assertEqual(lint_runs_on(v), ["S-WF-011"])


class TestRunsOnChoiceLint(unittest.TestCase):
    """S-WF-011 accepts exactly one runs-on expression form, and only with two GitHub-hosted labels."""

    def test_choice_between_hosted_labels_is_clean(self):
        self.assertEqual(lint_runs_on(CHOICE), [])

    def test_other_expressions_are_refused(self):
        for v in (CHOICE.replace("'macos-26'", "'self-hosted'"), CHOICE.replace("'ubuntu-24.04'", "'my-mac'"),
                  "${{ matrix.os }}", "${{ github.event.pull_request.title }}", '"' + CHOICE + '"',
                  CHOICE.replace("needs.changes.outputs.docs_only", "github.head_ref"),
                  CHOICE.replace(" }}", " || 'self-hosted' }}"), CHOICE.replace("== 'true'", "!= 'x' || true"),
                  "${{ fromJSON(needs.changes.outputs.docs_only) }}"):
            with self.subTest(value=v):
                self.assertEqual(lint_runs_on(v), ["S-WF-011"])

    def test_real_quality_workflow_passes_the_lint(self):
        found = static_checks.workflow_lint(GATE_ROOT, paths=[".github/workflows/quality.yml"])
        self.assertEqual(found, [])


class TestDocsOnlyAllowList(unittest.TestCase):
    def test_allowed_paths(self):
        for p in ("README.md", "CLAUDE.md", "project/TEAM_BOARD.md", "implementation/audit/X.md",
                  "product/a/b/c.md", "ux/contracts/U.md", "design-system/DESIGN_SYSTEM.md", "spec/decisions.toml"):
            with self.subTest(path=p):
                self.assertTrue(docs_only.path_allowed(p))

    def test_refused_paths(self):
        for p in ("Apps/macOS/IYAL/App.swift", "Apps/macOS/IYAL.xcodeproj/project.pbxproj", "Apps/README.md",
                  ".github/workflows/quality.yml", ".github/NOTES.md", ".githooks/pre-commit", "scripts/x.md",
                  "tooling/spec/gate.py", "tooling/spec/README.md", "spec/tests.toml", "spec/schema/x.json",
                  "spec/README.md", "Tests/Gate/test_x.py", "Tests/Fixtures/Spec/a.md", "Spikes/SPK-MD/a.md",
                  "Packages/Core/README.md", "project/x.txt", "project/x.MD", "Project/x.md", "PROJECT/x.md",
                  "project/.hidden/x.md", "project/../Apps/x.md", "project//x.md", "project\\x.md", ".x.md",
                  "spec/Decisions.toml", "spec/decisions.toml.md", "", "md", "project/"):
            with self.subTest(path=p):
                self.assertFalse(docs_only.path_allowed(p))

    def test_modes_and_empty_diff(self):
        self.assertEqual(docs_only.offending([]), ["<empty diff>"])
        self.assertEqual(docs_only.offending([("100644", "100644", "project/a.md")]), [])
        self.assertEqual(docs_only.offending([("000000", "100644", "project/a.md")]), [])
        self.assertEqual(docs_only.offending([("100644", "000000", "project/a.md")]), [])
        self.assertEqual(docs_only.offending([("000000", "120000", "project/a.md")]), ["project/a.md"])
        self.assertEqual(docs_only.offending([("100644", "160000", "project/a.md")]), ["project/a.md"])

    def test_raw_parser_fails_closed(self):
        z = "0" * 40
        good = f":100644 100644 {z} {z} M\0project/a.md\0".encode()
        self.assertEqual(docs_only.parse_raw_z(good), [("100644", "100644", "project/a.md")])
        for bad in (b"garbage\0", f":100644 100644 {z} {z} R100\0a.md\0b.md\0".encode(),
                    f":100644 100644 {z} {z} M\0".encode(), f":100644 {z} M\0a.md\0".encode(),
                    f":100644 100644 {z} {z} M\0".encode() + b"\xff.md\0"):
            with self.subTest(raw=bad):
                self.assertIsNone(docs_only.parse_raw_z(bad))


class DocsCase(XcCase):
    def setup_docs(self, change, tests_toml=None, swift=False):
        """A sandbox at base, then one commit made by change(sb). Returns sb, xc, shim, base."""
        sb, xc, shim = self.setup_xc(sample(), tests_toml=tests_toml, swift=swift)
        base = sb.git("rev-parse", "HEAD").strip()
        change(sb)
        sb.commit_all("change")
        return sb, xc, shim, base

    def pr_docs(self, sb, shim, base, extra=(), env=None, drop=DROP):
        e = {"PYTHONPATH": shim}
        e.update(env or {})
        return sb.run(["pr", "--base", base, "--docs-only", *extra], env=e, drop=drop)


def doc_change(sb):
    sb.write("project/NOTE.md", "# Note\n\nPlain docs.\n")
    sb.write("README-TOP.md", "# Top\n")


class TestDocsOnlyGate(DocsCase):
    def test_docs_only_pr_is_allowed_with_not_needed_results(self):
        sb, xc, shim, base = self.setup_docs(doc_change)
        p = self.pr_docs(sb, shim, base)
        self.assertAllow(p, not_codes=("V-GATE-008", "V-GATE-009", "V-GATE-010"))
        self.assertEqual(p.report["decision"], "ALLOW")
        st = {r["id"]: r["status"] for r in p.report["results"]}
        self.assertEqual(st.get("docs-only"), "PASS")
        self.assertEqual(st.get("xcodebuild-test"), "NOT_NEEDED")

    def test_macos_hosted_entries_are_not_needed_not_skipped(self):
        toml = default_tests_toml(mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier"]))
        sb, xc, shim, base = self.setup_docs(doc_change, tests_toml=toml, swift=True)
        p = self.pr_docs(sb, shim, base)
        self.assertAllow(p, not_codes=("V-SKP-001", "V-GATE-010"))
        self.assertEqual([r["status"] for r in p.report["results"] if r["id"] == "T-MAC-1"], ["NOT_NEEDED"])

    def test_decision_record_change_is_docs_only(self):
        def change(sb):
            with open(sb.repo / "spec/decisions.toml", "a", encoding="utf-8") as f:
                f.write("\n# note\n")
        sb, xc, shim, base = self.setup_docs(change)
        p = self.pr_docs(sb, shim, base)
        self.assertNoCode(p, "V-GATE-010")
        self.assertEqual([r["status"] for r in p.report["results"] if r["id"] == "docs-only"], ["PASS"])

    def test_swift_change_is_refused(self):
        sb, xc, shim, base = self.setup_docs(lambda sb: sb.write("Apps/macOS/IYAL/New.swift", "let x = 1\n"))
        p = self.pr_docs(sb, shim, base)
        self.assertBlock(p, 16, "V-GATE-010")
        self.assertIn("Apps/macOS/IYAL/New.swift", p.stderr)

    def test_docs_plus_one_code_file_is_refused(self):
        def change(sb):
            doc_change(sb)
            sb.write("tooling/spec/extra.py", "X = 1\n")
        sb, xc, shim, base = self.setup_docs(change)
        self.assertBlock(self.pr_docs(sb, shim, base), 16, "V-GATE-010")

    def test_md_in_test_fixtures_or_workflows_is_refused(self):
        for path in ("Tests/Fixtures/Spec/x.md", ".github/workflows/notes.md", "Apps/macOS/README.md"):
            with self.subTest(path=path):
                sb, xc, shim, base = self.setup_docs(lambda sb, p=path: sb.write(p, "# x\n"))
                self.assertBlock(self.pr_docs(sb, shim, base), 16, "V-GATE-010")

    def test_symlink_named_md_is_refused(self):
        def change(sb):
            (sb.repo / "project").mkdir(exist_ok=True)
            os.symlink("../Apps", sb.repo / "project" / "link.md")
        sb, xc, shim, base = self.setup_docs(change)
        self.assertBlock(self.pr_docs(sb, shim, base), 16, "V-GATE-010")

    def test_empty_diff_is_refused(self):
        sb, xc, shim = self.setup_xc(sample())
        self.assertBlock(self.pr_docs(sb, shim, "HEAD"), 16, "V-GATE-010")

    def test_linux_profile_docs_only_needs_no_mac(self):
        """CI runs a docs-only gate on Linux: macOS work is NOT_NEEDED, nothing is deferred."""
        toml = default_tests_toml(mac_entry("T-MAC-1", ["AC-DOC-002"], ["IYALTests.testBundleIdentifier"]))
        sb, xc, shim, base = self.setup_docs(doc_change, tests_toml=toml, swift=True)
        p = self.pr_docs(sb, shim, base, env={"IYAL_GATE_FORCE_PROFILE": "linux-portable"}, drop=())
        self.assertAllow(p, not_codes=("V-GATE-008", "V-GATE-010", "V-SKP-001"))
        self.assertEqual(p.report["decision"], "ALLOW")
        self.assertFalse(p.report["deferred"])
        st = {r["id"]: r["status"] for r in p.report["results"]}
        for rid in ("xcodebuild-build", "macos-static-analysis", "xcodebuild-test", "xcuitest", "T-MAC-1"):
            self.assertEqual(st.get(rid), "NOT_NEEDED", rid)

    def test_linux_profile_code_change_is_refused(self):
        sb, xc, shim, base = self.setup_docs(lambda sb: sb.write("Apps/macOS/IYAL/New.swift", "let x = 1\n"))
        p = self.pr_docs(sb, shim, base, env={"IYAL_GATE_FORCE_PROFILE": "linux-portable"}, drop=())
        self.assertBlock(p, 16, "V-GATE-010")

    def test_linux_profile_without_flag_still_defers_and_blocks(self):
        sb, xc, shim, base = self.setup_docs(doc_change)
        p = sb.run(["pr", "--base", base], env={"PYTHONPATH": shim})
        self.assertBlock(p, 16, "V-GATE-008")
        self.assertNotIn("NOT_NEEDED", [r["status"] for r in p.report["results"]])

    def test_without_flag_missing_xcresult_still_blocks(self):
        sb, xc, shim, base = self.setup_docs(doc_change)
        p = sb.run(["pr", "--base", base], env={"PYTHONPATH": shim}, drop=DROP)
        self.assertBlock(p, 16, "V-GATE-009")
        self.assertNotIn("NOT_NEEDED", [r["status"] for r in p.report["results"]])

    def test_flag_with_xcresult_or_other_mode_is_usage_error(self):
        sb, xc, shim, base = self.setup_docs(doc_change)
        self.assertEqual(self.pr_docs(sb, shim, base, extra=("--xcresult", str(xc))).returncode, 2)
        p = sb.run(["push", "--base", base, "--docs-only"], env={"PYTHONPATH": shim}, drop=DROP)
        self.assertEqual(p.returncode, 2)


if __name__ == "__main__":
    unittest.main()
