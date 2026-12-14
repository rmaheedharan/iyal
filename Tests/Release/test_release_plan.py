"""RELEASE-001: tests of tooling/release/release_plan.py (which commit gets a release, and which version).

# covers: ENG-BOOT-001
"""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tooling" / "release"))
import release_plan as rp  # noqa: E402

SHA = "a" * 40
HEAD = "b" * 40


def pr(labels=(), sha=SHA, merged=True, number=7, title="Add word count"):
    return {"number": number, "title": title, "merged_at": "2026-12-14T10:00:00Z" if merged else None,
            "merge_commit_sha": sha, "head": {"sha": HEAD}, "labels": [{"name": n} for n in labels]}


def run(name, status="completed", conclusion="success", id_=1):
    return {"name": name, "status": status, "conclusion": conclusion, "id": id_}


GREEN = {"check_runs": [run("quality-gate"), run("macos-build-and-test"), run("gate-parity")]}


class TestVersion(unittest.TestCase):
    def test_first_release_is_v0_1_0(self):
        self.assertEqual(rp.next_version([], "minor"), "v0.1.0")
        self.assertEqual(rp.next_version(["not-a-version", "v1", "v01.2.3"], "patch"), "v0.1.0")

    def test_minor_and_patch_bumps_from_highest_tag(self):
        tags = ["v0.1.0", "v0.10.0", "v0.2.5", "v0.9.9-beta"]
        self.assertEqual(rp.next_version(tags, "minor"), "v0.11.0")
        self.assertEqual(rp.next_version(tags, "patch"), "v0.10.1")

    def test_major_or_unknown_bump_is_refused(self):
        for bump in ("major", "", "minor; rm -rf /"):
            with self.subTest(bump=bump), self.assertRaises(rp.PlanError):
                rp.next_version(["v0.1.0"], bump)


class TestPlan(unittest.TestCase):
    def test_label_minor_releases(self):
        r = rp.plan("push", SHA, ["v0.1.0"], [], [pr(["release:minor"])], "")
        self.assertEqual((r["release"], r["version"], r["check_sha"]), ("true", "v0.2.0", HEAD))

    def test_label_patch_releases(self):
        r = rp.plan("push", SHA, ["v0.2.0"], [], [pr(["release:patch", "bug"])], "")
        self.assertEqual(r["version"], "v0.2.1")

    def test_both_labels_give_minor(self):
        r = rp.plan("push", SHA, ["v0.2.0"], [], [pr(["release:patch", "release:minor"])], "")
        self.assertEqual(r["version"], "v0.3.0")

    def test_major_label_is_an_error(self):
        with self.assertRaises(rp.PlanError):
            rp.plan("push", SHA, [], [], [pr(["release:major"])], "")

    def test_no_label_no_release(self):
        self.assertEqual(rp.plan("push", SHA, [], [], [pr(["enhancement"])], "")["release"], "false")

    def test_direct_push_or_unmerged_or_other_commit_no_release(self):
        for pulls in ([], [pr(["release:minor"], merged=False)], [pr(["release:minor"], sha="c" * 40)]):
            with self.subTest(pulls=pulls):
                self.assertEqual(rp.plan("push", SHA, [], [], pulls, "")["release"], "false")

    def test_push_ignores_manual_bump_input(self):
        self.assertEqual(rp.plan("push", SHA, [], [], [pr()], "minor")["release"], "false")

    def test_commit_with_version_tag_is_not_released_twice(self):
        r = rp.plan("push", SHA, ["v0.1.0"], ["v0.1.0"], [pr(["release:minor"])], "")
        self.assertEqual(r["release"], "false")

    def test_commit_older_than_a_released_commit_gets_no_release(self):
        for event, pulls, bump in (("push", [pr(["release:minor"])], ""), ("workflow_dispatch", [], "patch")):
            with self.subTest(event=event):
                r = rp.plan(event, SHA, ["v0.1.0", "v0.2.0"], [], pulls, bump, ["v0.2.0", "other-tag"])
                self.assertEqual(r["release"], "false")
                self.assertIn("v0.2.0", r["reason"])
        r = rp.plan("push", SHA, ["v0.1.0"], [], [pr(["release:minor"])], "", ["not-a-version"])
        self.assertEqual(r["version"], "v0.2.0")

    def test_manual_run_uses_input_and_checks_the_commit_itself(self):
        r = rp.plan("workflow_dispatch", SHA, ["v0.1.0"], [], [], "patch")
        self.assertEqual((r["version"], r["check_sha"]), ("v0.1.1", SHA))
        with self.assertRaises(rp.PlanError):
            rp.plan("workflow_dispatch", SHA, [], [], [], "major")

    def test_bad_sha_and_unknown_event_are_errors(self):
        with self.assertRaises(rp.PlanError):
            rp.plan("push", "HEAD", [], [], [], "")
        with self.assertRaises(rp.PlanError):
            rp.plan("pull_request", SHA, [], [], [], "minor")


