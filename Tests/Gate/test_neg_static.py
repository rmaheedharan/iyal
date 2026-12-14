"""Black-box negative tests for the never-deferrable static checks (B3, R2, R4, B5, G-8, G-11).

One positive and one negative case per rule: S-SEC-001..004, S-WF-001..014, S-PP-001/002,
S-HOOK-001, S-OUT-001. Fake secrets are built at runtime (R4). Contract: M0-09F-GATE-FIX-PLAN.md.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
# covers: ENG-BOOT-008
"""
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

from gate_harness import (GateCase, PARITY, full_path_only, parity, scrubbed_env, MARK, default_tests_toml, test_entry, codeowners_text, fake_aws_key, fake_github_token)

TAMIL = "ஆவணம்"  # "document"
TAMIL_KEY = "திறவுகோல்"  # "key"
PIN = "a" * 40
DIGEST = "b" * 64


def refs(p, code):
    return [f["ref"] for f in (p.report or {}).get("findings", []) if f["code"] == code]


def wf(on="pull_request:\n", perms="permissions:\n  contents: read\n",
       conc="concurrency:\n  group: ci-${{ github.ref }}\n  cancel-in-progress: ${{ github.event_name == 'pull_request' }}\n",
       top="", job_head="    runs-on: ubuntu-latest\n    permissions:\n      contents: read\n",
       steps=None, extra_jobs=""):
    if steps is None:
        steps = (f"      - uses: actions/checkout@{PIN}\n        with:\n          persist-credentials: false\n"
                 "      - run: echo hello\n")
    return (f"name: ci\non:\n  {on.replace(chr(10), chr(10) + '  ').rstrip()}\n{perms}{top}{conc}jobs:\n  build:\n"
            f"{job_head}    steps:\n{steps}{extra_jobs}")


WF_BASE = wf()
WF_PATH = ".github/workflows/ci.yml"

# (code, bad workflow, good variant or None)
WF_CASES = [
    ("S-WF-001", wf(on="pull_request_target:\n"), None),
    ("S-WF-002", wf(perms=""), None),
    ("S-WF-002", wf(perms="permissions: write-all\n"), None),
    ("S-WF-003", wf(steps=wf().split("steps:\n")[1] + "      - run: echo hi\n        env:\n          T: ${{ secrets.FOO }}\n"), None),
    ("S-WF-004", wf(steps="      - uses: actions/checkout@v4\n        with:\n          persist-credentials: false\n"), None),
    ("S-WF-005", wf(steps=f"      - uses: actions/checkout@{PIN}\n"), None),
    ("S-WF-006", wf(steps=wf().split("steps:\n")[1] +
                    f"      - uses: actions/upload-artifact@{PIN}\n        with:\n          name: a\n          path: b\n"
                    "          if-no-files-found: warn\n"),
     wf(steps=wf().split("steps:\n")[1] +
        f"      - uses: actions/upload-artifact@{PIN}\n        with:\n          name: a\n          path: b\n"
        "          if-no-files-found: error\n")),
    ("S-WF-007", wf(extra_jobs="  call:\n    uses: ./.github/workflows/other.yml\n    secrets: inherit\n"), None),
    ("S-WF-008", wf(job_head="    runs-on: ubuntu-latest\n    permissions:\n      contents: write\n"), None),
    ("S-WF-008", wf(job_head="    runs-on: ubuntu-latest\n    permissions:\n      id-token: write\n"), None),
    ("S-WF-009", wf(on="workflow_run:\n  workflows: [x]\n"), None),
    ("S-WF-009", wf(on="issue_comment:\n"), None),
    ("S-WF-009", wf(on="pull_request_review:\n"), None),
    ("S-WF-010", wf(steps=wf().split("steps:\n")[1] + "      - run: echo ${{ github.event.pull_request.title }}\n"),
     wf(steps=wf().split("steps:\n")[1] + "      - run: echo \"$TITLE\"\n        env:\n          TITLE: x\n")),
    ("S-WF-010", wf(steps=wf().split("steps:\n")[1] + "      - run: echo ${{ github.head_ref }}\n"), None),
    ("S-WF-010", wf(steps=wf().split("steps:\n")[1] + "      - run: echo ${{ inputs.name }}\n"), None),
    ("S-WF-011", wf(job_head="    runs-on: self-hosted\n    permissions:\n      contents: read\n"), None),
    ("S-WF-012", wf(steps=wf().split("steps:\n")[1] + "      - uses: docker://alpine:3.19\n"),
     wf(steps=wf().split("steps:\n")[1] + f"      - uses: docker://alpine@sha256:{DIGEST}\n")),
    ("S-WF-013", wf(top="env:\n  ACTIONS_ALLOW_UNSECURE_COMMANDS: true\n"), None),
    ("S-WF-014", wf(conc="concurrency:\n  group: ci\n  cancel-in-progress: true\n"), None),
]


def _workflow_lint(repo):
    import sys
    from gate_harness import GATE_ROOT
    tooling = str(GATE_ROOT / "tooling" / "spec")
    if tooling not in sys.path:
        sys.path.insert(0, tooling)
    import static_checks
    return static_checks.workflow_lint(repo)


def write_wf(sb, text, name="ci.yml"):
    sb.write(f".github/workflows/{name}", text)


