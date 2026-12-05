# Initial Implementation Backlog

This backlog is ordered by dependencies. Every task must be expanded using `agents/AGENT_TASK_TEMPLATE.md` before execution.

## Epic E0 — Specification and repository readiness

| ID | Task | Owner | Depends on | Exit evidence |
|---|---|---|---|---|
| E0-01 | Import/pin v0.4 product specification | Orchestrator | — | Spec version recorded |
| E0-02 | Audit contradictions, ambiguity and missing criteria | Product/architecture | E0-01 | Readiness report |
| E0-03 | Build machine-readable acceptance catalog | QA | E0-01 | Every stable ID parsed |
| E0-04 | Implement requirement-to-test traceability validator | QA | E0-03 | Missing/duplicate/stale mapping fails |
| E0-05 | Implement canonical quality-gate command | Build/QA | E0-03 | Stable commands and reports |
| E0-06 | Add pre-commit hook and installer | Build/QA | E0-05 | Hook fails closed |
| E0-07 | Add protected CI workflow | Build/QA | E0-05 | Deliberately failing check blocks PR |
| E0-08 | Add contribution and task conventions | Orchestrator | E0-01 | Reproducible contributor setup |

## Epic E1 — Native shell

| ID | Task | Owner | Depends on | Exit evidence |
|---|---|---|---|---|
| E1-01 | Select minimum macOS target/toolchain through ADR | Architecture | E0-02 | Accepted ADR |
| E1-02 | Create Xcode project and launchable macOS target | macOS | E1-01 | Clean build and launch |
| E1-03 | Implement app lifecycle, menus and commands | macOS | E1-02 | Menu/keyboard acceptance |
| E1-04 | Implement workspace picker/open/recent/relink | macOS/Workspace | E1-02 | Workspace acceptance |
| E1-05 | Implement main workspace layout and focus model | UX/macOS | E1-03 | Screenshot and keyboard review |
| E1-06 | Implement preferences and external app-state registry | Workspace | E1-01 | No state in repository |

## Epic E2 — Workspace and file safety

| ID | Task | Owner | Depends on | Exit evidence |
|---|---|---|---|---|
| E2-01 | Define WorkspaceAccess API and path ownership rules | Architecture/Workspace | E1-01 | Accepted contract |
| E2-02 | Implement coordinated reads/writes | Workspace | E2-01 | Coordination tests |
| E2-03 | Implement external change watcher | Workspace | E2-01 | Detect edit/rename/delete |
| E2-04 | Implement save conflict model and resolution | Workspace/UX | E2-02,E2-03 | No silent overwrite |
| E2-05 | Implement atomic save per supported filesystem | Workspace | E2-02 | Crash/disk-full/failure report |
| E2-06 | Implement external index/cache locations | Infrastructure | E1-06 | Cache delete/rebuild |
| E2-07 | Implement repository cleanliness harness | QA | E2-01 | AC-WORK-008…015 automated |

## Epic E3 — Markdown document engine

| ID | Task | Owner | Depends on | Exit evidence |
|---|---|---|---|---|
| E3-01 | Declare Markdown compatibility profile | Product/Document | E0-02 | Approved dialect |
| E3-02 | Build golden Markdown fixture corpus | QA/Document | E3-01 | Edge cases included |
| E3-03 | Spike parser and source-span preservation | Document | E3-02 | Round-trip report |
| E3-04 | Implement source-aware document representation | Document | E3-03 | No-op source preservation |
| E3-05 | Implement typed editing operations | Document | E3-04 | Preconditions/serialization tests |
| E3-06 | Implement create/edit/save/reopen vertical slice | Document/macOS | E2-04,E3-05 | M1 acceptance |
| E3-07 | Implement session block identity and selection mapping | Document/Editor | E3-04 | Stable interaction/undo tests |

## Epic E4 — Rich document editing

Evaluate and accept editor surface ADR; implement inline formatting, headings/outline, lists/tables/quotes/code, links/images, paste/drop, insertion menu, find, undo/redo, focus mode, VoiceOver and keyboard tests, plus screenshot review. All editing uses source-preserving operations.

## Epic E5 — Mermaid

Pin renderer and compatibility profile; build fixtures; implement restricted renderer; implement flowchart semantic model; create/edit/delete nodes and edges; serialize to Mermaid; preserve unsupported constructs; integrate editor UX; add GitHub compatibility tests.

## Epic E6 — SVG

Create threat model and corpus; implement parser/sanitizer; preserve unknown elements; implement preview; spike canvas; implement supported shapes/paths/text; add undo/redo; test security and round-trip.

## Epic E7 — AI

Create provider contract/capabilities; Keychain; provider prototypes; local availability adapter; context builder; typed tools; validation/authorization; proposal/change set; review UI; deterministic mocks; prompt injection and secret leakage tests.

## Epic E8 — Terminal

Compare renderers; implement PTY manager; shell discovery/environment policy; sessions; resize/input/output; terminal view; multi-session; hide/detach; external file integration; profiles; deterministic TUI fixture; security approval; performance/lifecycle tests.

## Epic E9 — Git, search, export and release

Git CLI discovery/adapter; status/diff; safe command execution; FTS index; cache invalidation/rebuild; PDF/print; DOCX feasibility; performance/accessibility/privacy/security/crash/packaging/signing/notarization.

## Task sizing rule

A task should fit one agent's ownership, change a limited set of modules, have explicit acceptance IDs, include tests and UX states, avoid changing public contracts unless it owns the ADR, and be independently reviewable. Split tasks when agents would otherwise edit the same core type or acceptance file concurrently.
