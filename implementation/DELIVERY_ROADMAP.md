# Delivery Roadmap

**Status:** Proposed dependency-aware sequence  
**Planning unit:** Milestones with exit evidence; estimates intentionally omitted until architecture spikes are complete

## Roadmap principles

- Deliver complete vertical slices, not infrastructure-only layers.
- Validate high-risk choices in M0 before depending on them.
- Build document persistence and filesystem safety before AI/terminal can modify files.
- Keep Mermaid and SVG as ordinary interoperable assets.
- Implement AI operations after document operations and change review exist.
- Implement terminal UI after PTY/session behavior has been proven.
- Do not ship a feature without mapped executable acceptance tests.

## M0 — Implementation readiness and architecture spikes

### Goals
Create a reliable development foundation and settle high-risk technical decisions.

### Workstreams
1. Repository bootstrap and developer environment check.
2. Machine-readable acceptance catalog and traceability validator.
3. Canonical `quality-gate` command, local hook and protected CI.
4. SwiftUI/AppKit shell prototype with native menu, window, sidebar and toolbar.
5. Markdown source-preservation spike.
6. Rich editor comparison: TextKit 2/AppKit vs structured WKWebView editor.
7. Mermaid render and flowchart edit spike.
8. SVG import/sanitization/preservation spike.
9. PTY/terminal candidate comparison with deterministic TUI fixture.
10. Workspace state-isolation test harness.
11. File coordination and external-write conflict spike.
12. AI provider and typed tool/change-set contract prototype.

### Exit gates
- App builds and launches on selected supported macOS version.
- Deliberately failing test blocks commit; passing test permits the gate to proceed.
- CI independently enforces required checks.
- Acceptance IDs and test mappings validate automatically.
- Critical document/editor/terminal/filesystem spikes have written results.
- ADRs are accepted for minimum OS/toolchain, rich editor, Markdown persistence, terminal renderer, Mermaid renderer and SVG strategy, or explicit hold points are documented.
- Runtime app features create no persistent app-managed workspace artifacts.

## M1 — Native shell and first document

### User outcome
A user can open a folder, create a Markdown file, edit basic content, save it, close the app and reopen it. The file remains ordinary Markdown and the repository remains clean except for the user-created file.

### Scope
- Native app shell and standard macOS menus
- Workspace open/recent/relink flow
- File tree and document tabs
- New/open/rename/move document
- Basic visual editor for paragraphs, headings, emphasis and lists
- Save, undo/redo and dirty-state indicators
- File watching and external-change detection
- External Application Support registry
- First-run and error states

### Exit gates
- Relevant AC-WORK and AC-DOC criteria pass.
- AC-WORK-008…015 pass.
- Markdown round-trip corpus passes.
- Opening/indexing/browsing app-only actions do not dirty Git.
- Save errors and external edits do not cause silent data loss.
- VoiceOver and keyboard navigation pass.

## M2 — Complete everyday document editing

### User outcome
Users can create and format useful professional documents without editing Markdown syntax.

### Scope
Formatting toolbar and keyboard shortcuts; headings and outline; links and images with relative paths; tables, quotes, code blocks and task lists; pasteboard and drag/drop; insertion menu; find; contextual inspector; recovery backed by external app state; focus mode and accessibility refinements.

### Exit gates
Document screen spec is satisfied; untouched source regions are preserved; undo/redo, crash recovery and external edit conflicts pass; screenshot and interactive design review passes.

## M3 — Mermaid diagrams

### User outcome
Users can create, view and visually edit a supported semantic diagram, with ordinary Mermaid source stored in a Markdown fence.

### Scope
Mermaid rendering adapter; first supported type is flowchart; create/edit/delete node and edge; reconnect edges; selection and inspector; layout/source serialization; validation errors; unsupported source preservation; GitHub compatibility fixtures.

### Exit gates
Round-trip and compatibility tests pass; unsupported syntax is preserved; diagram interaction and keyboard accessibility are reviewed; renderer uses approved restrictive security configuration.

## M4 — SVG assets and vector editing

### User outcome
Users can import, view and refine safe SVG illustrations without destroying unsupported content.

### Scope
SVG import/preview; sanitization; supported shape/text/line editing; alignment/grouping/layering/basic properties; save/re-open; Markdown image reference insertion; asset browser and broken-reference diagnostics.

### Exit gates
Security corpus passes; supported constructs round-trip; unsupported nodes are retained according to accepted preservation strategy; external resources and active content are controlled.

## M5 — AI assistant and agents

### User outcome
Users can ask AI to create, modify, explain and review documents/diagrams, with every modification reviewable and reversible.

### Scope
Provider setup and Keychain; model capability/routing UI; remote data-sharing disclosure; Foundation Models adapter when supported; context builder; typed tool registry and agent/skill orchestration; change proposal/review; selective accept/reject and undo; deterministic mocks; prompt-injection and tool-permission boundaries.

### Exit gates
AC-AI suite passes using deterministic mocks; commit tests require no live provider; provider secrets never appear in logs/workspace/terminal env by default; AI edits are schema-validated/reviewable; remote data transmission is explicit.

## M6 — Integrated terminal

### User outcome
Users can run real shell sessions inside the workspace and use interactive terminal applications, including full-screen TUIs.

### Scope
PTY process/session manager; terminal emulator renderer; shell/environment discovery; launch profiles; multiple sessions; hide/restore and detach/reattach; input, resize, copy/paste, search and scrollback; exit state and process termination; workspace working directory; external file coordination; AI approval boundary.

### Exit gates
AC-TERM-001…015 pass; deterministic fake TUI tests pass on CI; resize, alternate screen and keyboard behavior pass; session lifecycle is independent of document selection; security and OS-privilege behavior are explicit.

## M7 — Git, search, export and workflow completeness

### Scope
Git status/diff and conflict information; search; rebuildable external index; PDF export and print; DOCX export if quality meets need; diagnostics; import/asset refinements; recovery and migration tooling.

### Exit gates
Git state is accurate and does not mutate user configuration without consent; search works after index deletion/rebuild; export fidelity is measured; no app state is written inside a workspace.

## M8 — Beta and release hardening

### Scope
Accessibility audit; performance/memory profiling; large file/diagram/asset tests; crash recovery/filesystem matrix; privacy/security audit; dependency/license review; upgrade/migration tests; packaging/signing/notarization/update strategy; telemetry policy; release notes and diagnostics.

### Exit gates
Full release gate passes; no unresolved P0/P1 issue; security, data integrity and privacy findings resolved; human design review approves critical workflows; install/update/first-run/uninstall validated.