REPO_NAME = "o/iyal"
DAY = "release/2026-12-15"


def daily_pr(labels=(), ref=DAY, repo=REPO_NAME):
    p = pr(labels, number=30, title="Daily 2026-12-15")
    p["head"] = {"sha": HEAD, "ref": ref, "repo": {"full_name": repo}}
    return p


def task(number, labels=(), base=DAY, merged=True):
    p = pr(labels, sha="d" * 40, merged=merged, number=number, title=f"Task {number}")
    p["base"] = {"ref": base}
    return p


class TestDailyBranch(unittest.TestCase):
    """RELEASE-002: one release per day; the highest label of the day wins."""

    def test_highest_label_of_the_day_wins(self):
        day = [task(21, ["release:patch"]), task(22, ["release:minor"]), task(23)]
        r = rp.plan("push", SHA, ["v0.1.0"], [], [daily_pr()], "", (), day, REPO_NAME)
        self.assertEqual((r["release"], r["version"], r["check_sha"]), ("true", "v0.2.0", HEAD))
        self.assertEqual([p["number"] for p in r["included"]], [21, 22, 23])

    def test_only_patch_labels_give_patch(self):
        r = rp.plan("push", SHA, ["v0.2.0"], [], [daily_pr()], "", (), [task(21, ["release:patch"])], REPO_NAME)
        self.assertEqual(r["version"], "v0.2.1")

    def test_label_on_the_daily_pr_counts(self):
        r = rp.plan("push", SHA, ["v0.2.0"], [], [daily_pr(["release:minor"])], "", (), [task(21)], REPO_NAME)
        self.assertEqual(r["version"], "v0.3.0")

    def test_no_label_in_the_day_no_release(self):
        r = rp.plan("push", SHA, [], [], [daily_pr()], "", (), [task(21, ["bug"])], REPO_NAME)
        self.assertEqual(r["release"], "false")

    def test_unmerged_or_other_branch_task_prs_do_not_count(self):
        day = [task(21, ["release:minor"], merged=False), task(22, ["release:minor"], base="release/2026-12-14"),
               task(23, ["release:patch"])]
        r = rp.plan("push", SHA, ["v0.2.0"], [], [daily_pr()], "", (), day, REPO_NAME)
        self.assertEqual(r["version"], "v0.2.1")
        self.assertEqual([p["number"] for p in r["included"]], [23])

    def test_major_label_in_the_day_is_an_error(self):
        with self.assertRaises(rp.PlanError):
            rp.plan("push", SHA, [], [], [daily_pr()], "", (), [task(21, ["release:major"])], REPO_NAME)

    def test_a_full_page_of_day_prs_fails_closed(self):
        with self.assertRaises(rp.PlanError):
            rp.plan("push", SHA, [], [], [daily_pr()], "", (), [task(i) for i in range(100)], REPO_NAME)

    def test_only_exact_daily_branch_from_this_repo_is_daily(self):
        for head in (daily_pr(ref="release/2026-12-15-x"), daily_pr(ref="release/x"), daily_pr(repo="fork/iyal"),
                     daily_pr(ref="feature/release/2026-12-15")):
            with self.subTest(ref=head["head"]["ref"], repo=head["head"]["repo"]["full_name"]):
                self.assertIsNone(rp.daily_branch(head, REPO_NAME))
                r = rp.plan("push", SHA, [], [], [head], "", (), [task(21, ["release:minor"])], REPO_NAME)
                self.assertEqual(r["release"], "false")
        self.assertEqual(rp.daily_branch(daily_pr(), REPO_NAME), DAY)
        self.assertIsNone(rp.daily_branch(daily_pr(), ""))

    def test_daily_notes_list_the_changes(self):
        n = rp.notes("v0.2.0", SHA, daily_pr(), [task(21), task(22)])
        self.assertIn("Daily release `Daily 2026-12-15` (#30)", n)
        self.assertIn("- `Task 21` (#21)", n)
        self.assertIn("- `Task 22` (#22)", n)

    def test_cli_daily_branch(self):
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / "pulls.json"
            f.write_text(json.dumps([daily_pr()]))
            out = subprocess.run([sys.executable, "-I", "-B", str(REPO / "tooling/release/release_plan.py"), "daily-branch",
                                  "--sha", SHA, "--pulls", str(f), "--repo", REPO_NAME],
                                 capture_output=True, text=True, check=True)
            self.assertEqual(out.stdout.strip(), DAY)


