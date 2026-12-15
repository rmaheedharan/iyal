#!/usr/bin/env python3
"""RELEASE-001: decide whether a commit on main gets a release, and which semantic version.

Stdlib only. Inputs are JSON files written by the release workflow with the built-in GitHub token
(no secrets). Everything read from GitHub (labels, titles) is treated as data.

Rules (owner decision RELEASE-001):
- A merged PR with label `release:minor` (visible feature) or `release:patch` (visible fix) gets a release.
  No label: no release. `release:major` is refused before 1.0. Both minor and patch: minor.
- Daily branch (owner decision RELEASE-002): when the merged PR is `release/YYYY-MM-DD` -> main from this
  repository, the bump is the highest label of that PR and of every task PR merged into that branch.
- Manual run (workflow_dispatch): the bump comes from the run input.
- Versions are vMAJOR.MINOR.PATCH tags. The first release is v0.1.0.
- The required checks must be green on the tested commit (PR head, or the commit itself for a manual run).
"""
from __future__ import annotations

import argparse
import json
import re
import sys

FIRST_VERSION = (0, 1, 0)
TAG_RE = re.compile(r"^v(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$")
SHA_RE = re.compile(r"^[0-9a-f]{40}$")
DAILY_RE = re.compile(r"^release/[0-9]{4}-[0-9]{2}-[0-9]{2}$")
PAGE = 100  # one page of GET pulls; a full page could hide PRs, so it fails closed
RANK = {None: 0, "patch": 1, "minor": 2}
LABELS = {"release:patch": "patch", "release:minor": "minor", "release:major": "major"}
# Required checks on main (M0-10-P2). gate-parity may be skipped by its job-level `if` (SHIP-02).
REQUIRED_CHECKS = {"quality-gate": {"success"}, "macos-build-and-test": {"success"},
                   "gate-parity": {"success", "skipped"}}


class PlanError(Exception):
    pass


def parse_tag(tag: str):
    m = TAG_RE.match(tag)
    return tuple(int(x) for x in m.groups()) if m else None


def next_version(tags, bump: str) -> str:
    if bump not in ("minor", "patch"):
        raise PlanError(f"bump must be minor or patch, not {bump!r}")
    versions = [v for v in (parse_tag(t.strip()) for t in tags) if v]
    if not versions:
        major, minor, patch = FIRST_VERSION
    else:
        major, minor, patch = max(versions)
        if bump == "minor":
            minor, patch = minor + 1, 0
        else:
            patch += 1
    return f"v{major}.{minor}.{patch}"


def merged_pr(pulls, sha: str):
    """The one merged PR whose merge commit is `sha`, or None (direct push)."""
    hits = [p for p in pulls if isinstance(p, dict) and p.get("merged_at") and p.get("merge_commit_sha") == sha]
    if len(hits) > 1:
        raise PlanError("more than one merged PR has this merge commit")
    return hits[0] if hits else None


def bump_from_labels(pr) -> str | None:
    names = {l.get("name") for l in pr.get("labels") or [] if isinstance(l, dict)}
    bumps = {LABELS[n] for n in names if n in LABELS}
    if "major" in bumps:
        raise PlanError("release:major is not allowed before 1.0 (RELEASE-001)")
    if "minor" in bumps:
        return "minor"
    return "patch" if "patch" in bumps else None


def daily_branch(pr, repo: str):
    """`release/YYYY-MM-DD` if `pr` is a daily PR from this repository (RELEASE-002), else None."""
    if not pr:
        return None
    head = pr.get("head") or {}
    ref = head.get("ref") or ""
    if DAILY_RE.match(ref) and (head.get("repo") or {}).get("full_name") == repo and repo:
        return ref
    return None


def day_prs(day_pulls, branch: str):
    """Task PRs merged into the daily branch."""
    if len(day_pulls) >= PAGE:
        raise PlanError(f"{PAGE} or more PRs on {branch}: cannot read them all")
    return sorted((p for p in day_pulls if isinstance(p, dict) and p.get("merged_at")
                   and (p.get("base") or {}).get("ref") == branch), key=lambda p: int(p["number"]))


def checks_green(check_runs) -> list[str]:
    """Names of required checks that are missing or not green. Latest run per name wins."""
    latest = {}
    for r in check_runs.get("check_runs", []):
        name = r.get("name")
        if name in REQUIRED_CHECKS:
            if name not in latest or (r.get("id") or 0) > (latest[name].get("id") or 0):
                latest[name] = r
    bad = []
    for name, ok in sorted(REQUIRED_CHECKS.items()):
        r = latest.get(name)
        if not r or r.get("status") != "completed" or r.get("conclusion") not in ok:
            bad.append(name)
    return bad


def clean_title(title) -> str:
    t = re.sub(r"[\x00-\x1f\x7f]+", " ", str(title or "")).strip()
    return t[:200]


def _pr_line(p) -> str:
    return f"`{clean_title(p.get('title')).replace('`', chr(39))}` (#{int(p['number'])})"


