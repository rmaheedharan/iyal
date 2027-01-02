"""Shared helpers for test_neg_static and its split parts (no tests here)."""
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


BASE_STEPS = wf().split("steps:\n")[1]
MSG = "${{ github.event.head_commit.message }}"


def _tok(i):
    return "gh" + "p_" + ("%02d" % i) + "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789"[:34]