class TestSEC001Content(GateCase):
    def test_clean_repo_static_allows(self):
        p = self.sandbox().run(["static"])
        self.assertAllow(p, not_codes=("S-SEC-001", "S-SEC-002", "S-SEC-003", "S-SEC-004"))

    def test_secret_in_tracked_file_blocks_static(self):
        sb = self.sandbox(commit=False)
        sb.write("notes.txt", "token " + fake_github_token() + "\n")
        sb.commit_all()
        p = sb.run(["static"])
        self.assertBlock(p, 11, "S-SEC-001")
        self.assertNotIn(fake_github_token(), p.all_text)  # the finding never prints the secret
        self.assertNotIn(fake_github_token(), str(p.report))

    def test_staged_secret_blocks_commit_mode(self):
        sb = self.sandbox()
        sb.write("notes.txt", "k=" + fake_aws_key() + "\n")
        sb.stage("notes.txt")
        self.assertBlock(sb.run(["commit"]), 11, "S-SEC-001")

    def test_unstaged_secret_is_not_in_commit_scope(self):
        sb = self.sandbox()
        sb.write("notes.txt", "clean\n")
        sb.stage("notes.txt")
        sb.write("notes.txt", "k=" + fake_aws_key() + "\n")  # working copy only
        self.assertAllow(sb.run(["commit"]), not_codes=("S-SEC-001",))

    def test_tamil_named_file_clean_is_allowed(self):
        sb = self.sandbox(commit=False)
        sb.write(f"docs/{TAMIL}.md", "# ஆவணம்\n")
        sb.commit_all()
        self.assertAllow(sb.run(["static"]))

    def test_tamil_named_file_with_secret_is_found_with_real_path(self):
        sb = self.sandbox(commit=False)
        sb.write(f"docs/{TAMIL}.md", "x " + fake_github_token() + "\n")
        sb.commit_all()
        p = sb.run(["static"])
        self.assertBlock(p, 11, "S-SEC-001")
        self.assertIn(f"docs/{TAMIL}.md", refs(p, "S-SEC-001"))

    def test_tamil_named_staged_file_with_secret_blocks_commit(self):
        sb = self.sandbox()
        sb.write(f"docs/{TAMIL}.md", "x " + fake_github_token() + "\n")
        sb.stage("docs")
        p = sb.run(["commit"])
        self.assertBlock(p, 11, "S-SEC-001")
        self.assertIn(f"docs/{TAMIL}.md", refs(p, "S-SEC-001"))


class TestSEC002History(GateCase):
    def _history(self, with_secret):
        sb = self.sandbox()
        base = sb.git("rev-parse", "HEAD").strip()
        sb.write("leak.txt", ("token " + fake_github_token() + "\n") if with_secret else "harmless\n")
        sb.commit_all("add")
        (sb.repo / "leak.txt").unlink()
        sb.commit_all("remove")
        return sb, base

    def test_history_without_secret_is_allowed(self):
        sb, base = self._history(False)
        self.assertAllow(sb.run(["static", "--base", base]), not_codes=("S-SEC-002",))

    def test_secret_added_then_removed_is_found_by_static_base(self):
        sb, base = self._history(True)
        p = sb.run(["static", "--base", base])
        self.assertBlock(p, 11, "S-SEC-002")
        self.assertNoCode(p, "S-SEC-001")  # the working tree itself is clean
        self.assertNotIn(fake_github_token(), p.all_text)

    def test_secret_added_then_removed_is_found_by_pr_mode(self):
        sb, base = self._history(True)
        p = sb.run(["pr", "--base", base])
        self.assertIn("S-SEC-002", p.codes, p.stderr)
        self.assertNotEqual(p.returncode, 0)

    def test_secret_before_base_is_out_of_range(self):
        sb = self.sandbox(commit=False)
        sb.write("leak.txt", fake_github_token() + "\n")
        sb.commit_all("leak")
        (sb.repo / "leak.txt").unlink()
        base = sb.commit_all("removed")
        sb.write("ok.txt", "fine\n")
        sb.commit_all("later")
        self.assertAllow(sb.run(["static", "--base", base]), not_codes=("S-SEC-002",))

    def test_tamil_path_secret_in_history(self):
        sb = self.sandbox()
        base = sb.git("rev-parse", "HEAD").strip()
        sb.write(f"{TAMIL}.txt", fake_aws_key() + "\n")
        sb.commit_all("add")
        (sb.repo / f"{TAMIL}.txt").unlink()
        sb.commit_all("remove")
        self.assertBlock(sb.run(["static", "--base", base]), 11, "S-SEC-002")


class TestSEC003FileNames(GateCase):
    BAD = ["cert.p12", "cert.pfx", "AuthKey_X.p8", "app.mobileprovision", "server.pem", "server.key", "id_rsa",
           "id_ed25519", ".env", ".env.local", ".netrc", ".git-credentials",
           f"{TAMIL_KEY}.pem", f"{TAMIL}/server.key"]
    GOOD = ["keyboard.txt", "environment.md", "monkey.md", "pem.txt", "notes.env.md", "idea.md",
            "id_rsa.pub", "id_ed25519.pub"]  # public keys are not secrets (owner ruling)

    def test_neutral_file_names_are_allowed(self):
        sb = self.sandbox(commit=False)
        for n in self.GOOD:
            sb.write(n, "plain text\n")
        sb.commit_all()
        self.assertAllow(sb.run(["static"]), not_codes=("S-SEC-003",))

    def test_secret_type_file_names_block(self):
        sb = self.sandbox(commit=False)
        for n in self.BAD:
            sb.write(n, "placeholder, not a secret\n")
        sb.commit_all()
        p = sb.run(["static"])
        self.assertBlock(p, 11, "S-SEC-003")
        got = refs(p, "S-SEC-003")
        for n in self.BAD:
            self.assertTrue(any(n in r for r in got), f"{n} not reported; refs={got}")

    def test_staged_key_file_blocks_commit(self):
        sb = self.sandbox()
        sb.write("server.key", "placeholder\n")
        sb.stage("server.key")
        self.assertBlock(sb.run(["commit"]), 11, "S-SEC-003")


class TestExportIgnoreCannotHideFiles(GateCase):
    BAD_PY = "def broken(:\n    pass\n"

    def test_staged_syntax_error_marked_export_ignore_still_blocks(self):
        sb = self.sandbox()
        sb.write(".gitattributes", "hidden.py export-ignore\n")
        sb.write("hidden.py", self.BAD_PY)
        sb.stage(".gitattributes", "hidden.py")
        self.assertBlock(sb.run(["commit"]), 11, "S-SYN-001")

    def test_staged_secret_marked_export_ignore_still_blocks(self):
        sb = self.sandbox()
        sb.write(".gitattributes", "hidden.txt export-ignore\n")
        sb.write("hidden.txt", "k " + fake_aws_key() + "\n")
        sb.stage(".gitattributes", "hidden.txt")
        self.assertBlock(sb.run(["commit"]), 11, "S-SEC-001")

    def test_control_valid_python_marked_export_ignore_is_fine(self):
        sb = self.sandbox()
        sb.write(".gitattributes", "hidden.py export-ignore\n")
        sb.write("hidden.py", "def fine():\n    return 1\n")
        sb.stage(".gitattributes", "hidden.py")
        self.assertAllow(sb.run(["commit"]), not_codes=("S-SYN-001",))


