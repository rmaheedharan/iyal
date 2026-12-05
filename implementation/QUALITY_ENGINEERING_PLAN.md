# Quality Engineering Implementation Plan

## 1. Objective

Make acceptance criteria executable and enforce them before any commit. The quality system is product infrastructure, not optional developer tooling.

## 2. Three machine-checkable catalogs

Maintain:
1. **Requirements:** stable IDs, source location and priority.
2. **Acceptance criteria:** stable IDs, preconditions, action, observable result, priority and automation status.
3. **Tests:** test ID/name, path, framework, environment, fixtures and mapped AC/ENG IDs.

The validator detects duplicate/missing IDs; acceptance without a requirement; P0 criteria without automated coverage or approved alternative evidence; tests mapping to unknown/retired criteria; stale paths; and tests skipped/disabled/quarantined without approved metadata.

The reviewed mapping—not AI guesses—is the source of truth.

## 3. Engineering acceptance IDs

These cover developer tooling and are separate from user-facing product criteria.

| ID | Requirement | P0 evidence |
|---|---|---|
| ENG-BOOT-001 | Clean checkout builds using documented prerequisites | Clean CI build |
| ENG-BOOT-002 | One canonical quality-gate command exists | Command contract test |
| ENG-BOOT-003 | Spec IDs and test mappings are validated | Positive/negative validator tests |
| ENG-BOOT-004 | Deliberately failing required test blocks commit | Hook integration test |
| ENG-BOOT-005 | CI independently enforces required checks | Branch policy evidence |
| ENG-BOOT-006 | Required tests cannot be silently skipped | Test inventory/runner validation |
| ENG-BOOT-007 | Quality reports identify build, commit, environment and criterion status | Schema validation |
| ENG-BOOT-008 | Test outputs/DerivedData do not dirty repository by default | Git status test |
| ENG-BOOT-009 | Dependency inventory and license review are generated | Dependency audit |
| ENG-BOOT-010 | Acceptance changes require approval and traceability updates | Spec-change workflow test |

## 4. Canonical gate commands

Implement one entry point. Suggested contract:

```text
./scripts/quality-gate spec
./scripts/quality-gate static
./scripts/quality-gate unit
./scripts/quality-gate acceptance --ids AC-WORK-008,AC-DOC-001
./scripts/quality-gate impacted
./scripts/quality-gate commit
./scripts/quality-gate pr
./scripts/quality-gate release
```

Commands can use Swift, shell, Python or a combination, but one supported entry point exists. All subcommands return meaningful non-zero exit codes and emit a machine-readable report.

## 5. Commit gate

Commit is allowed only when:
- Working tree/spec integrity is valid.
- Acceptance mapping validates.
- Static analysis, formatting, lint and build checks pass.
- Unit/component tests pass.
- Impacted acceptance tests pass.
- Relevant serialization/round-trip tests pass.
- Security checks pass.
- No mandatory test is skipped.
- No unapproved quarantine affects coverage.
- Quality report is emitted.
- UI changes have required screenshot/interactive review evidence.

P0 failure blocks all commits. Impacted P1 failure blocks the commit. Security, privacy, data loss and source corruption block all gates.

## 6. CI and branch protection

CI reruns authoritative checks on every pull request. Local hooks are bypassable; protected CI is the enforcement authority.

Require spec validator, build/static checks, unit/component suite, impacted acceptance suite, required integration suite, security/dependency checks, visual review status for UI changes and no mandatory skipped tests.

Do not accept an agent's claim that tests passed without retained results.

## 7. Determinism

- Use fake AI providers and recorded structured responses.
- No live provider account/network in commit gate.
- Use deterministic fake PTY/TUI programs for terminal CI.
- Use committed Markdown/Mermaid/SVG fixtures.
- Keep external service smoke tests opt-in and separate.
- Pin renderer/parser versions for golden tests.
- Control test locale, time zone, fonts and display scale where relevant.

## 8. Test layers

