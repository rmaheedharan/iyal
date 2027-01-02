"""Black-box negative tests for the never-deferrable static checks (B3, R2, R4, B5, G-8, G-11).

One positive and one negative case per rule: S-SEC-001..004, S-WF-001..014, S-PP-001/002,
S-HOOK-001, S-OUT-001. Fake secrets are built at runtime (R4). Contract: M0-09F-GATE-FIX-PLAN.md.

# covers: ENG-BOOT-004
# covers: ENG-BOOT-007
# covers: ENG-BOOT-008
"""

import unittest  # noqa: F401
from neg_static_common import *  # noqa: F401,F403
from neg_static_common import _tok, _workflow_lint  # noqa: F401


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


if __name__ == "__main__":
    unittest.main()
