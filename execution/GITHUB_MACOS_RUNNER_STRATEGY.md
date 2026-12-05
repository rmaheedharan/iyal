# GitHub-Hosted macOS Runner Strategy

**Status:** Binding execution policy  
**Primary Mac CI:** GitHub-hosted macOS standard runner  
**Default:** `macos-26` (Apple Silicon) after the Xcode project and scheme are established  
**Fallback:** Personal Mac only for checks GitHub-hosted runners cannot perform

## 1. Objective

GitHub-hosted macOS runners are the team's primary automated Mac build/test environment. Claude Cloud performs development and orchestration; GitHub Actions runs reproducible macOS validation on ephemeral GitHub-managed macOS virtual machines; the user's personal Mac is reserved for special local validation.

The personal Mac must not be used for routine builds when the GitHub macOS workflow can do the job.

## 2. Three-environment model

| Environment | Role | Examples |
|---|---|---|
| Claude Cloud | Primary development and orchestration | Planning, design specs, source code, portable tests, review, PRs |
| GitHub-hosted macOS runner | Automated Mac CI | Xcode build/test, Swift package tests, macOS integration/UI test suites supported by the runner, OS/architecture matrix |
| Personal Mac | On-demand special validation | Interactive UX review, VoiceOver/manual accessibility, local hardware/device behavior, local Keychain/bookmark behavior, debugging that needs the user's actual environment |

A GitHub-hosted macOS runner is an ephemeral CI machine, not a persistent interactive desktop or a long-lived Claude agent. It is started for a workflow job and disposed of afterwards. Do not use it as the long-term development workspace.

## 3. Current standard runner options

As checked against GitHub's official documentation on 2026-12-05:

| Workflow label | OS/architecture | CPU/RAM | Recommended use |
|---|---|---:|---|
| `macos-26` | macOS 26 / Apple Silicon M1 | 3 CPU / 7 GB | Primary arm64 build/test |
| `macos-15` | macOS 15 / Apple Silicon M1 | 3 CPU / 7 GB | Compatibility test where OS support requires it |
| `macos-26-intel` | macOS 26 / Intel | 4 CPU / 14 GB | Optional Intel compatibility test |
| `macos-15-intel` | macOS 15 / Intel | 4 CPU / 14 GB | Optional older OS / Intel compatibility test |

GitHub changes runner images and labels. Before modifying workflows, confirm the current supported labels and installed Xcode versions from:
- https://docs.github.com/en/actions/reference/runners/github-hosted-runners
- https://github.com/actions/runner-images

Do not use `macos-latest` for a critical release gate without a deliberate policy. Prefer an explicit OS label to reduce surprise from image migration. Pin the Xcode version in workflow configuration or select it explicitly with `xcode-select` after confirming it is installed.

## 4. Which checks run where

### Required on each pull request
- Swift formatting/lint/static checks
- Swift package unit tests where supported
- Xcode build for the macOS target
- macOS unit and integration tests
- Acceptance tests that can run reliably in a GitHub-hosted macOS environment
- Workspace cleanliness checks, proving runtime-created data stays outside the fixture repository
- Upload Xcode result bundles and logs as workflow artifacts
- Fail the required GitHub check if any mandatory test fails

### Nightly or scheduled
- OS compatibility matrix (for example, macOS 15 and macOS 26 if those are within the supported deployment range)
- Intel architecture job only if Intel support is part of the product's accepted support policy
- Longer integration/performance tests
- Full terminal PTY/TUI suite where deterministic on hosted runners
- Dependency/security scans

### Manual workflow dispatch
- Re-running a specific Mac test suite
- Diagnostic build for a particular branch
- Non-release packaging smoke test
- Optional extended compatibility matrix

Do not make release signing, notarization, publishing or destructive migrations automatic simply because a workflow can be dispatched.

## 5. Workflow security and permissions

- `GITHUB_TOKEN` must use least privilege. Build/test workflows normally need only `contents: read`.
- Do not use `pull_request_target` to check out and execute untrusted pull-request code with privileged secrets.
- Do not expose signing keys, notarization credentials, provider API keys or production secrets to normal pull-request jobs.
- Signing/notarization uses a separate protected GitHub Environment with required human approval and narrowly scoped secrets.
- Do not let a feature branch modify workflow permissions or bypass protected branch requirements.
- Pin third-party GitHub Actions to reviewed immutable commit SHAs before production use; document the upstream version in comments.
- Never upload personal workspace contents, API keys, certificates or unrelated local data as artifacts.
- Use ephemeral runner storage for temporary builds; upload only approved logs, test reports and result bundles.