def notes(version: str, sha: str, pr, included=()) -> str:
    lines = [f"IYAL {version}", ""]
    if pr and included:
        lines.append(f"Daily release {_pr_line(pr)}. Changes:")
        lines += [f"- {_pr_line(p)}" for p in included]
    elif pr:
        lines.append(f"Change: {_pr_line(pr)}")
    lines += [
        f"Commit: {sha}",
        "The app is built from this commit. For a merged PR the required checks were green on the PR head.",
        "",
        "Download `IYAL-" + version + "-macOS.zip`, unzip it and move IYAL.app to Applications.",
        "",
        "This build is ad-hoc signed and not notarized (D-07b). The first time, right-click IYAL.app,",
        "choose Open, then choose Open again. Check the download with the `.sha256` file:",
        "`shasum -a 256 -c IYAL-" + version + "-macOS.zip.sha256`.",
    ]
    return "\n".join(lines) + "\n"


def plan(event: str, sha: str, tags, head_tags, pulls, bump_input: str, not_ancestor_tags=(), day_pulls=(),
         repo: str = ""):
    """Returns dict: release ('true'/'false'), reason, version, bump, check_sha, pr.

    `not_ancestor_tags`: tags whose commit is not an ancestor of `sha`. A version tag there means a newer
    commit was already released, so this older commit must not get a higher version (no release)."""
    if not SHA_RE.match(sha):
        raise PlanError("bad commit sha")
    if any(parse_tag(t.strip()) for t in head_tags):
        return {"release": "false", "reason": "commit already has a version tag"}
    newer = sorted(t.strip() for t in not_ancestor_tags if parse_tag(t.strip()))
    if newer:
        return {"release": "false", "reason": "a version tag is not an ancestor of this commit: " + newer[-1]}
    pr, included = None, []
    if event == "workflow_dispatch":
        bump = bump_input
        check_sha = sha
    elif event == "push":
        pr = merged_pr(pulls, sha)
        if not pr:
            return {"release": "false", "reason": "no merged PR for this commit"}
        bump = bump_from_labels(pr)
        branch = daily_branch(pr, repo)
        if branch:
            included = day_prs(day_pulls, branch)
            bump = max([bump] + [bump_from_labels(p) for p in included], key=lambda b: RANK[b])
        if not bump:
            return {"release": "false", "reason": "PR has no release label"}
        check_sha = (pr.get("head") or {}).get("sha", "")
        if not SHA_RE.match(check_sha):
            raise PlanError("PR head sha missing")
    else:
        raise PlanError(f"unsupported event {event!r}")
    return {"release": "true", "reason": "ok", "version": next_version(tags, bump), "bump": bump,
            "check_sha": check_sha, "pr": pr, "included": included}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("plan")
    p.add_argument("--event", required=True)
    p.add_argument("--sha", required=True)
    p.add_argument("--tags", required=True, help="file: all tags, one per line")
    p.add_argument("--head-tags", required=True, help="file: tags pointing at --sha, one per line")
    p.add_argument("--pulls", required=True, help="file: JSON of GET commits/{sha}/pulls")
    p.add_argument("--not-ancestor-tags", required=True, help="file: tags whose commit is not an ancestor of --sha")
    p.add_argument("--bump", default="")
    p.add_argument("--notes", required=True, help="output file for release notes")
    p.add_argument("--day-pulls", default="", help="file: JSON of GET pulls?base=<daily branch> (RELEASE-002)")
    p.add_argument("--repo", default="", help="owner/name of this repository")
    d = sub.add_parser("daily-branch", help="print the daily branch if the merged PR of --sha is a daily PR")
    d.add_argument("--sha", required=True)
    d.add_argument("--pulls", required=True)
    d.add_argument("--repo", required=True)
    c = sub.add_parser("checks")
    c.add_argument("--check-runs", required=True, help="file: JSON of GET commits/{sha}/check-runs")
    a = ap.parse_args(argv)
    try:
        if a.cmd == "daily-branch":
            with open(a.pulls, encoding="utf-8") as f:
                b = daily_branch(merged_pr(json.load(f), a.sha), a.repo)
            print(b or "")
            return 0
        if a.cmd == "checks":
            with open(a.check_runs, encoding="utf-8") as f:
                bad = checks_green(json.load(f))
            if bad:
                print("required checks not green: " + ", ".join(bad), file=sys.stderr)
                return 1
            print("required checks green")
            return 0
        with open(a.tags, encoding="utf-8") as f:
            tags = f.read().splitlines()
        with open(a.head_tags, encoding="utf-8") as f:
            head_tags = f.read().splitlines()
        with open(a.pulls, encoding="utf-8") as f:
            pulls = json.load(f) if a.event == "push" else []
        with open(a.not_ancestor_tags, encoding="utf-8") as f:
            not_ancestor = f.read().splitlines()
        day_pulls = []
        if a.day_pulls:
            with open(a.day_pulls, encoding="utf-8") as f:
                day_pulls = json.load(f)
        result = plan(a.event, a.sha, tags, head_tags, pulls, a.bump, not_ancestor, day_pulls, a.repo)
    except (PlanError, OSError, ValueError, KeyError, TypeError) as e:
        print(f"release plan error: {e}", file=sys.stderr)
        return 1
    if result["release"] == "true":
        with open(a.notes, "w", encoding="utf-8") as f:
            f.write(notes(result["version"], a.sha, result["pr"], result["included"]))
    for k in ("release", "reason", "version", "bump", "check_sha"):
        if k in result:
            print(f"{k}={result[k]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
