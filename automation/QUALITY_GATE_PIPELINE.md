# Quality Gate Pipeline

## 1. Required gates

### Gate 0 — Specification integrity
- Validate requirement and acceptance IDs are unique.
- Validate all normative requirements map to acceptance criteria.
- Validate all P0/P1 acceptance criteria map to tests.
- Detect orphan tests and unapproved spec changes.
- Verify change request lists impacted acceptance IDs.

### Gate 1 — Static checks
- Formatting
- Lint
- Type checking
- Build
- Static analysis
- Dependency/license/security checks

### Gate 2 — Fast automated tests
- Unit tests
- Component tests
- Serialization/round-trip tests
- Security policy unit tests

### Gate 3 — Impacted acceptance tests
Run all tests mapped to impacted acceptance IDs plus regression dependencies.

### Gate 4 — Commit gate
All required local gates pass. No mandatory skipped test. Generate report. Only then allow commit.

### Gate 5 — Pull request / integration gate
Run full functional acceptance suite, broader platform checks, UI tests, and integration tests.

### Gate 6 — Release gate
Run complete suite including non-functional tests, platform matrix, packaging, install/upgrade, accessibility, security, performance, recovery, and visual review.

## 2. Commit enforcement

Use a repository-managed commit hook (e.g. pre-commit framework or Git hook installer) to invoke the single canonical quality-gate command.

The hook must fail closed:
- Missing test runner -> fail.
- Missing mapping file -> fail.
- Test execution error -> fail.
- Mandatory test skipped -> fail.
- Traceability validation error -> fail.
- Unapproved acceptance spec change -> fail.

A server-side protected branch/CI rule must independently enforce the same required checks. Local hooks alone are bypassable and are not sufficient.

## 3. Canonical commands

Define stable commands in the repository, for example:
- `./scripts/quality-gate spec`
- `./scripts/quality-gate fast`
- `./scripts/quality-gate impacted`
- `./scripts/quality-gate commit`
- `./scripts/quality-gate release`

Exact implementation depends on the chosen test/build stack. Agents must not invent different ad hoc gate commands.

## 4. Impact analysis

Each task/PR declares impacted requirement and acceptance IDs. The test runner resolves those IDs to test paths and runs them.

If impact analysis is uncertain, run the full relevant suite rather than a smaller subset.

## 5. Reports

Emit:
- `quality-report.json`
- `quality-report.md`
- JUnit-compatible test results
- screenshots and UI recordings where relevant
- benchmark artifacts
- security scan outputs

Report must include commit SHA or working-tree fingerprint, build configuration, OS version, hardware class, test IDs, status, duration, skipped/quarantined state, and failures.

## 6. Failure policy

- Any P0 failure blocks commit and release.
- Any impacted P1 failure blocks commit.
- Any P1 failure blocks release.
- Security/privacy/data-loss failure blocks all gates.
- Flaky tests must be fixed; quarantine is temporary and visible.
- No silent test retries that convert a failure into a pass without reporting the original failure.
