# Implementation Blueprint

**Product:** AI-native Visual Documentation  
**Blueprint version:** 0.5  
**Specification baseline:** Product Handoff v0.4  
**Prepared:** 2026-12-05  
**Status:** Proposed execution plan; confirmed product decisions remain binding

## 1. Purpose

This blueprint turns the product handoff into an executable engineering programme for Claude Code and collaborating agents. It defines the architecture direction, technical choices to validate, repository structure, implementation sequence, agent responsibilities, and the acceptance-driven quality system.

This is not permission to implement every feature in parallel. The first job is to validate the plan, close high-risk technical decisions with small spikes, and establish a working quality gate.

## 2. Product outcome

Build an exceptional native macOS application for visually creating and maintaining documents and diagrams. Users should not need to learn Markdown, Mermaid, or SVG syntax.

Persisted content remains ordinary and portable:
- Markdown documents (`.md`)
- Mermaid fenced blocks inside Markdown for semantic diagrams
- Standalone SVG files (`.svg`) for freeform vector illustrations and diagrams
- Ordinary image assets referenced by relative paths

The app owns the editing experience; users own the files. Ordinary editing works offline. AI providers can be remote or local, but data transmission is explicit and controlled.

## 3. Binding product constraints

The following are settled requirements. Agents must not reopen or weaken them without explicit product-change approval.

1. **Native Mac quality:** macOS is the reference product. Native menus, windows, keyboard conventions, accessibility, system appearance, file dialogs and platform behavior are the baseline.
2. **Ordinary files:** Markdown, Mermaid fences, SVG and normal image assets remain the content source of truth. No proprietary persistence syntax.
3. **No repository pollution:** no persistent application-managed state inside user workspaces. No hidden app folder, project database, index, cache, AI history, terminal log, lock, backup, journal, or recovery file. No app-specific `.gitignore` entry may be needed. ADR-004 and AC-WORK-008…015 are binding.
4. **Lossless editing:** unknown or unsupported constructs must be preserved. Never silently discard syntax.
5. **AI through typed operations:** agents propose validated, scoped operations and change sets. They do not rewrite arbitrary files without review.
6. **Reviewable and reversible AI:** changes are inspectable, selectively acceptable, rejectable, and undoable.
7. **BYO providers and local models:** support multiple provider adapters; credentials stay in the OS credential store. Local model availability is runtime-detected. Never silently fall back from local to remote.
8. **First-class terminal:** a genuine PTY-backed terminal supports interactive full-screen TUIs. It is not a command-output widget and is separate from the built-in AI runtime.
9. **Terminal security:** terminal commands execute with the user's OS privileges. AI-initiated shell commands require approval by default. Provider secrets are not passed into terminal environments by default.
10. **Acceptance-first development:** acceptance criteria and traceability mapping are the primary input to tests. No code commit until the canonical quality gate passes. Never bypass with `--no-verify`.
11. **Future platform path:** web and Windows are future targets. Keep core domain contracts and conformance fixtures portable, but do not sacrifice macOS quality for premature UI sharing.
12. **No agent invention:** unresolved product decisions must be raised as decision requests, not silently decided by an implementation agent.

## 4. Execution strategy

Use a **modular monolith** for the initial macOS product:
- One macOS application.
- Strongly separated, independently testable domain and infrastructure modules.
- In-process boundaries rather than microservices.
- Explicit interfaces around file access, persistence, AI providers, terminal process management, and rendering.
- A small number of package boundaries where they protect dependency direction or enable independent tests.

Do not create a distributed system or introduce a backend service for the local-first initial release.

Use vertical slices. Each milestone delivers a coherent user-visible path, backed by acceptance tests, rather than building all infrastructure before showing a working app.

## 5. Recommended architecture direction

### 5.1 Application shell

Start with SwiftUI + AppKit:
- SwiftUI for much of the application composition and state-driven UI.
- AppKit where macOS-specific control, menus, windowing, focus, accessibility, drag/drop, or lifecycle behavior requires it.
- Use supported bridging between the two frameworks.
- Keep app shell and workspace interactions recognizably native.

### 5.2 Specialist surfaces

Do not force every interaction surface into SwiftUI:
- Rich document editor: compare a native TextKit 2/AppKit editor with a structured web editor embedded in WKWebView.
- Mermaid renderer/editor: evaluate a pinned Mermaid JavaScript runtime in a constrained WKWebView alongside a native editing shell.
- SVG editor: compare a native Core Graphics/AppKit canvas with a browser-based vector surface. Preserve source and unsupported features.
- Terminal: evaluate SwiftTerm and xterm.js-based approaches with a real PTY backend. The selected solution must pass the deterministic TUI test suite.

Technology decisions are based on measured UX, correctness, maintenance, accessibility, packaging, security, and performance—not fashion or framework preference.

### 5.3 Domain and service layers

