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
| DOC-STATE-1 | **Reopen a file where you were**: caret position and scroll place are remembered per file and restored when the file is opened again or the app starts. Kept in app storage keyed by file identity; never in the folder; a file that changed outside starts at the top | FR-WS-006, AC-WORK-010, AC-WORK-006 | Karthik; Yazhini (L; no data in the workspace) | new `DocumentViewState.swift` (store), a small hook in `WorkspaceModel.swift`, tests | PR 183 merged (it edits `WorkspaceModel*.swift`) | store: save and read, cap on entries, a changed file size or date drops the entry, no write inside the workspace |
| STATUS-ENC | The status bar also shows the file's **encoding and line ending** ("UTF-8, LF", "UTF-8 with BOM, CRLF"). A non UTF-8 file shows "read only: not UTF-8". Display only | FR-DOC-004, AC-DOC-007, AC-IO-003 | Karthik; Vignesh (L) | `DocumentStatistics.swift`, `EditorTools.swift`, tests | none | label text for each case read from `SourceModel` (BOM, LF, CRLF, mixed, non UTF-8) |

That is **10 items**: 3 UI, 4 visual, 3 workspace. Suggested start today: FINDWS-2, MMD-1, GIT-1 (no shared files). Next: FINDWS-3, MMD-2, DOC-STATE-1.

## 3. Owner questions (one batch; recommended choice first)

Each one is a decision the charter keeps for the owner. They are asked one card per question.

| Q | Question | Choices (recommended first) | Why it matters |
|---|---|---|---|
| Q1 | How are several open documents shown (FR-WS-004, AC-WORK-016, **P0, not started**)? | A) Tabs inside our window, one tab bar above the editor. B) Native macOS window tabs (one window per document, merged by the system). C) A list of open files in the sidebar, no tabs. | Material native UX choice. Nila writes the contract after the answer, then Karthik (several open documents in the model) and Aravind (tab bar). It touches the shared files `WorkspaceModel.swift` and `WorkspaceView.swift`, so it runs alone. |
| Q2 | How is a Mermaid flowchart drawn (CORE1-MMD-001)? | A) Our own native drawing (we write the layout and drawing; no new dependency; works offline by design). B) A pinned Mermaid JavaScript file in a locked-down web view (the dependency the spike was meant to test). | MMD-1 and MMD-2 are needed for both answers. The drawing tasks (layout, preview picture, visual editor) wait for this answer. |
| Q3 | Approve the allow-list approach to show SVG safely (FR-DIAG-005, AC-SVG-001, AC-SVG-002)? | A) Yes: only a short list of shapes, text and styles is shown; scripts, links, remote files and anything else are dropped from the picture (the file is not changed). B) Do not show SVG yet. | Security default; the preview says "SVG preview comes later" until this is decided. |
| Q4 | May IYAL make a Git **commit** for you (FR-WS-008 "basic commit workflow", P1)? | A) Yes: choose files, write a message, commit; git hooks are switched off for these commits and the author comes from your own git settings. B) No, show status and diff only. | Security and privacy default: hooks are programs; the commit writes to `.git`. |
| Q5 | Add **Replace in Workspace** (change a word in many files)? | A) Not now (FR-WS-007 only asks for search). B) Yes, with a preview of every change, one undo step and a refusal on files with unsaved edits. | Scope addition, and it writes many files. |
| Q6 | Which AI provider comes first, and how does the key get stored (FR-AI-001, FR-AI-005)? | A) One remote provider chosen by you, key in the Mac Keychain, a clear "sent to provider" mark on every request. B) A local model first (no key). | Starts M5. Security, privacy and cost defaults. The edit proposals and routing rules are already built (NEXT-01, NEXT-02). |

## 4. Not in this batch (and why)

- Anything from `LINKS-UI` (needs Nila's sheet contract first) and `LINKS-F10`: already on the board.
- Mac-only checks (PREVIEW-6-F1, PREVIEW-8-F2, DOCX-F2): wait for the owner's Mac.
- DOCX-F3 (read the parser tree): LATER; the parser files need both reviewers, so it is not a quick filler.
