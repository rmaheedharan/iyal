# Test Mapping and Coverage Rules

## 1. Test pyramid

### Unit tests
Fast deterministic tests for:
- Markdown parsing/serialization
- Document operations
- Mermaid parser/model/serializer
- SVG sanitization and transformations
- AI tool schemas and permission policies
- Change-set diff/apply/revert
- Path and asset resolution

### Component/integration tests
- Rich editor operations against document model
- Diagram canvas interactions against semantic graph
- Workspace filesystem operations
- Provider adapter behavior with mocked services
- Autosave and conflict detection
- Git diff stability

### End-to-end acceptance tests
Run the application and exercise user journeys through accessible UI automation:
- First launch to saved document
- Edit document and reopen
- Create visual flowchart and verify Markdown
- AI proposal, reject, selective accept, undo
- Import safe/unsafe SVG
- External file modification conflict
- Offline editing

### Non-functional tests
- Performance benchmarks
- Memory/resource soak tests
- Security scans and adversarial fixtures
- Accessibility automation plus manual VoiceOver review
- Visual regression screenshots
- Fault injection and recovery
- Compatibility matrix

## 2. Traceability contract

Test names should include acceptance IDs, e.g.:
- `AC_DOC_006_save_reopen_preserves_semantics`
- `AC_DIAG_005_mermaid_round_trip_preserves_graph`
- `AC_AI_008_reject_proposal_leaves_document_unchanged`

A machine-readable mapping file must map:
`requirement_id -> acceptance_id -> test_id -> test_path -> gate_profile`

## 3. Coverage rules

- 100% of P0 acceptance criteria must map to automated tests unless explicitly approved as non-automatable with a compensating review.
- 100% of P1 criteria must map to tests before release.
- Every security, privacy, data-integrity, and destructive-operation criterion must have automated coverage where technically feasible.
- Line coverage is a diagnostic, not a substitute for behavioral acceptance coverage.
- Do not optimize solely for code coverage percentage.

## 4. Test data

Maintain versioned fixtures for:
- CommonMark and GFM
- Unsupported/unknown Markdown constructs
- Mermaid diagram types and edge cases
- Malformed Mermaid
- SVG safe and hostile samples
- Large documents and diagrams
- Unicode, RTL, emoji, long URLs, and unusual filenames
- External file modification and interrupted writes
- Malformed AI outputs and prompt-injection content

## 5. Determinism

- Unit and integration tests must not require live AI providers.
- Use recorded/mock provider responses for deterministic tests.
- Live provider smoke tests are optional and isolated from commit gates.
- Golden files must be reviewed when changed.
- Visual tests should control OS appearance, window size, font availability, and test data.

## 6. Manual-only criteria

If a criterion cannot be fully automated (e.g. subjective visual polish), define:
- What can be automated (layout bounds, contrast, clipping, accessibility tree).
- What requires human review.
- Required evidence.
- Reviewer role.
- Release gate status.

No criterion may be labeled "manual" merely because automation is inconvenient.

## Terminal acceptance coverage

- AC-TERM-001: PTY integration test; verify working directory.
- AC-TERM-002: UI end-to-end test with document in nested folder.
- AC-TERM-003: TUI compatibility test suite using representative full-screen terminal programs and a deterministic fixture TUI.
- AC-TERM-004: PTY resize integration test and screenshot/terminal-state assertions.
- AC-TERM-005: Multi-session process isolation test.
- AC-TERM-006: Hide/restore lifecycle test.
- AC-TERM-007: Detach/reattach end-to-end test.
- AC-TERM-008: Launch-profile test with present and missing executable.
- AC-TERM-009: UX accessibility/visual assertion.
- AC-TERM-010: Permission-policy unit and integration tests; assert no process spawn before approval.
- AC-TERM-011: Environment inspection test proving secrets are not inherited.
- AC-TERM-012: Filesystem/log inspection test proving no default transcript is persisted.
- AC-TERM-013: External file mutation integration test with open dirty document.
- AC-TERM-014: Process lifecycle integration test.
- AC-TERM-015: Terminal emulator interaction test for clipboard, selection, scrollback, search and TUI key handling.

Use a deterministic test executable rather than depending on Claude Code/OpenCode being installed in CI. Optional smoke tests may run against real installed tools on developer machines.


## Workspace state isolation coverage

| Acceptance ID | Required automated evidence |
|---|---|
| AC-WORK-008 | Filesystem snapshot before/after opening a clean workspace; assert no app-managed paths created |
| AC-WORK-009 | Git integration test running app-only workflows; assert `git status --porcelain` remains empty |
| AC-WORK-010 | Storage-location contract tests; assert writes route to app support/cache/temp/keychain adapters |
| AC-WORK-011 | Delete derived data, reopen, compare source file hashes and semantic content |
| AC-WORK-012 | Move/clone/relink integration tests; assert no in-repository identity marker |
| AC-WORK-013 | Save fault-injection matrix; verify last-valid-or-new-valid content and workspace cleanup |
| AC-WORK-014 | Clean repository test with no ignore rules and no test-side filtering |
| AC-WORK-015 | Upgrade/reinstall/cache-purge lifecycle test; verify workspace hashes remain unchanged |

These are P0 criteria. All eight must be automated in the commit/release quality gates. The tests must inspect the actual filesystem and Git status; they must not rely solely on mocks or source-code inspection.


## Engineering acceptance coverage

Engineering criteria in `implementation/QUALITY_ENGINEERING_PLAN.md` must be included in the canonical traceability catalog:

| Engineering ID | Required evidence | Gate |
|---|---|---|
| ENG-BOOT-001 | Clean checkout build in CI using documented prerequisites | PR |
| ENG-BOOT-002 | Contract test for canonical gate commands and exit codes | Commit |
| ENG-BOOT-003 | Validator tests for missing, duplicate, orphan and stale IDs | Commit |
| ENG-BOOT-004 | Hook integration test proving a deliberate failure blocks commit | Commit |
| ENG-BOOT-005 | Protected branch/required-check configuration evidence; deliberate failing CI test | PR |
| ENG-BOOT-006 | Test inventory checks proving mandatory tests are not skipped or silently disabled | Commit |
| ENG-BOOT-007 | JSON/Markdown quality report schema and required-field validation | Commit |
| ENG-BOOT-008 | Git status integration test proving build/test outputs stay outside the repository by default | Commit |
| ENG-BOOT-009 | Dependency inventory, license metadata and audit artifact validation | PR |
| ENG-BOOT-010 | Spec-change workflow test proving approval and traceability updates are required | Commit |

These IDs are P0 engineering requirements. They must be mapped to real automated tests before the quality gate is considered complete.

## GitHub macOS CI engineering coverage

| Engineering ID | Required evidence | Gate |
|---|---|---|
| ENG-GHA-001 | PR integration test demonstrates macOS workflow required and running | PR |
| ENG-GHA-002 | Log/report parser validates exact commit, runner and Xcode version | Commit/PR |
| ENG-GHA-003 | Workflow artifact verification for xcresult/log outputs | PR |
| ENG-GHA-004 | Protected branch configuration audit | Release/administrative |
| ENG-GHA-005 | Static workflow policy test rejects privileged PR triggers/secrets | Commit |
| ENG-GHA-006 | Runner/Xcode labels checked against accepted ADR | Commit |
| ENG-GHA-007 | Workflow config validation for timeout/concurrency/artifacts | Commit |
| ENG-GHA-008 | Budget/usage process documented and reviewed | Monthly/periodic governance |
