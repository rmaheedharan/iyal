# Open Technical Decisions and Spike Register

**Purpose:** Prevent hidden implementation decisions. Each item closes through evidence, an ADR and required human approval.

## 1. Decision states

- **Open:** no approved decision.
- **Spike in progress:** evidence collection underway.
- **Proposed:** recommendation submitted, awaiting approval.
- **Accepted:** binding ADR exists.
- **Deferred:** postponed with rationale and revisit trigger.
- **Rejected:** not used; reason recorded.

A proposed candidate in this handoff is not an accepted technology.

## 2. Priority decision register

| ID | Decision | Priority | Required evidence | Approval |
|---|---|---|---|---|
| TD-001 | Minimum macOS deployment target | P0 | Audience coverage, API requirements, hardware | Human |
| TD-002 | Xcode and Swift toolchain baseline | P0 | Build repeatability and dependency compatibility | Architecture + human |
| TD-003 | Rich editor surface | P0 | TextKit 2 vs structured WKWebView prototype; task/accessibility scorecard | Human |
| TD-004 | Markdown parser and source preservation | P0 | Golden fixtures, no-op round-trip, minimal diffs | Human |
| TD-005 | Workspace save/coordination strategy | P0 | Coordination, crash, disk-full, external-write tests | Human |
| TD-006 | Mermaid renderer/compatibility profile | P0 | Pinned version, security config, GitHub fixtures | Architecture + human |
| TD-007 | First Mermaid visual editing model | P0 | Flowchart edit/serialize prototype | Product/architecture |
| TD-008 | SVG sanitizer/editable subset | P0 | Threat model and adversarial corpus | Security + human |
| TD-009 | SVG visual editing surface | P1 | Native vs embedded canvas prototype | Human |
| TD-010 | Terminal renderer and PTY backend | P0 | TUI fixture, compatibility, keyboard/focus/performance | Human |
| TD-011 | Local metadata database/index | P1 | Search benchmark and rebuild tests | Architecture |
| TD-012 | Git integration mechanism | P1 | CLI discovery, hooks, config, credential tests | Architecture |
| TD-013 | AI provider transport and abstraction | P0 | Two provider prototypes and capability contract | Architecture + human |
| TD-014 | Foundation Models support boundary | P1 | Availability matrix and structured-tool tests | Architecture |
| TD-015 | Sandboxing/file access entitlement strategy | P0 | User-selected files and shell process constraints | Security + human |
| TD-016 | App distribution/update model | P1 | Developer ID, notarization, sandbox and updates | Human |
| TD-017 | Product spec location strategy in code repo | P1 | Copy vs submodule vs separate repo | Human |
| TD-018 | PDF/DOCX export technology | P2 | Fidelity, fonts, pagination and accessibility | Product/architecture |

## 3. Spike report requirements

Every spike includes the question, options, fixed evaluation tasks, fixtures, prototype/reproduction steps, screenshots, measurements, functional and non-functional results, security/license/maintenance findings, failures, recommendation, uncertainty and ADR draft.

## 4. Mandatory spike scenarios

### TD-003: Rich editor
Create the same document in both candidates and:
- Select/format text across multiple blocks.
- Edit headings, nested lists, tables and code.
- Insert/move an image.
- Undo/redo a sequence.
- Use keyboard-only workflows.
- Use VoiceOver on representative content.
- Save and compare source diff.
- Open external modification while editor is dirty.

### TD-004: Markdown preservation
Include CommonMark/GFM; unsupported extensions; indented/fenced code; Mermaid fences; escapes/entities; CRLF/LF; Unicode/emoji/CJK/combining marks; nested lists/tables; large docs; malformed/incomplete source.

### TD-010: Terminal
Run shell prompt/commands, full-screen test TUI, ANSI/Unicode, cursor movement, alternate screen, resize, interrupt/exit, multiple sessions, hide/restore/detach/reattach, high-volume output, and a process that edits a document currently open in the editor.

Do not require Claude Code or OpenCode in CI. Use a deterministic TUI fixture; real CLI smoke tests are optional local checks.

### TD-015: Sandboxing and external processes
Test the tension between selected workspace file access, PTY processes launching user commands, external writers, Keychain/network access, and Mac App Store sandbox vs direct distribution.

Do not assume the app can be both tightly sandboxed and freely launch arbitrary shell tools without entitlement and distribution trade-offs. Record the selected trust boundary.

## 5. ADR template

Each accepted decision states context/problem, binding constraints, options, evidence/criteria, decision, consequences/trade-offs, security/privacy impact, migration/replacement plan, tests and revisit trigger.

## 6. GitHub macOS CI decisions

| ID | Decision | Priority | Required evidence | Approval |
|---|---|---|---|---|
| TD-019 | Primary GitHub macOS runner label and Xcode selection | P0 | Successful build/test on selected runner; OS/architecture rationale | Architecture + human |
| TD-020 | PR/nightly compatibility matrix (macOS version and Intel/Apple Silicon) | P1 | Product support policy and measured runtime/cost | Human |
| TD-021 | CI signing strategy (unsigned test build vs protected signing workflow) | P1 | Actual Xcode test/package behavior and security review | Security + human |