class TestSEC004Size(GateCase):
    def test_file_under_limit_is_scanned_and_allowed(self):
        sb = self.sandbox(commit=False)
        sb.write("big.txt", "line of text\n" * 100_000)  # about 1.3 MB
        sb.commit_all()
        self.assertAllow(sb.run(["static"]), not_codes=("S-SEC-004",))

    def test_file_over_2mb_is_a_failure_not_a_skip(self):
        sb = self.sandbox(commit=False)
        sb.write("big.txt", "line of text\n" * 170_000)  # about 2.2 MB
        sb.commit_all()
        self.assertBlock(sb.run(["static"]), 11, "S-SEC-004")

    def test_staged_file_over_2mb_blocks_commit(self):
        sb = self.sandbox()
        sb.write("big.txt", "line of text\n" * 170_000)
        sb.stage("big.txt")
        self.assertBlock(sb.run(["commit"]), 11, "S-SEC-004")


class TestWorkflowRules(GateCase):
    def test_baseline_workflow_has_no_workflow_findings(self):
        sb = self.sandbox(commit=False)
        write_wf(sb, WF_BASE)
        sb.commit_all()
        p = sb.run(["static"])
        self.assertAllow(p)
        self.assertEqual([c for c in p.codes if c.startswith("S-WF")], [])

    def test_each_bad_workflow_is_flagged_and_good_variant_is_not(self):
        for i, (code, bad, good) in enumerate(WF_CASES):
            with self.subTest(code=code, case=i):
                sb = self.sandbox(commit=False)
                write_wf(sb, bad)
                sb.commit_all()
                if i == 0 or full_path_only() or parity():
                    # the full gate path: exit 11 and the code on stderr (always for case 0; for every case when
                    # IYAL_GATE_TEST_FULL_PATH=1 or IYAL_GATE_TEST_PARITY=1)
                    p = sb.run(["static"])
                    self.assertBlock(p, 11, code)
                    if parity():
                        PARITY["compared"] += 1
                if i != 0 and not full_path_only():
                    # GATE-OD-003: the same lint the static stage calls (stage_static -> workflow_lint(repo)), called
                    # directly. Any lint finding makes the static stage exit 11 (bad |= bool(wf)); the full path for
                    # a blocked workflow stays covered by case 0 here and by test_commit_mode_lints_staged_workflow.
                    self.assertIn(code, {c for c, _ref, _msg in _workflow_lint(sb.repo)})
                if good:
                    sb2 = self.sandbox(commit=False)
                    write_wf(sb2, good)
                    sb2.commit_all()
                    p2 = sb2.run(["static"])
                    self.assertNoCode(p2, code)
                    self.assertEqual(p2.returncode, 0, p2.stderr)

    def test_commit_mode_lints_staged_workflow_not_working_copy(self):
        sb = self.sandbox(commit=False)
        write_wf(sb, WF_BASE)
        sb.commit_all()
        write_wf(sb, wf(job_head="    runs-on: self-hosted\n    permissions:\n      contents: read\n"))
        sb.stage(".github")
        write_wf(sb, WF_BASE)  # working copy fixed, index still bad
        self.assertBlock(sb.run(["commit"]), 11, "S-WF-011")

    def test_commit_mode_ignores_bad_unstaged_workflow(self):
        sb = self.sandbox(commit=False)
        write_wf(sb, WF_BASE)
        sb.commit_all()
        write_wf(sb, wf(job_head="    runs-on: self-hosted\n    permissions:\n      contents: read\n"))
        self.assertAllow(sb.run(["commit"]), not_codes=("S-WF-011",))

    def test_workflow_with_tamil_file_name_is_linted(self):
        sb = self.sandbox(commit=False)
        write_wf(sb, wf(on="pull_request_target:\n"), name=f"{TAMIL}.yml")
        sb.commit_all()
        self.assertBlock(sb.run(["static"]), 11, "S-WF-001")


def rel_wf(on="push:\n  branches:\n    - main\nworkflow_dispatch:\n", top_perms="permissions:\n  contents: read\n",
           guard="    if: ${{ github.ref == 'refs/heads/main' && needs.plan.outputs.release == 'true' }}\n",
           perms="      contents: write\n", steps="      - run: gh release view x\n", extra_jobs=""):
    """Release workflow shaped like .github/workflows/release.yml (RELEASE-001, S-WF-008-REL)."""
    return (f"name: release\non:\n  {on.replace(chr(10), chr(10) + '  ').rstrip()}\n{top_perms}jobs:\n"
            f"  plan:\n    runs-on: ubuntu-latest\n    permissions:\n      contents: read\n    steps:\n"
            f"      - run: echo plan\n"
            f"  publish:\n    needs: plan\n{guard}    runs-on: ubuntu-latest\n    permissions:\n{perms}"
            f"    steps:\n{steps}{extra_jobs}")


