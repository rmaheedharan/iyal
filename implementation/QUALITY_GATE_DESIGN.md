# Quality Gate Design

**Task:** M0-08 (Arul synthesis). Implementation is M0-09 and M0-10.
**Status:** PROPOSED. This is a design, not an implementation. Nothing in this file is active yet.
**Date:** 2026-12-06
**Inputs:**
- `automation/QUALITY_GATE_PIPELINE.md`, `automation/COMMIT_POLICY.md`, `acceptance/ACCEPTANCE_GOVERNANCE.md`
- `implementation/QUALITY_ENGINEERING_PLAN.md`, `execution/GITHUB_MACOS_RUNNER_STRATEGY.md`
- Audit reports in `implementation/audit/`:
  - M0-07 (Iniya), sections 5–7
  - M0-05 (Vignesh): VG-01 to VG-07, VG-26
  - M0-06 (Yazhini): YZ-05 to YZ-07
  - M0-05b and M0-06b reconciliations

**Approval checkpoint:** items marked **[HUMAN]** are reserved for the product owner and listed in `implementation/audit/M0-16-HUMAN-DECISION-PACK.md`. M0-09 cannot be committed until the Tier A items are answered: D-items for VG-01, VG-06, VG-07 and YZ-05.

---

## 1. Design principles

1. **There is one entry point:** `./scripts/quality-gate <mode>`. The hook, CI and agents all call it. Ad hoc gate commands are not allowed.
2. **Fail closed.** These all produce a non-zero exit and BLOCK, never a pass:
   - a missing tool, runner, mapping, catalogue or fixture
   - a required test that did not run
   - a report that fails its own schema
3. **CI is the authority, and the local hook is a convenience.** A local hook can be bypassed, for example with `git commit -n` or `-c core.hooksPath=` (VG-02, YZ-05). The protected-branch ruleset and the required checks are what actually enforce the policy.
4. **`NOT_RUN` is never `PASS`.** Every result is tagged with the environment it ran in. A criterion that cannot run in the current environment is reported as `NOT_RUN(env)` or `DEFERRED_TO_CI` and does not count toward coverage (IN-14, VG-01).
5. **The gate cannot approve its own weakening.** Changes to these paths require CODEOWNERS review by the human owner, enforced by the ruleset (VG-02, YZ-05):
   - `scripts/quality-gate*`, `spec/**`, `acceptance/**`, `.githooks/**`, `.github/**`, `.claude/**`
6. **Hygiene.**
   - Reports, DerivedData and temporary output go outside the repository, to `${XDG_CACHE_HOME:-~/Library/Caches}/iyal-dev/quality/<sha>/`, or `$RUNNER_TEMP` in CI.
   - The gate checks `git status --porcelain --ignored` before and after it runs (ENG-BOOT-008).
   - No `.gitignore` rule is introduced to hide output.

## 2. Gate profiles by environment (resolves VG-01 / IN-14, subject to [HUMAN] D-item)

The team is cloud-first, but Xcode exists only on macOS. The gate therefore has **profiles**, not hidden degradation.

| Environment | Detected by | Runs | Reports as `DEFERRED_TO_CI` |
|---|---|---|---|
| `linux-portable` (cloud) | `uname -s` = Linux | `spec`; `static` (portable packages, secret scan, workflow lint, protected-path check); `unit` (portable Swift packages; Python validator tests) | Xcode build, AppKit/SwiftUI unit tests, XCUITest |
| `macos-local` | Darwin and Xcode present | Everything in linux-portable, plus the Xcode build and macOS unit tests | XCUITest/acceptance tiers marked `macos-hosted` only |
| `macos-hosted` (GitHub Actions) | `CI=true` and `RUNNER_OS=macOS` | Full `pr` profile | nothing; any `NOT_RUN` required test is a failure |

**Rule (needs human approval as part of D-item VG-01):** a `commit` in `linux-portable` may ALLOW when all locally runnable checks pass. The report lists every `DEFERRED_TO_CI` criterion. Merging to `main` is blocked until the `pr` profile passes on `macos-hosted` for the exact head SHA.

Some checks are never deferrable because they are cheap and their damage is irreversible once pushed (YZ, M0-06b answer 4):
- secret scan of the staged diff
- workflow-policy lint
- protected-path change detection
- the hook-installed check

## 3. Modes and exact commands

