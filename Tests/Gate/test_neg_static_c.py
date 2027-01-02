"""Black-box negative tests for the never-deferrable static checks (B3, R2, R4, B5, G-8, G-11). (split part.)

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
# covers: ENG-BOOT-008
"""

import unittest  # noqa: F401
from neg_static_common import *  # noqa: F401,F403
from neg_static_common import _tok, _workflow_lint  # noqa: F401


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