REL_CHECKOUT = f"      - uses: actions/checkout@{PIN}\n        with:\n          persist-credentials: false\n"
# (case name, workflow text, file name): every one must stay an S-WF-008 finding.
REL_BAD = [
    ("other_file_name", rel_wf(), "ci.yml"),
    ("pull_request_trigger", rel_wf(on="push:\n  branches:\n    - main\npull_request:\n"), "release.yml"),
    ("schedule_trigger", rel_wf(on="push:\nschedule:\n  - cron: '0 0 * * *'\n"), "release.yml"),
    ("no_main_guard", rel_wf(guard=""), "release.yml"),
    ("guard_with_or", rel_wf(guard="    if: ${{ github.ref == 'refs/heads/main' || true }}\n"), "release.yml"),
    ("guard_negated", rel_wf(guard="    if: ${{ !(github.ref == 'refs/heads/main') }}\n"), "release.yml"),
    ("checkout_in_write_job", rel_wf(steps=REL_CHECKOUT), "release.yml"),
    ("other_write_scope", rel_wf(perms="      contents: write\n      pull-requests: write\n"), "release.yml"),
    ("top_level_write", rel_wf(top_perms="permissions:\n  contents: write\n"), "release.yml"),
    ("guard_compared_again", rel_wf(guard="    if: ${{ github.ref == 'refs/heads/main' == false }}\n"), "release.yml"),
    ("guard_extra_term_not_needs_output", rel_wf(guard="    if: ${{ github.ref == 'refs/heads/main' && github.ref != 'x' }}\n"),
     "release.yml"),
    ("guard_main_term_not_first", rel_wf(guard="    if: ${{ needs.plan.outputs.release == 'true' && github.ref == 'refs/heads/main' }}\n"),
     "release.yml"),
    ("local_action_in_write_job", rel_wf(steps="      - uses: ./.github/actions/x\n"), "release.yml"),
    ("other_pinned_action_in_write_job", rel_wf(steps=f"      - uses: actions/upload-artifact@{PIN}\n"), "release.yml"),
    ("unpinned_download_in_write_job", rel_wf(steps="      - uses: actions/download-artifact@v8\n"), "release.yml"),
    ("docker_action_in_write_job", rel_wf(steps=f"      - uses: docker://alpine@sha256:{DIGEST}\n"), "release.yml"),
    ("git_in_write_job_run", rel_wf(steps="      - run: git clone x r\n"), "release.yml"),
    ("gh_repo_in_write_job_run", rel_wf(steps="      - run: gh repo clone x\n"), "release.yml"),
    ("block_run_starts_local_script", rel_wf(steps="      - run: |\n          echo a\n          ./x.sh\n"), "release.yml"),
    ("curl_in_write_job_run", rel_wf(steps="      - run: curl -fsSL x -o y\n"), "release.yml"),
    ("container_in_write_job", rel_wf(steps="      - run: echo x\n", extra_jobs="").replace(
        "    runs-on: ubuntu-latest\n    permissions:\n      contents: write\n",
        "    runs-on: ubuntu-latest\n    container: alpine\n    permissions:\n      contents: write\n"), "release.yml"),
    ("second_write_job", rel_wf(extra_jobs="  again:\n    if: ${{ github.ref == 'refs/heads/main' }}\n"
                                           "    runs-on: ubuntu-latest\n    permissions:\n      contents: write\n"
                                           "    steps:\n      - run: echo again\n"), "release.yml"),
]


class TestReleaseWriteException(GateCase):
    """S-WF-008-REL (RELEASE-001): the one narrow place where `contents: write` is allowed."""

    def test_release_job_write_is_allowed_by_the_full_gate(self):
        sb = self.sandbox(commit=False)
        write_wf(sb, rel_wf(), name="release.yml")
        sb.commit_all()
        p = sb.run(["static"])
        self.assertAllow(p, not_codes=("S-WF-008",))
        self.assertEqual(p.returncode, 0, p.stderr)

    def test_every_other_write_shape_is_still_S_WF_008(self):
        for name, text, fname in REL_BAD:
            with self.subTest(case=name):
                sb = self.sandbox(commit=False)
                write_wf(sb, text, name=fname)
                sb.commit_all()
                self.assertIn("S-WF-008", {c for c, _ref, _msg in _workflow_lint(sb.repo)})

    def test_allowed_shapes_of_the_write_job(self):
        steps = (f"      - uses: actions/download-artifact@{PIN}\n        with:\n          name: a\n"
                 "      - run: |\n          shasum -a 256 -c \"$F/a.zip.sha256\"\n"
                 "          gh api \"repos/${GH_REPO}/git/ref/tags/v1\"\n          gh release create v1 \"$F/a.zip\"\n")
        for guard in ("    if: github.ref == 'refs/heads/main'\n",
                      "    if: ${{ github.ref == 'refs/heads/main' }}\n",
                      "    if: ${{ github.ref == 'refs/heads/main' && needs.plan.outputs.release == 'true' }}\n"):
            with self.subTest(guard=guard):
                sb = self.sandbox(commit=False)
                write_wf(sb, rel_wf(guard=guard, steps=steps), name="release.yml")
                sb.commit_all()
                self.assertEqual(_workflow_lint(sb.repo), [])

    def test_second_write_job_is_reported_once(self):
        sb = self.sandbox(commit=False)
        write_wf(sb, dict((n, t) for n, t, _f in REL_BAD)["second_write_job"], name="release.yml")
        sb.commit_all()
        self.assertEqual([c for c, _r, _m in _workflow_lint(sb.repo)].count("S-WF-008"), 1)

    def test_repository_release_workflow_has_no_findings(self):
        from gate_harness import GATE_ROOT
        rel = GATE_ROOT / ".github" / "workflows" / "release.yml"
        self.assertTrue(rel.is_file())
        self.assertEqual(_workflow_lint(GATE_ROOT), [])