```sh
./scripts/quality-gate spec                  # Gate 0: spec/traceability integrity (< 10 s)
./scripts/quality-gate static                # Gate 1: format, lint, build, analysis, secret scan, workflow lint
./scripts/quality-gate unit                  # Gate 2: unit/component/round-trip/security-policy tests
./scripts/quality-gate acceptance --ids AC-DOC-006,AC-WORK-008
./scripts/quality-gate impacted [--base origin/main]   # Gate 3
./scripts/quality-gate commit                # Gate 4: invoked by .githooks/pre-commit
./scripts/quality-gate pr                    # Gate 5: CI authority on macos-hosted + linux job
./scripts/quality-gate release               # Gate 6: full release gate (protected environment)
./scripts/quality-gate selftest              # runs the gate's own negative controls (section 6)
./scripts/install-hooks                      # sets core.hooksPath=.githooks; verifies, never silently skips
```

The mode matrix (what each mode must run, the environment and the output) is adopted from M0-07 §6.1 without change.

**Exit codes** (proposed in M0-07; each has a contract test, ENG-BOOT-002):

| Code | Meaning |
|---|---|
| 0 | ALLOW |
| 2 | Usage error |
| 10 | Spec/traceability failure |
| 11 | Static failure |
| 12 | Unit failure |
| 13 | Acceptance failure |
| 14 | Skip or quarantine violation |
| 15 | Unapproved spec change |
| 16 | Environment or tool missing (fail closed) |
| 17 | Report schema failure |

## 4. Implementation choices (technical recommendations; team authority)

| Component | Recommendation | Rationale |
|---|---|---|
| `scripts/quality-gate` | POSIX `bash` dispatcher with `set -euo pipefail` | Same entry point on Linux and macOS; no install step. |
| Spec validator and report writer | **Python 3.11+, standard library only** (`tomllib`, `json`, `hashlib`) under `tooling/spec/` | Runs in every cloud image and on macOS runners without Xcode. Needs no third-party dependency, so it doesn't trigger the major-dependency rule. |
| Machine catalogue format | **TOML** (`spec/*.toml`), parsed with stdlib `tomllib` | **Deviation from M0-07 §5.2, which proposed YAML.** TOML keeps comments and reviewable diffs and avoids a PyYAML dependency. The schema fields and validator rules are otherwise exactly as in M0-07 §5.3–5.5. *Iniya to confirm.* |
| Portable Swift tests | `swift test` on packages declared Linux-buildable (VG-16, P1) | Allows the `unit` profile in cloud. |
| macOS build and tests | `xcodebuild test … -resultBundlePath $RUNNER_TEMP/…` with `CODE_SIGNING_ALLOWED=NO` | From the CI template, hardened as in section 5. |
| Skip detection | Parse JUnit and `xcresulttool` output and compare executed tests with the expected inventory (V-SKP-001…004, VG-05) | xcodebuild exits 0 on skipped tests, so the exit code alone is insufficient. |
| Secret scan | `gitleaks` or an equivalent, pinned by checksum. **[HUMAN] dependency approval** if it is a third-party binary; fallback is a stdlib regex scanner. | YZ-06 |
| Workflow lint | `actionlint`, pinned by checksum, plus a stdlib policy check: no `pull_request_target`, no `secrets.*` in PR jobs, all `uses:` SHA-pinned | YZ-07 |

## 5. CI workflow and branch checks

**Workflow** `.github/workflows/quality.yml`, created only after the Xcode project and scheme exist (M0-17). It is the template from `execution/github-actions/` with the fixes listed in M0-07 §6.4, VG-04 and YZ-07:

- Every `uses:` is pinned to a reviewed commit SHA.
- `actions/checkout` sets `persist-credentials: false`.
- Top-level `permissions: contents: read`. No job receives secrets, and no repository or organization secrets exist (YZ-06).
- Triggers are `pull_request` and `push` to `main`. `pull_request_target` is never used. `workflow_dispatch` has no free-form inputs.
- `cancel-in-progress` applies only to PR refs, never to `main`.
- Xcode is selected explicitly (`sudo xcode-select -s /Applications/Xcode_<pinned>.app`) and recorded.
- Packages resolve only from the committed `Package.resolved` (`-onlyUsePackageVersionsFromResolvedFile`), with no skip-validation flags.
- The steps call `./scripts/quality-gate pr`, not raw `xcodebuild`.
- After the run, the workflow asserts that `git status --porcelain --ignored` is clean.
- Artifacts uploaded: `quality-report.json` and `.md`, JUnit, `.xcresult`, `xcodebuild.log`. Retention is 14 days.

