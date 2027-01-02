"""Black-box negative tests for the never-deferrable static checks (B3, R2, R4, B5, G-8, G-11). (split part.)

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
# covers: ENG-BOOT-008
"""

import unittest  # noqa: F401
from neg_static_common import *  # noqa: F401,F403
from neg_static_common import _tok, _workflow_lint  # noqa: F401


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


if __name__ == "__main__":
    unittest.main()