class TestProtectedPaths(GateCase):
    def assertPrBlocksOn(self, p, code):
        """Contract table says exit 11. On linux pr mode also has V-GATE-008 (exit 16); the precedence between
        the two is not stated (see report). Accept 11 or 16, but the code and a BLOCK are mandatory."""
        self.assertIn(p.returncode, (11, 16), p.stderr)
        self.assertIn(code, p.codes, p.stderr)
        self.assertEqual(p.report["decision"], "BLOCK")
        self.assertTrue(any(f["code"] == code and f["status"] == "FAIL" for f in p.report["findings"]))

    def test_S_PP_001_reports_protected_change(self):
        sb = self.sandbox(commit=False)
        sb.write("CLAUDE.md", "rules\n")
        sb.write("Tests/Gate/test_other_note.txt", "n\n")
        sb.write("README.md", "hello\n")
        sb.commit_all()
        sb.write("CLAUDE.md", "rules changed\n")
        sb.write("Tests/Gate/test_other_note.txt", "n2\n")
        sb.write(".gitignore", "x\n")
        p = sb.run(["static", "--base", "HEAD"])
        pp = [r for r in p.report["results"] if r["id"].startswith("S-PP")]
        self.assertTrue(pp, "no S-PP result in the report")
        text = str(pp) + str(p.report["human_review"]) + str(p.report["findings"])
        for path in ("CLAUDE.md", "Tests/Gate/test_other_note.txt", ".gitignore"):
            self.assertIn(path, text)

    def test_S_PP_001_unprotected_change_is_not_reported(self):
        sb = self.sandbox(commit=False)
        sb.write("README.md", "hello\n")
        sb.commit_all()
        sb.write("README.md", "hello again\n")
        p = sb.run(["static", "--base", "HEAD"])
        text = str([r for r in p.report["results"] if r["id"].startswith("S-PP")]) + str(p.report["human_review"])
        self.assertNotIn("README.md", text)

    def test_S_PP_002_codeowners_covering_all_globs_is_allowed_in_pr_scope(self):
        p = self.sandbox().run(["pr", "--base", "HEAD"])
        self.assertNoCode(p, "S-PP-002")

    def test_S_PP_002_missing_codeowners_blocks_pr(self):
        sb = self.sandbox(codeowners=False)
        p = sb.run(["pr", "--base", "HEAD"])
        self.assertPrBlocksOn(p, "S-PP-002")

    def test_S_PP_002_codeowners_missing_a_glob_blocks_pr(self):
        sb = self.sandbox(codeowners=False, commit=False)
        sb.write(".github/CODEOWNERS", codeowners_text(skip=(".githooks/**",)))
        sb.commit_all()
        p = sb.run(["pr", "--base", "HEAD"])
        self.assertPrBlocksOn(p, "S-PP-002")
        self.assertTrue(any(".githooks" in f["message"] or ".githooks" in f["ref"]
                            for f in p.report["findings"] if f["code"] == "S-PP-002"))

    def _pr_with_codeowners(self, text):
        sb = self.sandbox(codeowners=False, commit=False)
        sb.write(".github/CODEOWNERS", text)
        sb.commit_all()
        return sb.run(["pr", "--base", "HEAD"])

    def test_S_PP_002_catch_all_rule_fails(self):
        self.assertPrBlocksOn(self._pr_with_codeowners(codeowners_text() + "* @rmaheedharan\n"), "S-PP-002")

    def test_S_PP_002_catch_all_only_fails(self):
        self.assertPrBlocksOn(self._pr_with_codeowners("* @rmaheedharan\n"), "S-PP-002")

    def test_S_PP_002_bot_owner_fails(self):
        self.assertPrBlocksOn(self._pr_with_codeowners(codeowners_text() + "/spec/ @mahee-agent\n"), "S-PP-002")

    def test_S_PP_002_non_human_owner_only_fails(self):
        self.assertPrBlocksOn(self._pr_with_codeowners(codeowners_text().replace("@rmaheedharan", "@mahee-agent")),
                              "S-PP-002")

    def test_S_PP_002_later_ownerless_line_removes_ownership(self):
        self.assertPrBlocksOn(self._pr_with_codeowners(codeowners_text() + "/spec/tests.toml\n"), "S-PP-002")

    def test_S_PP_002_human_owner_everywhere_has_no_finding(self):
        self.assertNoCode(self._pr_with_codeowners(codeowners_text()), "S-PP-002")

    def test_S_PP_002_missing_codeowners_is_non_blocking_in_commit_mode(self):
        p = self.sandbox(codeowners=False).run(["commit"])
        self.assertEqual(p.returncode, 0, p.stderr)
        hits = [f for f in p.report["findings"] if f["code"] == "S-PP-002"]
        self.assertTrue(hits, "commit mode must still report S-PP-002 as a finding")
        self.assertTrue(all(f["status"] == "WARN" for f in hits), hits)


class TestHook(GateCase):
    def test_S_HOOK_001_hook_installed_is_allowed(self):
        self.assertAllow(self.sandbox(hooks=True).run(["commit"]), not_codes=("S-HOOK-001",))

    def test_S_HOOK_001_hook_missing_blocks_commit_mode(self):
        p = self.sandbox(hooks=False).run(["commit"])
        self.assertBlock(p, 11, "S-HOOK-001")

    def test_S_HOOK_001_wrong_hooks_path_blocks(self):
        sb = self.sandbox(hooks=False)
        sb.git_raw("config", "core.hooksPath", "/dev/null")
        self.assertBlock(sb.run(["commit"]), 11, "S-HOOK-001")

    def test_S_HOOK_001_not_required_in_static_mode(self):
        self.assertAllow(self.sandbox(hooks=False).run(["static"]), not_codes=("S-HOOK-001",))


class TestBuildOutputs(GateCase):
    def test_S_OUT_001_clean_repo_allowed(self):
        self.assertAllow(self.sandbox().run(["static"]), not_codes=("S-OUT-001",))

    def test_S_OUT_001_tracked_build_outputs_block(self):
        sb = self.sandbox(commit=False)
        names = [".build/debug/x.o", "DerivedData/a/b.bin", "pkg/__pycache__/m.cpython-313.pyc", ".DS_Store",
                 f"{TAMIL}/.DS_Store", "App.xcodeproj/xcuserdata/u.xcuserdatad/x"]
        for n in names:
            sb.write(n, "x\n")
        sb.commit_all()
        p = sb.run(["static"])
        self.assertBlock(p, 11, "S-OUT-001")
        got = refs(p, "S-OUT-001")
        for n in names:
            self.assertTrue(any(n in r for r in got), f"{n} not reported; refs={got}")

    def test_S_OUT_001_gate_run_itself_creates_no_build_output(self):
        sb = self.sandbox()
        before = sb.porcelain()
        sb.run(["static"])
        self.assertEqual(before, sb.porcelain())
        self.assertEqual(before, "")


class TestPushMode(GateCase):
    def _hist(self, secret):
        sb = self.sandbox()
        base = sb.git("rev-parse", "HEAD").strip()
        sb.write("leak.txt", (fake_github_token() if secret else "fine") + "\n")
        sb.commit_all("add")
        (sb.repo / "leak.txt").unlink()
        sb.commit_all("remove")
        return sb, base

    def test_push_clean_history_allows(self):
        sb, base = self._hist(False)
        self.assertAllow(sb.run(["push", "--base", base, "--head", "HEAD"]), not_codes=("S-SEC-002",))

    def test_push_blocks_secret_added_then_removed(self):
        sb, base = self._hist(True)
        p = sb.run(["push", "--base", base, "--head", "HEAD"])
        self.assertBlock(p, 11, "S-SEC-002")
        self.assertNotIn(fake_github_token(), p.all_text)

    def test_push_requires_base(self):
        self.assertEqual(self.sandbox().run(["push"]).returncode, 2)

    def test_push_ignores_untracked_working_files(self):
        sb, base = self._hist(False)
        sb.write("untracked-note.txt", fake_github_token() + "\n")  # never committed
        self.assertAllow(sb.run(["push", "--base", base, "--head", "HEAD"]), not_codes=("S-SEC-001", "S-SEC-002"))

    def test_push_scans_only_the_given_head(self):
        sb, base = self._hist(True)
        first_bad = sb.git("rev-list", "--reverse", f"{base}..HEAD").split()[0]
        p = sb.run(["push", "--base", base, "--head", base])  # empty range: nothing is being pushed
        self.assertAllow(p, not_codes=("S-SEC-002",))
        self.assertBlock(sb.run(["push", "--base", base, "--head", first_bad]), 11, "S-SEC-002")