**Jobs, which become the required status checks:**
1. `gate / linux-portable` on `ubuntu-latest`, pinned image: `spec`, `static` (portable), `unit` (portable).
2. `gate / macos` on the label decided in TD-019: the full `pr` profile.
3. `gate / decision`: a final job with `needs: [1, 2]` and `if: always()`. It fails unless both jobs succeeded. This is the **only** check name required by branch protection, so a renamed or path-skipped job cannot leave a dangling requirement that silently passes.

**Ruleset on `main`.** This is a GitHub settings change, so the human applies it. The review model was decided by the owner on 2026-12-06 (D-09b, REVIEW-001).
- Pull requests are required. **Required approvals: 0. "Require review from Code Owners": ON.**
  - A PR that touches any path listed in `.github/CODEOWNERS` cannot merge without the human owner's approval.
  - Every other PR may be merged by the bot `mahee-agent` once the required check passes. The independent agent review it needs is described below.
  - This scoped behaviour is based on GitHub's rulesets documentation plus user reports. **Verify it on the first PRs**:
    - (a) A PR touching only `Packages/**` merges without the owner.
    - (b) A PR touching `acceptance/**` is blocked until the owner approves.
- Required status check `gate / decision`, strict (branch up to date). This is added once the workflow exists (M0-10).
- No bypass actors, including the owner. Force pushes and deletions are blocked.
- `CODEOWNERS` must exist on `main` before relying on this rule. With no `CODEOWNERS` file, the code-owner rule gates nothing.

**What needs the owner's review.** The proposed `.github/CODEOWNERS`, owner `@rmaheedharan`, maps the human-reserved authority in `team/TEAM_CHARTER.md` §3 to file paths:

| Area (charter §3 reason) | Paths |
|---|---|
| Requirements and acceptance criteria; immutability of approved wording | `product/**`, `acceptance/**`, `qa/**`, `spec/requirements*`, `spec/acceptance*`, `spec/approv*` |
| Quality gate cannot weaken itself; test-count baseline, quarantine, waivers | `scripts/quality-gate*`, `tooling/spec/**`, `.githooks/**`, `spec/gate-profiles*`, `spec/quarantine*`, `spec/waivers*`, `spec/baseline*` |
| CI, secrets boundary, ruleset inputs | `.github/**` (includes `CODEOWNERS` itself) |
| Agent permissions and team governance | `.claude/**`, `CLAUDE.md`, `team/**`, `automation/**` |
| Architecture decisions (ADR acceptance), file-format contract | `architecture/**` |
| Security and permission defaults | `**/*.entitlements`, `**/Info.plist`, `**/PrivacyInfo.xcprivacy` |
| Major dependency choices | `**/Package.swift`, `**/Package.resolved`, `**/package.json`, `**/package-lock.json`, vendored JS under `**/Vendor/**` |
| Licence and security policy | `LICENSE*`, `NOTICE*`, `SECURITY.md` |

**What does not need the owner's review:**
- Production Swift, tests and fixtures under `Apps/**`, `Packages/**` and `Tests/**`.
- `ux/**`, `design-system/**`, `implementation/**` and `project/**`.

These merge without the owner after:
- `gate / decision` passes; and
- the independent agent review required by charter §4–§7 is recorded on the PR. Vignesh and/or Yazhini are required for P0 data, persistence, AI, terminal and security changes; Iniya is required for acceptance behaviour. The developer who authored the change never counts as its reviewer.

**Escalation rule.** Some changes fall under charter §3 even though they are in an un-owned path. Examples: a security or privacy default set in Swift code, a destructive migration, or a material departure from native Mac conventions. Arul or any reviewer then applies the label `needs-human-review`, and the bot does not merge while that label is present.

Enforcement of this rule is procedural in M0. **Proposed for M0-10:** a small required job that fails while the label is present, so the rule is enforced rather than honour-based.

**Repository visibility:** `rmaheedharan/iyal` is **public** (checked 2026-12-06 with an unauthenticated API call returning HTTP 200). Branch protection and rulesets are available on the free plan. Fork PRs receive no secrets under `pull_request`, which is consistent with the no-secrets policy. The licence and the confidentiality of the handoff are [HUMAN] items.

## 6. Acceptance-to-test mapping

Adopted from M0-07 §5 with the TOML substitution:

- `spec/requirements.toml`: requirement IDs. **Blocked:** none exist yet (IN-01 / PM-01 / VG-06). Kaviya's Appendix A in M0-01 is the proposed register, and it needs [HUMAN] approval.
- `spec/acceptance.toml`: 92 `AC-*` and 26 `ENG-*` criteria. Each carries `text_sha256` of the approved prose, `requirement_ids`, `priority`, `automation.class` and `environments`.
- `spec/tests.toml`: a reviewed test→criteria map. The extractor checks it both ways against `// covers: AC-…` markers or Swift Testing tags.
- `spec/waivers.toml`, `spec/quarantine.toml`, `spec/approvals.toml` and `spec/approvers.toml`. `approvers.toml` lists only humans, never agents.
- Validator error codes V-ID, V-REQ, V-PRI, V-TST, V-SKP, V-QUA, V-SPC, V-WVR, V-FIX, V-GATE and V-RPT, as in M0-07 §5.5. Each code has a negative fixture under `Tests/Fixtures/Spec/bad-*` (ENG-BOOT-003).

## 7. Deliberately failing test demonstration

Follows M0-07 §6.2, which is adopted in full. In summary:

**Local:**
1. Fresh clone with hooks installed; record H0.
2. Stage a `gate-selftest/deliberate-failure` change, then run `git commit`.
3. Expected: a non-zero exit, `HEAD == H0`, the change still staged, and a report showing `decision: BLOCK, exit_code: 13`.
4. **Positive control:** revert the failure, commit, and confirm `ALLOW`.
5. **Fail-closed controls:** a missing mapping file, a missing runner, a skipped required test, and an AC hash change without a ledger entry. Each blocks with its own exit code.

**CI:**
1. Make the same failing change in a clone *without* the hook. This simulates a bypass without using `--no-verify`.
2. Push it to `gate-demo/<date>` and open a PR.
3. Expected: `gate / decision` is red, `mergeStateStatus: BLOCKED` and the merge is refused.
4. Evidence: run URL, SHA, and the ruleset JSON (`enforce_admins`, required check names).
5. Positive control: push the fix, the checks go green on the new SHA, then close the PR unmerged.

**Bootstrap exception (VG-07, [HUMAN]):** the commits that *introduce* the gate cannot be gated by it. Proposal:
- A single recorded exception in `project/DECISION_LOG.md` covers only the commit series on branch `m0/quality-gate`, up to the first commit where `./scripts/quality-gate commit` exists and passes.
- From that commit on, the gate gates itself.
- The PR that introduces it is reviewed by Vignesh and Yazhini and approved by the human code owner.

## 8. Quality report schema

The required fields are as listed in M0-07 §6.5:
- `schema_version`, `mode`, `decision`, `exit_code`, `commit_sha` or `worktree_fingerprint`, `base_ref`
- `environment` (os, arch, xcode, swift, runner_label, hardware_class), `started_at`, `duration_s`
- `results[]`: `{id, kind, status ∈ PASS|FAIL|BLOCKED|NOT_RUN|DEFERRED_TO_CI|SKIPPED|QUARANTINED|WAIVED, test_ids[], evidence[]}`
- `counts`, `skipped[]`, `quarantined[]`, `deferred[]`, `coverage {ac_total, ac_with_required_tests, unmapped[]}`
- `spec_change_check`, `git_status_before`, `git_status_after`, `security_scan`, `human_review`, `artifacts[] {path, sha256}`

The schema lives at `spec/schema/quality-report.schema.json`. It is validated with a stdlib-only checker (V-RPT-001), and every mode emits both JSON and Markdown.

## 9. Agent-side enforcement (YZ-05 local part, VG-26; [HUMAN] approval required because it changes `.claude/settings.json`)

**Proposed, not applied.** Applying it requires the product owner's approval:
- `permissions.deny` covering `Bash(git commit*--no-verify*)`, `Bash(git commit*-n *)`, `Bash(git*core.hooksPath*)`, `Bash(git push*--force*)`, and Edit/Write on `acceptance/**`, `spec/approv*`, `.githooks/**`, `scripts/quality-gate*`, `.github/workflows/**` and `.claude/**` for non-owner roles.
- A `PreToolUse` hook script that rejects the same patterns robustly. Deny globs alone can be evaded by argument reordering.
- Reviewer roles (Vignesh, Yazhini) get a Bash allowlist limited to read-only commands, so their read-only status is enforced rather than honour-based.

## 10. Owners

| Item | Owner | Independent verifier |
|---|---|---|
| `scripts/quality-gate`, validator, report writer (M0-09) | Arul, with Karthik input | Iniya (M0-09T tests); Vignesh review |
| Hook installer and CI workflow (M0-10) | Arul, with Aravind for the Xcode steps | Iniya (demonstration); Yazhini (workflow security) |
| Catalogue population (M0-14) | Kaviya, with Iniya | Iniya, via the validator |
| Ruleset, settings and deny rules | **Human product owner** | Yazhini, by reading the ruleset JSON |

Per VG-24/25 the gate author (Arul) does not verify the gate. Iniya does.