class TestChecks(unittest.TestCase):
    def test_all_green(self):
        self.assertEqual(rp.checks_green(GREEN), [])

    def test_gate_parity_may_be_skipped_but_others_may_not(self):
        runs = {"check_runs": [run("quality-gate"), run("macos-build-and-test"), run("gate-parity", conclusion="skipped")]}
        self.assertEqual(rp.checks_green(runs), [])
        runs = {"check_runs": [run("quality-gate", conclusion="skipped"), run("macos-build-and-test"), run("gate-parity")]}
        self.assertEqual(rp.checks_green(runs), ["quality-gate"])

    def test_missing_failed_or_running_check_is_not_green(self):
        runs = {"check_runs": [run("quality-gate", conclusion="failure"), run("gate-parity", status="in_progress", conclusion=None)]}
        self.assertEqual(rp.checks_green(runs), ["gate-parity", "macos-build-and-test", "quality-gate"])

    def test_latest_run_of_a_check_wins(self):
        runs = {"check_runs": GREEN["check_runs"] + [run("quality-gate", conclusion="failure", id_=9)]}
        self.assertEqual(rp.checks_green(runs), ["quality-gate"])


class TestNotesAndCli(unittest.TestCase):
    def test_notes_have_version_pr_commit_and_open_step(self):
        n = rp.notes("v0.2.0", SHA, pr(title="Line one\nLine two\x1b[31m"))
        self.assertIn("IYAL v0.2.0", n)
        self.assertIn("(#7)", n)
        self.assertIn(SHA, n)
        self.assertIn("green on the PR head", n)
        self.assertIn("right-click", n)
        self.assertNotIn("\x1b", n)
        self.assertIn("`Line one Line two", n)
        self.assertNotIn("``", rp.notes("v0.2.0", SHA, pr(title="a `@x` b")))

    def test_cli_plan_writes_outputs_and_notes(self):
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            (d / "tags.txt").write_text("v0.1.0\n")
            (d / "head.txt").write_text("")
            (d / "na.txt").write_text("")
            (d / "pulls.json").write_text(json.dumps([pr(["release:minor"])]))
            out = subprocess.run([sys.executable, "-I", "-B", str(REPO / "tooling/release/release_plan.py"), "plan",
                                  "--event", "push", "--sha", SHA, "--tags", str(d / "tags.txt"),
                                  "--head-tags", str(d / "head.txt"), "--pulls", str(d / "pulls.json"),
                                  "--not-ancestor-tags", str(d / "na.txt"),
                                  "--notes", str(d / "notes.md")], capture_output=True, text=True, check=True)
            self.assertIn("release=true", out.stdout.splitlines())
            self.assertIn("version=v0.2.0", out.stdout.splitlines())
            self.assertIn(f"check_sha={HEAD}", out.stdout.splitlines())
            self.assertTrue((d / "notes.md").read_text().startswith("IYAL v0.2.0"))

    def test_cli_checks_fails_when_not_green(self):
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / "c.json"
            f.write_text(json.dumps({"check_runs": []}))
            p = subprocess.run([sys.executable, "-I", "-B", str(REPO / "tooling/release/release_plan.py"), "checks",
                                "--check-runs", str(f)], capture_output=True, text=True)
            self.assertEqual(p.returncode, 1)
            self.assertIn("not green", p.stderr)


if __name__ == "__main__":
    unittest.main()