class TestShallowClone(GateCase):
    def _clone(self, sb, depth):
        dest = sb.tmp / ("clone%s" % depth)
        args = ["git", "clone", "-q"] + (["--depth", str(depth)] if depth else []) + ["file://" + str(sb.repo), str(dest)]
        env = scrubbed_env()
        env.update(HOME=str(sb.home), GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_SYSTEM="/dev/null")
        subprocess.run(args, env=env, check=True, capture_output=True, timeout=60)
        sb.repo = dest
        return sb

    def _sb(self):
        sb = self.sandbox()
        sb.write("a.txt", "one\n")
        sb.commit_all("two")
        sb.write("a.txt", "two\n")
        sb.commit_all("three")
        return sb

    def test_full_clone_history_scan_works(self):
        sb = self._clone(self._sb(), 0)
        self.assertAllow(sb.run(["static", "--base", "HEAD~2"]))

    def test_shallow_clone_history_scan_fails_closed_with_16(self):
        sb = self._clone(self._sb(), 1)
        p = sb.run(["static", "--base", "HEAD"])
        self.assertEqual(p.returncode, 16, p.stderr)
        self.assertIn("V-GATE-000", p.stderr)

    def test_shallow_clone_pr_and_push_also_fail_with_16(self):
        sb = self._clone(self._sb(), 1)
        for args in (["pr", "--base", "HEAD"], ["push", "--base", "HEAD"]):
            with self.subTest(args=args):
                self.assertEqual(sb.run(args).returncode, 16)


class TestWorkflowUnreadable(GateCase):
    def test_readable_workflow_has_no_S_WF_000(self):
        sb = self.sandbox(commit=False)
        write_wf(sb, WF_BASE)
        sb.commit_all()
        self.assertNoCode(sb.run(["static"]), "S-WF-000")

    def test_dangling_symlink_workflow_is_S_WF_000(self):
        sb = self.sandbox(commit=False)
        (sb.repo / ".github/workflows").mkdir(parents=True, exist_ok=True)
        os.symlink("does-not-exist.yml", sb.repo / ".github/workflows/ci.yml")
        sb.commit_all()
        self.assertBlock(sb.run(["static"]), 11, "S-WF-000")


class TestRedactionAtCut(GateCase):
    """R7: the log tail is redacted as a whole BEFORE it is cut to 2000 chars, so no token fragment leaks."""

    SRC = (
        "import unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n"
        "        body = 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789'[:34]\n"
        "        toks = ['gh' + 'p_' + ('%02d' % i) + body for i in range(80)]\n"
        "        self.fail('-'.join(toks))\n")

    def test_no_token_fragment_survives_the_cut(self):
        path = "Tests/Sample/test_leaky.py"
        sb = self.sandbox(tests_toml=default_tests_toml(
            test_entry("T-X-1", path, ["AC-DOC-001"])))
        sb.write(path, self.SRC + f"\n{MARK}AC-DOC-001\n")
        p = sb.run(["unit"])
        self.assertEqual(p.returncode, 12, p.stderr)
        text = p.all_text + json.dumps(p.report) + "".join(
            f.read_text(encoding="utf-8") for f in (sb.tmp / "reports1").rglob("*.md"))
        body = "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789"[:34]
        for i in range(0, len(body) - 12):
            self.assertNotIn(body[i:i + 12], text, "token fragment leaked at offset %d" % i)
        self.assertIn("REDACTED", text)


class TestNestedToken(GateCase):
    def _token_env(self, sb, mode=0o600):
        d = Path(tempfile.mkdtemp(prefix="nest-", dir=sb.tmp))
        f = d / "token"
        tok = "a1" * 24
        f.write_text(tok, encoding="utf-8")
        os.chmod(f, mode)
        return {"IYAL_GATE_NESTED_TOKEN": f"{f}:{tok}"}

    @staticmethod
    def _selftest(p):
        return [r["status"] for r in p.report["results"] if r["id"] == "selftest"]

    def test_no_token_runs_the_selftest(self):
        p = self.sandbox().run(["commit"])
        self.assertAllow(p)
        self.assertEqual(self._selftest(p), ["PASS"])

    def test_valid_token_waives_selftest_never_pass(self):
        sb = self.sandbox()
        p = sb.run(["commit"], env=self._token_env(sb))
        self.assertAllow(p)
        self.assertEqual(self._selftest(p), ["WAIVED"])

    def test_bare_flag_is_not_a_token(self):
        sb = self.sandbox()
        for env in ({"IYAL_GATE_NESTED": "1"}, {"IYAL_GATE_NESTED_TOKEN": "1"},
                    {"IYAL_GATE_NESTED_TOKEN": "/nonexistent:" + "b2" * 24}):
            with self.subTest(env=env):
                p = sb.run(["commit"], env=env)
                self.assertEqual(self._selftest(p), ["PASS"])

    def test_token_file_readable_by_others_is_rejected(self):
        sb = self.sandbox()
        p = sb.run(["commit"], env=self._token_env(sb, mode=0o644))
        self.assertEqual(self._selftest(p), ["PASS"])

    def test_wrong_token_value_is_rejected(self):
        sb = self.sandbox()
        env = self._token_env(sb)
        path = env["IYAL_GATE_NESTED_TOKEN"].rsplit(":", 1)[0]
        p = sb.run(["commit"], env={"IYAL_GATE_NESTED_TOKEN": path + ":" + "c3" * 24})
        self.assertEqual(self._selftest(p), ["PASS"])

    def test_token_is_ignored_on_github_actions(self):
        sb = self.sandbox()
        env = self._token_env(sb)
        env["GITHUB_ACTIONS"] = "true"
        p = sb.run(["commit"], env=env)
        self.assertNotIn("WAIVED", self._selftest(p))


BASE_STEPS = wf().split("steps:\n")[1]
MSG = "${{ github.event.head_commit.message }}"


