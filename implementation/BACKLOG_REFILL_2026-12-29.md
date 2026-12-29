# Backlog refill, 2026-12-29

**Owner of this file:** Kaviya (Product Manager)
**Branch:** `m0/backlog-refill` (from `release/2026-12-29`)
**Status:** PROPOSED. No requirement and no acceptance text is changed. Every item below traces to an existing requirement, acceptance ID or board follow-up, can be tested on Linux (pure Swift logic; the views get the macOS CI), and needs no owner approval. Items that need the owner are in section 3.

## 1. How the three threads stay apart

| Thread | Files it owns in this batch | Does not touch |
|---|---|---|
| UI (Find area) | `WorkspaceSearch.swift`, `FindInWorkspaceView.swift`, `WorkspaceSearchTests.swift`, `QuickOpenMatcher.swift`, `QuickOpenView.swift`, `QuickOpenMatcherTests.swift`, `SidebarView.swift` (one menu line, FINDWS-3 only) | `WorkspaceModel*.swift`, preview files, `Git*` |
| Visual (export, preview, drawing) | `MarkdownPreview*.swift`, `PreviewHTMLExporter.swift`, `Packages/DocumentEngine/Sources/MarkdownParser/Diagrams/**` (new folder, inside the existing target, so no `Package.swift` change), `Export/**` | `WorkspaceModel*.swift`, `SidebarView.swift`, `Git*` |
| Workspace (git, documents, saving) | `GitStatus.swift`, `GitDiff.swift` (new), `GitChangesView.swift`, `WorkspaceModel*.swift`, `WorkspaceFiles.swift`, `DocumentStatistics.swift`, `EditorTools.swift` | search, quick open, preview, diagrams |

Shared file: `spec/tests.toml` (every new test is catalogued). The later PR merges the release branch first. A task that needs a one-line hook in a file of another thread says so and waits for that thread's open PR to merge.

## 2. The items (order inside each thread = order of work)

Risk: **L** one reviewer (Vignesh), **R** Vignesh and Yazhini as the rules say. All tasks follow "one feature, one PR, follow-ups inside it".

### UI thread (Aravind)

| ID | What the owner sees | Req / AC | Owner; review | Files allowed | Depends on | Linux test |
|---|---|---|---|---|---|---|
| FINDWS-2 | Find in Workspace gets **Match Case** and **Whole Word** switches (off by default; still plain text, no regex), results grouped by file with a count per file ("notes.md, 4"), and the total ("12 matches in 5 files") | FR-WS-007, AC-IO-001 | Aravind; Vignesh (L) | `WorkspaceSearch.swift`, `FindInWorkspaceView.swift`, `WorkspaceSearchTests.swift`, `spec/tests.toml` | FINDWS-F1, F2 merged (done, PR 181) | search options and grouping in `WorkspaceSearchTests` (Tamil, accents, case, whole word with Tamil letters) |
| FINDWS-3 | Right-click a folder > **Find in Folder...** opens Find in Workspace limited to that folder (the sheet says "in Notes/Ideas") | FR-WS-007, AC-IO-001 | Aravind; Vignesh (L) | the same files plus one menu line in `SidebarView.swift`; the scope lives in the sheet, not in `WorkspaceModel` | FINDWS-2 | scope filter (path prefix, no `..`, links outside refused) in `WorkspaceSearchTests` |
| QOPEN-2 | Open Quickly with an **empty box shows the files you opened most recently** (up to 10), newest first; recents are kept in app preferences per workspace, never in the folder (AC-WORK-010) | FR-WS-006, AC-WORK-017 (list sits beside pins), AC-WORK-010 | Aravind; Vignesh (L) | `QuickOpenMatcher.swift`, `QuickOpenView.swift`, `QuickOpenMatcherTests.swift`, a small new `RecentFilesStore.swift` | none | store: add, move to top, cap 10, forget a missing file, Tamil names |

### Visual thread (export, preview, drawing)

| ID | What the owner sees | Req / AC | Owner; review | Files allowed | Depends on | Linux test |
|---|---|---|---|---|---|---|
| MMD-1 | Nothing yet on screen, but the base of diagrams: the app reads a Mermaid **flowchart** block into a model (direction, nodes with shapes, edges with labels) and writes it back as standard Mermaid. Any line it does not understand is kept as it is, in its place | FR-DIAG-002, FR-DIAG-003, AC-DIAG-003, AC-DIAG-005, AC-DIAG-006, UXC-DIAG-01 section 8 | Karthik; Vignesh, Yazhini (parser input from untrusted files; size and time limits) (R) | new `MarkdownParser/Diagrams/FlowchartModel.swift`, `FlowchartParser.swift`, `FlowchartSerializer.swift`, tests in `Packages/DocumentEngine/Tests`, `spec/tests.toml` | none | round trip of a corpus (unsupported lines kept; text of untouched blocks identical byte for byte; huge input refused fast) |
| MMD-2 | Base for the visual editor: **typed edits on the flowchart model**: add node, rename, change shape, connect, label an edge, delete, change direction. Each edit says what it did and can be undone exactly | FR-DIAG-001, AC-DIAG-002, AC-DIAG-007, UXC-DIAG-01 | Karthik; Vignesh (L) | new `MarkdownParser/Diagrams/FlowchartEdits.swift`, tests, `spec/tests.toml` | MMD-1 | each edit and its undo gives the exact earlier text; ids stay stable; a name clash is refused |
| PREVIEW-12 | In the rendered view, **click a task box** (`- [ ]`) to tick or untick it. The only byte that changes in the file is the one inside the brackets; it goes through the normal typed edit and Undo | FR-DOC-005, AC-DOC-003 area (task lists), AC-PORT-001 | Aravind; Vignesh (L) | `MarkdownPreviewModel.swift`, `MarkdownPreviewView.swift`, new `TaskToggle.swift`, tests | none | `TaskToggle` changes exactly one byte; nested items; tasks inside code, quotes and front matter are not touched; CRLF files |
| PREVIEW-7-F4 | Footnote notes written **inside a quote or a list**, and notes with more than one paragraph, now move to the end of the preview as well | FR-DOC-005, PREVIEW-7 | Aravind; Vignesh (L) | `MarkdownPreviewModel.swift`, its tests | PREVIEW-12 (same file; run after it) | footnote cases in `MarkdownPreviewModelTests` |

