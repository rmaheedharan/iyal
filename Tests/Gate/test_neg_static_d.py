"""Black-box negative tests for the never-deferrable static checks (B3, R2, R4, B5, G-8, G-11). (split part.)

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
# covers: ENG-BOOT-008
"""

import unittest  # noqa: F401
from neg_static_common import *  # noqa: F401,F403
from neg_static_common import _tok, _workflow_lint  # noqa: F401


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


if __name__ == "__main__":
    unittest.main()