class TestWorkflowFlowStyleAndAnchors(GateCase):
    """NEW-2: flow-style mappings, YAML anchors/aliases and docker `with: args` must not hide a violation."""

    def _lint(self, text):
        sb = self.sandbox(commit=False)
        write_wf(sb, text)
        sb.commit_all()
        return sb.run(["static"])

    def test_a_flow_mapping_step_with_expression_in_run(self):
        p = self._lint(wf(steps=BASE_STEPS + '      - {name: x, run: "echo ' + MSG + '"}\n'))
        self.assertEqual(p.returncode, 11, p.stderr)
        self.assertTrue({"S-WF-015", "S-WF-010"} & p.codes, p.codes)

    def test_a_control_block_step_with_env_is_clean(self):
        p = self._lint(wf(steps=BASE_STEPS + '      - name: x\n        run: echo "$M"\n        env:\n          M: ' + MSG + '\n'))
        self.assertAllow(p, not_codes=("S-WF-010", "S-WF-015"))

    def test_b_anchor_alias_into_run(self):
        p = self._lint(wf(top="env:\n  M: &msg echo " + MSG + "\n", steps=BASE_STEPS + "      - run: *msg\n"))
        self.assertEqual(p.returncode, 11, p.stderr)
        self.assertTrue({"S-WF-015", "S-WF-010"} & p.codes, p.codes)

    def test_b_control_plain_env_without_alias_is_clean(self):
        p = self._lint(wf(top="env:\n  LEVEL: info\n", steps=BASE_STEPS + '      - run: echo "$LEVEL"\n'))
        self.assertAllow(p, not_codes=("S-WF-010", "S-WF-015"))

    def test_c_flow_style_job_with_self_hosted_runner(self):
        p = self._lint(wf(extra_jobs="  c: {runs-on: self-hosted, steps: [{run: echo}]}\n"))
        self.assertEqual(p.returncode, 11, p.stderr)
        self.assertTrue({"S-WF-015", "S-WF-011"} & p.codes, p.codes)

    def test_c_control_block_job_on_hosted_runner_is_clean(self):
        extra = "  c:\n    runs-on: ubuntu-latest\n    permissions:\n      contents: read\n    steps:\n      - run: echo ok\n"
        self.assertAllow(self._lint(wf(extra_jobs=extra)), not_codes=("S-WF-011", "S-WF-015"))

    def test_d_pinned_docker_action_args_with_expression_is_S_WF_010(self):
        step = (f"      - uses: docker://alpine@sha256:{DIGEST}\n        with:\n"
                f'          args: sh -c "echo {MSG}"\n')
        p = self._lint(wf(steps=BASE_STEPS + step))
        self.assertBlock(p, 11, "S-WF-010")

    def test_d_control_pinned_docker_action_with_plain_args_is_clean(self):
        step = (f"      - uses: docker://alpine@sha256:{DIGEST}\n        with:\n"
                '          args: sh -c "echo hello"\n')
        self.assertAllow(self._lint(wf(steps=BASE_STEPS + step)), not_codes=("S-WF-010", "S-WF-012"))


def _tok(i):
    return "gh" + "p_" + ("%02d" % i) + "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789"[:34]


class TestWorkflowLocalActionPlacement(GateCase):
    """S-WF-016: local actions must live under .github/actions/. S-WF-016-RW (owner decision): a reusable
    workflow directly in .github/workflows/ is allowed; deeper paths, `..` escapes and absolute paths are not."""

    def _lint(self, text):
        sb = self.sandbox(commit=False)
        write_wf(sb, text)
        sb.commit_all()
        return sb.run(["static"])

    def _step(self, ref, inputs="        with:\n          title: ${{ github.event.pull_request.title }}\n"):
        return BASE_STEPS + f"      - uses: {ref}\n{inputs}"

    def _job(self, ref):
        return wf(extra_jobs=f"  call:\n    uses: {ref}\n")

    def test_local_action_outside_actions_dir_with_event_inputs_is_flagged(self):
        self.assertBlock(self._lint(wf(steps=self._step("./scripts/my-action"))), 11, "S-WF-016")

    def test_local_action_outside_actions_dir_with_block_style_inputs_is_flagged(self):
        inputs = "        with:\n          a: one\n          b: |\n            ${{ github.event.head_commit.message }}\n"
        self.assertBlock(self._lint(wf(steps=self._step("./tools/act", inputs))), 11, "S-WF-016")

    def test_local_action_in_repo_root_is_flagged(self):
        self.assertBlock(self._lint(wf(steps=self._step("./", ""))), 11, "S-WF-016")

    def test_dotdot_escape_from_actions_dir_is_flagged(self):
        self.assertBlock(self._lint(wf(steps=self._step("./.github/actions/../../x"))), 11, "S-WF-016")

    def test_local_action_inside_actions_dir_has_no_S_WF_016(self):
        p = self._lint(wf(steps=self._step("./.github/actions/setup", "")))
        self.assertNoCode(p, "S-WF-016")

    def test_local_action_inside_actions_dir_with_event_inputs_has_no_S_WF_016(self):
        p = self._lint(wf(steps=self._step("./.github/actions/setup")))
        self.assertNoCode(p, "S-WF-016")

    # ---- S-WF-016-RW ----
    def test_reusable_workflow_yml_directly_in_workflows_dir_is_allowed(self):
        p = self._lint(self._job("./.github/workflows/other.yml"))
        self.assertNoCode(p, "S-WF-016")

    def test_reusable_workflow_yaml_directly_in_workflows_dir_is_allowed(self):
        p = self._lint(self._job("./.github/workflows/other.yaml"))
        self.assertNoCode(p, "S-WF-016")

    def test_reusable_workflow_in_subfolder_is_flagged(self):
        self.assertBlock(self._lint(self._job("./.github/workflows/sub/x.yml")), 11, "S-WF-016")

    def test_reusable_workflow_with_dotdot_is_flagged(self):
        self.assertBlock(self._lint(self._job("./.github/workflows/../x.yml")), 11, "S-WF-016")

    def test_reusable_workflow_with_absolute_path_is_flagged(self):
        # An absolute `uses:` is not a "./" reference, so the gate may report it as S-WF-016 or as an unpinned
        # action (S-WF-004). Either way it must block; it must never be allowed.
        p = self._lint(self._job("/.github/workflows/x.yml"))
        self.assertBlock(p, 11)
        self.assertTrue({"S-WF-016", "S-WF-004"} & p.codes, p.codes)

    def test_reusable_workflow_outside_workflows_dir_is_flagged(self):
        self.assertBlock(self._lint(self._job("./other/x.yml")), 11, "S-WF-016")

    def test_reusable_workflow_with_a_ref_suffix_is_flagged(self):
        self.assertBlock(self._lint(self._job("./.github/workflows/x.yml@ref")), 11, "S-WF-016")

    def test_other_reusable_workflow_spellings_are_blocked(self):
        # Not a "./" reference, so the gate may report S-WF-016 or an unpinned action (S-WF-004); never allow it.
        for ref in ("sub/x.yml", "../x.yml", "x.txt"):
            with self.subTest(ref=ref):
                p = self._lint(self._job(ref))
                self.assertBlock(p, 11)
                self.assertTrue({"S-WF-016", "S-WF-004"} & p.codes, p.codes)

    def test_reusable_workflow_with_a_non_workflow_extension_in_the_workflows_dir_is_flagged(self):
        self.assertBlock(self._lint(self._job("./.github/workflows/x.txt")), 11, "S-WF-016")