Keep these capabilities separate:
- Workspace access and coordination
- Source-preserving Markdown document model
- Document editing operations and serialization
- Mermaid diagram model, renderer and serializer
- SVG parsing, sanitization and visual editing
- Asset management
- AI provider abstraction and agent orchestration
- Typed document/diagram tools and change-set review
- Terminal session and PTY management
- Search/indexing
- Git status/diff integration
- Export and print
- App state, settings and Keychain integration

### 5.4 Data authority

The user's files are authoritative. Everything else is derived:
- Workspace registry, recent locations and security-scoped bookmarks live in app-owned storage.
- Per-workspace indexes and derived metadata live in Application Support.
- Regenerable caches live in Caches.
- Temporary work lives in app-owned/system temporary storage.
- Credentials live in Keychain.
- No app-owned database or state file is written into a workspace.

See ADR-004.

## 6. Repository and module design

Use one source repository for the initial macOS application and product specifications. The proposed layout is in `REPOSITORY_STRUCTURE.md`.

Begin with a small number of modules. Separate code when it has a stable domain boundary, needs independent tests/fixtures, has a distinct platform responsibility, or must enforce dependency direction. Do not create a package for every folder or type.

## 7. Implementation order

| Phase | Outcome | Primary exit evidence |
|---|---|---|
| M0 — Readiness and spikes | Working build/test/quality foundation; risky decisions validated | Approved ADRs, spike reports, traceability validator, clean commit gate |
| M1 — Native shell and first document | Open workspace, create/edit/save/reopen ordinary Markdown | End-to-end acceptance tests; clean Git status for app-only workflows |
| M2 — Reliable visual document editing | Core WYSIWYG editing, formatting, assets, outline, undo/redo | UX acceptance and round-trip regression suite |
| M3 — Mermaid diagrams | Flowchart create/edit/render/serialize path | GitHub compatibility fixtures and lossless source tests |
| M4 — SVG and asset editing | Import, preview and edit safe SVG content | Sanitization and preservation suite |
| M5 — AI workflows | Provider setup, typed tools, proposals and review | Mock-driven end-to-end tests; privacy/permission tests |
| M6 — Integrated terminal | PTY sessions, TUI behavior, multi-session lifecycle | Deterministic TUI fixture suite and security tests |
| M7 — Git, search and export | Local Git workflows, search, PDF/DOCX export | Integration, indexing rebuild and export fidelity tests |
| M8 — Release hardening | Accessibility, performance, recovery, packaging | Full release gate and human design approval |

M0 must include early spikes for the document engine, rich editor surface, Mermaid, terminal, and state isolation even though those features ship later.

## 8. Milestone execution rules

For each milestone:
1. Confirm requirements and acceptance IDs.
2. Validate dependencies and unresolved design questions.
3. Produce a task breakdown with explicit owners.
4. Add or update acceptance tests before/alongside implementation.
5. Build one narrow vertical slice.
6. Run impacted and regression quality gates.
7. Review actual screenshots and interactive behavior for UI work.
8. Update architecture decisions, specs, traceability and documentation.
9. Commit only after the canonical gate passes.

A milestone is not complete because the code compiles or screens look plausible.

## 9. Human approval gates

Human approval is required for:
- Any change to binding product requirements or acceptance criteria.
- Any change to file formats or portability contract.
- Any decision to store app state inside workspaces.
- Any provider data-sharing default or credential-handling change.
- Any change to AI or terminal permission defaults.
- Any destructive document transformation or migration.
- Any material departure from native Mac interaction conventions.
- Any new dependency with material security, license, maintenance, or bundle-size implications.
- Any acceptance of a known data-loss, security, privacy, or accessibility defect.

Agents may decide ordinary implementation details within accepted architecture and task scope.

## 10. First action for Claude Code

Do **not** immediately generate the whole application.

First:
1. Read the complete handoff.
2. Audit specifications for contradictions, missing criteria, and unresolved decisions.
3. Produce an implementation-readiness report.
4. Produce architecture spike plans and minimal prototypes for the highest-risk choices.
5. Propose specific ADRs with evidence.
6. Demonstrate the quality gate with a deliberately failing test and a passing test.
7. Present the implementation blueprint and request approval before moving from M0 into product feature development.

First start the named team with `team/START_TEAM_PROMPT.md`. Use `CLAUDE_CODE_KICKOFF_PROMPT.md` as the full implementation-readiness prompt. The team roster and authority boundaries are defined in `team/TEAM_CHARTER.md`.


## 11. Execution environment

The development operating model is cloud-first with an on-demand local Mac runner. Use `execution/CLOUD_FIRST_EXECUTION_MODEL.md` and `execution/CLOUD_SESSION_START.md`. Do not assume cloud Linux environments can run Xcode or Apple frameworks. Route only Apple-platform checks to the Mac and keep unrelated work moving in cloud.

## 12. Automated macOS execution

GitHub-hosted macOS Actions runners are the primary automated Mac build/test environment. During M0 the team must validate the workflow template, pin runner labels/toolchain choices, upload result artifacts, configure protected-branch required checks and establish cost controls. The personal Mac is reserved for hosted-runner gaps and manual interaction.