- **Unit:** pure models, serializers, parsers, path validation, schema validation, capability negotiation, terminal state.
- **Component:** editor operations, diagram interactions, change sets, workspace services, provider mocks and PTY contracts.
- **Integration:** real filesystem, Git repos, app-owned state, SQLite rebuild, external process writes, save conflicts and crash recovery.
- **UI acceptance:** menus, keyboard, focus, workspace flows, document/diagram edits, AI review, terminal lifecycle and preferences.
- **Non-functional:** accessibility, privacy/security, performance, large files, resource pressure, fault injection, format compatibility and upgrades.

## 9. Visual quality gate

For critical states:
- Capture actual application screenshots at fixed environment.
- Validate required visual states and layout invariants.
- Review real interactions, not screenshots alone.
- Compare against approved reference and design tokens.
- Record design critic findings with severity/evidence.
- Human approval for material visual changes and release-critical screens.

Pixel diff is a signal, not an absolute measure. Avoid brittle tests for harmless OS rendering variation.

## 10. Quarantine policy

A flaky test is not a pass. Quarantine requires named owner, linked issue, root cause, expiry, approval, affected acceptance IDs and compensating verification.

A quarantined P0 test means its criterion is not fully proven and blocks commit/release unless a specific approved alternative evidence path exists.

## 11. Quality report

Emit JSON and Markdown with commit SHA or working-tree fingerprint, build config, OS/toolchain, hardware class where relevant, acceptance/test IDs, status, durations, skip/quarantine state, failure diagnostics, screenshot/recording/benchmark references, security scan status, and human review status.

## 12. No self-approval

An implementation agent cannot change criteria, delete/skip tests, weaken gates or approve its own exception to make a failing change pass.


## 13. Team governance engineering acceptance criteria

| ID | Requirement | Required evidence |
|---|---|---|
| ENG-TEAM-001 | The seven named specialist role definitions are versioned in project `.claude/agents/` | Definition/schema validation and team-start roster confirmation |
| ENG-TEAM-002 | Each new interactive session can reconstruct the team from durable project state | Session-start checklist and handoff reconciliation |
| ENG-TEAM-003 | Developers cannot self-approve; independent reviewers are required by risk tier | PR/review workflow evidence |
| ENG-TEAM-004 | Acceptance verification is independent from feature implementation | Test report and ownership trace |
| ENG-TEAM-005 | Requirement/acceptance changes require human approval | Spec-change review record |
| ENG-TEAM-006 | Task completion requires mapped tests, review results and acceptance evidence | Definition-of-done validation |
| ENG-TEAM-007 | Team ownership prevents concurrent edits to shared contracts/files | Task assignment and ownership check |
| ENG-TEAM-008 | Session close persists board, decision log and handoff accurately | Session handoff checklist |

These governance criteria must be included in the traceability catalogue. Do not use an agent's self-reported status as sole evidence.

## 14. GitHub-hosted macOS runner requirements

GitHub macOS workflow requirements are mandatory engineering quality infrastructure:

| ID | Requirement | Required evidence |
|---|---|---|
| ENG-GHA-001 | Xcode build/test runs on a GitHub-hosted macOS runner for PRs | Required status check and successful workflow run |
| ENG-GHA-002 | Workflow validates and reports its exact commit SHA, runner OS/architecture and Xcode version | Logs and result artifact |
| ENG-GHA-003 | Xcode test results and diagnostic logs are retained as workflow artifacts | Artifact presence and retention check |
| ENG-GHA-004 | Main branch protection requires the validated macOS CI check | Branch protection configuration evidence |
| ENG-GHA-005 | Routine PR workflow uses least-privilege token permissions and no signing/provider secrets | Workflow permission/security review |
| ENG-GHA-006 | Runner labels and Xcode selection are explicit and revalidated during toolchain upgrades | Accepted ADR and workflow review |
| ENG-GHA-007 | Workflow timeouts, concurrency cancellation and artifact retention are configured | Workflow tests/configuration inspection |
| ENG-GHA-008 | Cost is monitored and high-cost suites are scheduled/manual where appropriate | Actions usage review and budget alert |

All ENG-GHA criteria are required before M1 feature work can proceed under the full commit/PR governance model. The workflow template is not itself evidence; it must run successfully against the actual project and scheme.