### Workspace thread (git, documents, saving)

| ID | What the owner sees | Req / AC | Owner; review | Files allowed | Depends on | Linux test |
|---|---|---|---|---|---|---|
| GIT-1 | In the Git changes list, choose a file and see **what changed** (added lines green, removed lines red), read only. Never stages or writes; same safe git settings as `GitStatus`; big diffs are cut with a note | FR-WS-008 (status visibility), AC-WORK-009 | Karthik; Yazhini, Vignesh (R: runs git on a folder the user did not make) | new `GitDiff.swift`, `GitChangesView.swift`, `GitStatusTests.swift` (or a new `GitDiffTests.swift`), `spec/tests.toml` | PR 183 merged (Git ceiling at the home folder; same files) | parser of `git diff` output (renames, binary files, no newline at end, Tamil lines); a test with a real temporary git repository on Linux |
| DOC-STATE-1 | **Reopen a file where you were**: caret position and scroll place are remembered per file and restored when the file is opened again or the app starts. Kept in app storage keyed by file identity; never in the folder; a file that changed outside starts at the top | FR-WS-006, AC-WORK-010, AC-WORK-006 | Karthik; Yazhini (L; no data in the workspace) | new `DocumentViewState.swift` (store), a small hook in `WorkspaceModel.swift`, tests | PR 183 merged (it edits `WorkspaceModel*.swift`). Never runs at the same time as TABS-1 (same `WorkspaceModel.swift`; Vignesh) | store: save and read, cap on entries, a changed file size or date drops the entry, no write inside the workspace |
| STATUS-ENC | The status bar also shows the file's **encoding and line ending** ("UTF-8, LF", "UTF-8 with BOM, CRLF"). A non UTF-8 file shows "read only: not UTF-8". Display only | FR-DOC-004, AC-DOC-007, AC-IO-003 | Karthik; Vignesh (L) | `DocumentStatistics.swift`, `EditorTools.swift`, tests | none | label text for each case read from `SourceModel` (BOM, LF, CRLF, mixed, non UTF-8) |

That is **10 items**: 3 UI, 4 visual, 3 workspace. Suggested start today: FINDWS-2, MMD-1, GIT-1 (no shared files). Next: FINDWS-3, MMD-2, DOC-STATE-1.

## 3. Owner answers (2026-12-29, recorded as decisions)

| Q | Answer | Decision ID | Effect on the backlog |
|---|---|---|---|
| Q1 | Native macOS window tabs | TABS-WINDOW-001 | New task TABS-0 (Nila: contract), then TABS-1 (Karthik: model; Aravind: windows). Runs alone: touches `WorkspaceModel.swift` and `WorkspaceView.swift`. |
| Q2 | Pinned Mermaid JS in a locked web view | MMD-RENDER-001 | MMD-1 and MMD-2 stay. New MMD-3 (Aravind; Yazhini for the web view): draw the block in the preview. The pinned file still needs the owner's dependency approval before merge. |
| Q3 | SVG safe allow-list approved | SVG-ALLOW-001 | New SVG-1 (Karthik: allow-list filter, Linux tests; Yazhini), then SVG-2 (Aravind: preview). Visual thread. |
| Q4 | Git status and diff only | GIT-READONLY-001 | GIT-1 stays as written. No commit task. |
| Q5 | Replace in Workspace: not now | REPLACE-WS-001 | Nothing added. |
| Q6 | Local model first | AI-LOCAL-FIRST-001 | New AI-1 (Karthik): local model request path on the existing AIPolicy rules, no key. Needs its own task note first. |

New items after the answers (not counted in the 10): TABS-0, TABS-1, MMD-3, SVG-1, SVG-2, AI-1.

## 4. Not in this batch (and why)

- Anything from `LINKS-UI` (needs Nila's sheet contract first) and `LINKS-F10`: already on the board.
- Mac-only checks (PREVIEW-6-F1, PREVIEW-8-F2, DOCX-F2): wait for the owner's Mac.
- DOCX-F3 (read the parser tree): LATER; the parser files need both reviewers, so it is not a quick filler.