class TestWorkflowXcodebuildSkipFlags(GateCase):
    """S-WF-017 (GATE-OD-001): xcodebuild must not skip Swift package plugin or macro validation."""

    def _lint(self, run_step):
        sb = self.sandbox(commit=False)
        write_wf(sb, wf(steps=BASE_STEPS + run_step))
        sb.commit_all()
        return sb.run(["static"])

    def test_skip_package_plugin_validation_in_a_run_step_is_flagged(self):
        p = self._lint("      - run: xcodebuild -scheme App -skipPackagePluginValidation build\n")
        self.assertBlock(p, 11, "S-WF-017")

    def test_skip_macro_validation_in_a_run_step_is_flagged(self):
        self.assertBlock(self._lint("      - run: xcodebuild -scheme App -skipMacroValidation test\n"), 11, "S-WF-017")

    def test_flag_inside_a_block_scalar_run_step_is_flagged(self):
        step = "      - run: |\n          set -e\n          xcodebuild -scheme App \\\n            -skipMacroValidation build\n"
        self.assertBlock(self._lint(step), 11, "S-WF-017")

    def test_flag_only_in_a_comment_line_is_clean(self):
        p = self._lint("      # do not add -skipPackagePluginValidation or -skipMacroValidation here\n"
                       "      - run: xcodebuild -scheme App build\n")
        self.assertNoCode(p, "S-WF-017")

    def test_xcodebuild_without_the_flags_is_clean(self):
        self.assertNoCode(self._lint("      - run: xcodebuild -scheme App build\n"), "S-WF-017")


class TestSecretsGluedToWordCharacters(GateCase):
    """NEW-1: a token right after a letter, digit, underscore, %3D or a literal backslash-n is still a secret."""

    FORMS = {
        "underscore-prefix": lambda t: "X_" + t + "\n",
        "url-encoded-equals": lambda t: "x%3D" + t + "\n",
        "json-escaped-newline": lambda t: '{"k": "line\\n' + t + '"}\n',
        "digit-prefix": lambda t: "7" + t + "\n",
        "letter-prefix": lambda t: "abc" + t + "\n",
    }

    def test_clean_control_text_is_not_a_secret(self):
        sb = self.sandbox(commit=False)
        sb.write("notes.txt", "X_ghp_short x%3Dghp_ \\nghp_\n")
        sb.commit_all()
        self.assertAllow(sb.run(["static"]), not_codes=("S-SEC-001",))

    def test_each_glued_form_is_found_in_static(self):
        for i, (name, make) in enumerate(self.FORMS.items()):
            with self.subTest(form=name):
                sb = self.sandbox(commit=False)
                sb.write("notes.txt", make(_tok(i)))
                sb.commit_all()
                p = sb.run(["static"])
                self.assertBlock(p, 11, "S-SEC-001")
                self.assertNotIn(_tok(i)[4:], p.all_text + json.dumps(p.report))

    def test_each_glued_form_is_found_when_staged(self):
        for i, (name, make) in enumerate(self.FORMS.items()):
            with self.subTest(form=name):
                sb = self.sandbox()
                sb.write("notes.txt", make(_tok(i)))
                sb.stage("notes.txt")
                self.assertBlock(sb.run(["commit"]), 11, "S-SEC-001")

    def test_glued_form_in_history_is_found(self):
        sb = self.sandbox()
        base = sb.git("rev-parse", "HEAD").strip()
        sb.write("leak.txt", "X_" + _tok(3) + "\n")
        sb.commit_all("add")
        (sb.repo / "leak.txt").unlink()
        sb.commit_all("remove")
        self.assertBlock(sb.run(["static", "--base", base]), 11, "S-SEC-002")

    SRC = (
        "import unittest\n\n\nclass T(unittest.TestCase):\n    def test_present(self):\n"
        "        body = 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789'[:34]\n"
        "        t = lambda i: 'gh' + 'p_' + ('%02d' % i) + body\n"
        "        forms = []\n"
        "        for i in range(20):\n"
        "            forms += ['X_' + t(i), 'x%3D' + t(i), 'line\\\\n' + t(i), 'a\\n' + t(i)]\n"
        "        MODE\n")

    def _run(self, mode_line):
        path = "Tests/Sample/test_leaky.py"
        sb = self.sandbox(tests_toml=default_tests_toml(
            test_entry("T-X-1", path, ["AC-DOC-001"])))
        sb.write(path, self.SRC.replace("MODE", mode_line) + f"\n{MARK}AC-DOC-001\n")
        p = sb.run(["unit"])
        self.assertEqual(p.returncode, 12, p.stderr)
        text = p.all_text + json.dumps(p.report) + "".join(
            f.read_text(encoding="utf-8") for f in (sb.tmp / "reports1").rglob("*.md"))
        body = "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789"[:34]
        for k in range(0, len(body) - 12):
            self.assertNotIn(body[k:k + 12], text, "token fragment leaked at offset %d" % k)
        self.assertIn("REDACTED", text)

    def test_glued_tokens_in_a_failure_message_are_redacted(self):
        self._run("self.fail(' '.join(forms))")

    def test_glued_tokens_in_a_repr_with_escaped_newlines_are_redacted(self):
        self._run("self.fail(repr('\\n'.join(forms)))")


if __name__ == "__main__":
    unittest.main()