## 6. Branch protection and merge requirements

Once the Xcode target and workflow are established:
- Protect `main`.
- Require pull request review.
- Require the macOS CI status check.
- Require the canonical spec/traceability and platform-independent quality checks.
- Require the required acceptance-test check.
- Require code-owner/reviewer approval under the team's independent review policy.
- Prevent force-push and deletion of `main`.
- Do not allow admin bypass as the routine team workflow.

A PR must not be merged merely because a GitHub workflow is green if the review, acceptance, or product-specific gates are missing.

## 7. Cost controls

GitHub currently lists standard macOS runner usage at USD $0.062 per minute. For private repositories, the calculated compute cost draws from included compute usage and is billed after that allowance is consumed. Standard GitHub-hosted runners for public repositories are listed as free and unlimited. Check current billing terms before enabling high-frequency jobs.

Cost controls:
- Run required PR validation once per commit, not on every internal agent message.
- Use workflow concurrency groups to cancel obsolete runs for the same PR/branch.
- Keep quick tests before longer macOS suites.
- Use path-aware job planning only if required status checks still report a decisive result; avoid skipped required checks that leave PRs blocked.
- Run expensive performance/compatibility suites nightly or manually.
- Avoid larger macOS runners unless profiling shows standard runners are insufficient.
- Set timeouts and artifact retention.
- Monitor Actions usage/billing and configure a budget alert.

Example at current standard rate (before any included usage): a 20-minute macOS job is approximately USD $1.24; a 30-minute job is approximately USD $1.86. GitHub rounds each job's minutes to the next whole minute. Actual billed cost depends on the account's included compute allowance, plan and current billing rules.

## 8. Team workflow

1. Aravind or Karthik pushes a task branch and opens/updates a PR.
2. GitHub Actions automatically schedules the macOS runner workflow.
3. Arul monitors the required workflow result and makes the logs/result bundle available to the team.
4. If the build/test fails, the owning developer diagnoses and fixes in cloud.
5. Vignesh and Yazhini independently review applicable changes.
6. Iniya verifies user-facing acceptance behavior and test evidence.
7. The PR is eligible for merge only when all required gates pass.

A workflow result is tied to the exact commit SHA. A later code change invalidates prior results for that commit.

## 9. When to use the personal Mac

Use the personal Mac only if:
- The test requires interactive human judgment or direct manipulation that is not automated.
- A target Mac hardware/device behavior must be verified.
- A local-only credential, Keychain, security-scoped bookmark or OS setting must be inspected.
- The current GitHub runner image lacks a required supported tool or capability.
- The bug is environment-specific and cannot be reproduced on a clean hosted runner.
- A release task explicitly requires a separately approved local identity or certificate.

When personal Mac work is required, create an entry in `project/MAC_RUNNER_QUEUE.md` with the tested branch and commit SHA, exact steps and expected evidence. Do not duplicate routine CI work on the personal Mac.

## 10. Workflow bootstrap and maintenance

The repository does not yet have a finalized Xcode project/scheme at handoff time. Therefore:
- Keep the example workflow in `execution/github-actions/MACOS_CI_WORKFLOW_TEMPLATE.yml`.
- Do not install it as an active required workflow until the Xcode project and scheme are established.
- During M0, Aravind and Tess must adapt and validate it against the actual project.
- After it passes on a test branch, add it under `.github/workflows/`, make its status check required, and record the exact check name in `QUALITY_GATE_PIPELINE.md` and `QUALITY_ENGINEERING_PLAN.md`.
- Revalidate runner labels/Xcode versions during planned toolchain upgrades.

## 11. Official references

Checked 2026-12-05:
- GitHub-hosted runners: https://docs.github.com/en/actions/reference/runners/github-hosted-runners
- Actions billing: https://docs.github.com/en/billing/concepts/product-billing/github-actions
- Actions limits: https://docs.github.com/en/actions/reference/limits
- Runner image inventory: https://github.com/actions/runner-images

The authoritative docs may change; always re-check before changing production workflow labels, costs or supported capabilities.
