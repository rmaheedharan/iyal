# Acceptance Governance and Quality Gates

**Status:** Mandatory engineering policy  
**Applies to:** Every code, configuration, dependency, UX, document-format, and infrastructure change.

## 1. Governing rule

No change may be committed unless all required pre-commit acceptance gates pass.

No release may be published unless the complete release acceptance suite passes.

Acceptance criteria are approved product specifications and are the primary source from which automated tests are derived. Tests must not be weakened, deleted, skipped, or rewritten merely to make an implementation pass.

## 2. Source-of-truth hierarchy

1. Approved product requirements and UX specifications.
2. Approved acceptance specifications in `acceptance/`.
3. Approved architecture decision records.
4. Automated tests generated from or explicitly mapped to those specifications.
5. Implementation.

If implementation and specification disagree, implementation must change or a formal specification change must be approved. Tests must not silently redefine the product.

## 3. Requirement identity and traceability

Every normative requirement must have a stable unique ID:
- `FR-...` functional requirement
- `NFR-...` non-functional requirement
- `UX-...` interaction/visual requirement
- `SEC-...` security/privacy requirement
- `COMP-...` compatibility/data-integrity requirement
- `REL-...` reliability/recovery requirement

Every acceptance criterion must have a stable `AC-...` ID and map to one or more requirement IDs.

Every automated test must include the acceptance ID in its name, metadata, or test annotation. Every requirement must have:
- At least one acceptance criterion.
- At least one automated test where automation is feasible.
- A documented reason and compensating manual review where automation is not feasible.

No orphan acceptance criteria or tests are allowed.

## 4. Change workflow

### Before implementation
1. Agent identifies impacted requirements and acceptance IDs.
2. Agent reads the approved specification.
3. Agent proposes new/changed acceptance criteria if the behavior is not covered.
4. Product/spec owner approves normative changes.
5. Tests are added or updated before or alongside implementation.

### During implementation
1. Run focused unit and component tests.
2. Run impacted acceptance tests.
3. Run regression tests for affected contracts.
4. Run static analysis, formatting, security and dependency checks.
5. Capture UI evidence for visual changes.

### Before commit
The local commit gate must:
- Verify working tree and change scope.
- Verify requirement-to-test traceability.
- Run all mandatory fast tests.
- Run impacted functional acceptance tests.
- Run document/diagram round-trip tests where applicable.
- Run lint, type checking, build and static analysis.
- Reject skipped, quarantined, or disabled mandatory tests.
- Reject unapproved changes to acceptance specifications.
- Produce a machine-readable quality report.
- Exit non-zero on any failure.

A developer may not use `--no-verify` or equivalent bypass for normal work. Emergency bypass requires explicit human approval, a recorded reason, and a tracked remediation issue. The default policy is no bypass.

### Before release
Run the complete release suite, including:
- All functional acceptance tests.
- Full regression suite.
- Supported Markdown/GitHub compatibility tests.
- Mermaid rendering and serialization compatibility tests.
- SVG security and fidelity tests.
- Accessibility checks.
- Security and privacy tests.
- Performance and resource tests.
- Recovery and data-integrity tests.
- Platform/device matrix tests.
- Visual regression review.
- Packaging, signing, notarization and installation/upgrade tests as applicable.

## 5. Test classification

- **P0 / Blocking:** Failure blocks commit or release according to the gate profile.
- **P1 / Required:** Must pass before release; impacted tests run before commit.
- **P2 / Advisory:** Tracked and evaluated; cannot be used to conceal P0/P1 failures.

Flaky tests are not acceptable as a permanent state. Quarantine requires an owner, issue, reason, expiry date, and approval. Quarantined tests do not count as passing coverage.

## 6. Evidence and auditability

Each CI/pre-commit run should produce:
- Commit/change identifier.
- Build and test environment.
- Acceptance IDs executed.
- Pass/fail/skip counts.
- Skipped or quarantined test details.
- Logs and failure artifacts.
- Screenshots/video for UI failures where possible.
- Performance measurements.
- Traceability coverage.
- Final gate decision.

Keep reports as CI artifacts. Local reports must be written outside the source repository by default (for example, a temporary directory or OS-standard developer cache location). Do not require a project-local ignore entry for quality-gate output.

## 7. Specification change control

Acceptance criteria are version-controlled product artifacts.

Changing an acceptance criterion requires:
- Reason and user impact.
- Before/after wording.
- Affected requirement IDs and tests.
- Compatibility implications.
- Approval from the designated product/spec owner.

An agent may propose a change but cannot approve its own change to normative acceptance criteria.

## 8. Definition of done

A change is done only when:
- Approved acceptance criteria are satisfied.
- Automated tests pass.
- Traceability is complete.
- No mandatory test is skipped.
- No unresolved P0/P1 defect remains.
- UI evidence is reviewed for visual changes.
- Documentation and test fixtures are updated.
- The mandatory commit gate passes.


## 9. Engineering acceptance criteria

In addition to user-facing `AC-*` criteria, the implementation blueprint defines `ENG-BOOT-*` engineering acceptance criteria for repository bootstrap, traceability, quality-gate enforcement, CI, and reports. These criteria are maintained in `implementation/QUALITY_ENGINEERING_PLAN.md` and must be included in the same machine-readable traceability catalog. They are mandatory build-system requirements, not substitutes for product acceptance criteria.
