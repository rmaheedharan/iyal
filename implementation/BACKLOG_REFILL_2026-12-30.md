# Backlog refill, 2026-12-30

**Owner of this file:** Kaviya (Product Manager)
**Branch:** `m0/kaviya-backlog-refill` (from `release/2026-12-29`)
**Status:** PROPOSED. No requirement and no acceptance text is changed. Every item traces to an existing requirement, acceptance ID or board follow-up and uses only decisions already in `spec/decisions.toml` (TABS-WINDOW-001, MMD-RENDER-001, MMD-DEP-001, SVG-ALLOW-001, GIT-READONLY-001, REPLACE-WS-001, AI-LOCAL-FIRST-001). What needs the owner is in section 4 and is **not** in the items.

## 0. What is already done (so nothing is built twice)

The 10 items of `BACKLOG_REFILL_2026-12-29.md` are done or in an open PR: FINDWS-2, FINDWS-3, QOPEN-2 and PREVIEW-12 are in the code on the release branch; GIT-1, STATUS-ENC, MMD-1, MMD-2 are merged (PR 188); DOC-STATE-1 wiring is PR 194; TABS-1, SVG-1, SVG-2, MMD-DRAW-1 and LINKS-UI are on the release branch. Open now: PR 191, 193, 194, 195, 196.

## 1. How the three threads stay apart

| Thread | Files it owns in this batch | Does not touch |
|---|---|---|
| UI (Aravind-ui) | `SidebarView.swift` (marks only), `EditorTextView.swift`, new `GitMarkIndex.swift`, new `EditorZoom.swift`, new `ChangeGutter.swift`, `IYALApp.swift` (View menu lines only) | `MarkdownPreview*.swift`, `MermaidDiagramView.swift`, `Diagrams/**`, `Git*.swift` of the engine, `WorkspaceModel*.swift` |
| Visual (Aravind-visual) | `Diagrams/**` (existing folder), new `Diagrams/FlowchartLayout.swift`, new `FlowchartEditor*.swift` views, `MermaidDiagramView.swift`, `MarkdownPreview*.swift` | `SidebarView.swift`, `EditorTextView.swift` (one hook line, see DIAG-EDITOR-1), `WorkspaceModel*.swift`, `Git*` |
| Workspace (Karthik) | `Packages/DocumentEngine/Sources/MarkdownParser/Git/**`, new `.../Workspace/WorkspaceIndex*.swift`, the existing `AIPolicy` target folder (new files only, so no `Package.swift` change), `WorkspaceModel*.swift`, `WorkspaceFiles.swift` | sidebar, editor view, preview, diagrams |

Shared: `spec/tests.toml` (every new test is catalogued; the later PR merges the release branch first). Inside the UI thread, ZOOM-1 goes before GIT-GUTTER-2 (both edit `EditorTextView.swift`).

Risk: **L** one reviewer (Vignesh), **R** Vignesh and Yazhini. One feature = one PR; follow-ups go inside it.

## 2. The items (order inside a thread = order of work)

### UI thread (Aravind-ui)

| ID | What the owner sees | Req / AC | Owner; review | Files allowed | Depends on | Linux test |
|---|---|---|---|---|---|---|
| GITMARK-1 | Files in the sidebar show a small Git mark (M changed, A added, ? new, D deleted; folders show a dot when something inside changed). Read only, never stages. No mark outside a Git folder | FR-WS-008, AC-WORK-009, GIT-READONLY-001 | Aravind; Vignesh (L) | new `GitMarkIndex.swift`, `GitMarkIndexTests.swift`, `SidebarView.swift` (mark drawing only), `spec/tests.toml` | `GitStatus` (done; read only use) | pure index: path to mark, folder roll-up, rename, Tamil names, 5,000-entry cap, case-insensitive spelling |
| ZOOM-1 | View > Zoom In (Cmd+=), Zoom Out (Cmd+-), Actual Size (Cmd+0) for the editor text, 50% to 300%, remembered in app preferences (not in the folder). The status bar shows the percent while it changes | FR-DOC-002, AC-UX-004, AC-UX-006 (no AC names zoom; it is native Mac behaviour, so no new AC) | Aravind; Vignesh (L) | new `EditorZoom.swift`, `EditorZoomTests.swift`, `EditorTextView.swift`, 3 menu lines in `IYALApp.swift`, `spec/tests.toml` | none | steps, limits, rounding, a saved value that is out of range falls back to 100% |
| GIT-GUTTER-2 | In the editor, a thin bar beside lines that changed against Git HEAD (green added, blue changed, red mark where lines were removed). Read only; hidden when the file is not in Git. View > Show Change Bars switches it off | FR-WS-008, AC-WORK-009, GIT-READONLY-001 | Aravind; Vignesh (L) | new `ChangeGutter.swift`, `EditorTextView.swift` (ruler hook), `spec/tests.toml` | GIT-GUTTER-1, ZOOM-1 | bar rectangles from a line change map when text moves (pure part); view checked by the macOS CI |

### Visual thread (Aravind-visual)

| ID | What the owner sees | Req / AC | Owner; review | Files allowed | Depends on | Linux test |
|---|---|---|---|---|---|---|
| DIAG-LAYOUT-1 | Nothing yet on screen: a layered automatic layout puts the nodes of a flowchart model at fixed, repeatable places (direction TD, LR, BT, RL; edge labels get room; loops and clusters of up to 200 nodes stay responsive, DIAG-UX-003) | FR-DIAG-001, AC-DIAG-001, AC-NFR-003, UXC-DIAG-01 section 8 | Aravind; Vignesh (L) | new `Diagrams/FlowchartLayout.swift`, tests in `Packages/DocumentEngine/Tests`, `spec/tests.toml` | MMD-1, MMD-2 (done) | same input gives the same positions; no two nodes overlap; a loop and a 200-node chart finish in the CPU-time budget |
| DIAG-EDITOR-1 | **Edit Diagram** on a Mermaid flowchart opens the editor in place (UXC-DIAG-01 CORE-D2): canvas, Add Node (Opt+Cmd+N), Add Connected Node (Tab), connect, delete, direction, rename by typing, inspector for shape and label, Show Source (Opt+Cmd+U), Done and Cancel. Every change is one typed edit with one undo step; unknown lines stay as they are | FR-DIAG-001, FR-DIAG-002, AC-DIAG-001, 002, 003, 005, 006, 007, AC-DOC-007 | Aravind; Vignesh (L; the file text only changes through `FlowchartEdits`, which was reviewed) | new `FlowchartEditorView.swift`, `FlowchartEditorModel.swift`, `FlowchartEditorModelTests.swift`, `MermaidDiagramView.swift` (the Edit button), `IYALApp.swift` (Diagram menu block), `spec/tests.toml`. **One hook line** in `WorkspaceView.swift` that swaps the editor area: wait for the UI thread's open PR, then add it | DIAG-LAYOUT-1 | model: selection, undo stack, Done writes the exact block text, Cancel writes nothing, an unknown line survives an edit round trip |
| PREVIEW-7-F4 | Footnote notes written inside a quote or a list, and notes with more than one paragraph, move to the end of the preview (also in HTML export) | FR-DOC-005, PREVIEW-7 | Aravind; Vignesh (L) | `MarkdownPreviewModel.swift`, `PreviewHTMLExporter.swift`, their tests | none (already READY on the board) | footnote cases in `MarkdownPreviewModelTests` |

If the visual thread has spare time: PREVIEW-8-F1 (cache the colours of code blocks by code and language) and PREVIEW-1-F7 (animated GIF first frame note). Both are on the board.

### Workspace thread (Karthik)

| ID | What the owner sees | Req / AC | Owner; review | Files allowed | Depends on | Linux test |
|---|---|---|---|---|---|---|
| GIT-GUTTER-1 | Nothing yet on screen: a **line change map** for the open file against Git HEAD (added, changed, removed-before-line), made from the existing read-only `GitDiff` and `UnifiedDiff`, kept in step when the user types (map moves with edits until the next real read) | FR-WS-008, AC-WORK-009, GIT-READONLY-001 | Karthik; Yazhini, Vignesh (R: runs git on a user folder, same safe settings as `GitStatus`) | new `Git/LineChangeMap.swift`, `GitDiff.swift`, tests, `spec/tests.toml` | PR 191 merged (same Git files) | map from a diff (renames, no newline at end, CRLF, binary, empty repository), moves after typing, a real temporary Git repository on Linux |
| AI-1 | Nothing yet on screen: the **local model request path** with no key: one provider-neutral interface (`send(request) -> stream of text`), a fake provider for tests, a loopback-only check, the request bound to a send ticket (`AIPolicy`), and the answer read into typed edit proposals (`AIEdits`). A local request that fails ends with an error and never goes to a remote provider | FR-AI-001, FR-AI-006, AC-AI-004, AC-AI-005, AC-AI-011, AC-SEC-004, AI-LOCAL-FIRST-001 | Karthik; Yazhini, Vignesh (R: model output is untrusted) | new files in the `AIPolicy` folder (no `Package.swift` change), tests in `AIPolicyTests`, `spec/tests.toml` | none. The real adapter (AI-1b) waits for question Q1 | local never falls back (a test that fails the local call and checks that no remote call is made); bad or oversize output is refused; a stopped request leaves the document unchanged |
| WSINDEX-1 | **Check Links, Linked From and Find in Workspace stay fast in big folders**: a per-file cache of headings and outgoing links in app storage, keyed by file identity, size and date. Delete the cache and the result is the same | AC-WORK-010, AC-WORK-011, AC-NFR-002 | Karthik; Yazhini (L: only app storage, nothing in the workspace) | new `Workspace/WorkspaceIndex.swift`, `WorkspaceIndexStore.swift`, tests, `WorkspaceLinkCheck.swift` (read through the index), `spec/tests.toml` | PR 194 merged (`WorkspaceModel` is shared) | build, change one file, rebuild gives the same index as a fresh build; a corrupt cache file is ignored and rebuilt; nothing is written inside the workspace |

### Contracts first (Nila; not one of the three build threads)

| ID | What | Req / AC | Why now |
|---|---|---|---|
| AI-0 | `UXC-AI-01`: assistant panel (scope picker, provider and local/remote label, answer view) and the change review sheet (accept, reject, accept some, undo) from UX-09 and UX-10 | FR-AI-001..006, AC-AI-003, 006..010 | Unblocks AI-2 (panel, Aravind-ui) after AI-1 |
| TERM-2 | `UXC-TERM-02`: terminal profiles (pick a profile, confirm a command, Open in new window). `TerminalProfile` (engine) is done; the contract says "later" | FR-TERM-008, AC-TERM-007, 008, 009, 018 | Unblocks TERM-PROFILE-1 (Karthik with Aravind-ui) |
| SVG-0 | `UXC-SVG-01`: basic SVG editing (select, move, resize, text, shapes) and how the source stays intact | FR-DIAG-006, AC-SVG-003, 004 | **FIRST in the backlog** (Q4 answered: NEXT-SVG-001) |

## 3. Order of work

Start now: GITMARK-1 (UI), DIAG-LAYOUT-1 (visual), AI-1 (workspace). Next: ZOOM-1, DIAG-EDITOR-1, GIT-GUTTER-1 (after PR 191), then GIT-GUTTER-2, WSINDEX-1 (after PR 194), PREVIEW-7-F4. That is **9 build items + 3 contracts**.
Other READY follow-ups that fit as fillers for Karthik: GIT-1-F1 to F3, MMD-F1, PREVIEW-1-F6, LINKS-UI-F2. TERM-HERE-F2 needs an Opus thread (C code).

## 4. Questions for the owner (not guessed; one card each when Arul asks)

| Q | Question | Recommended | Needed before |
|---|---|---|---|
| Q1 | Which local engine does the first AI release talk to: Apple's on-device model, or a local program on this Mac such as Ollama or LM Studio (loopback address)? | Apple's on-device model first: no extra program and no new package; needs a Mac check, so Linux tests use the fake provider. **ANSWERED: Apple's on-device model (AI-ENGINE-001, 2026-12-31)** | AI-1b (the real adapter) and AI-2 |
| Q2 | HTML export (FR-EXP-003) today shows pictures as their alt text. Allow local pictures to be written into the HTML file (as data, size limit, SVG after the allow-list)? This loosens the page security rule that only inline style is allowed | Yes, with a size limit; Yazhini reviews. **ANSWERED yes, with a size limit (EXPORT-IMG-001, 2026-12-31): EXPORT-2 is now READY** | EXPORT-2 |
| Q3 | GIT-READONLY-001 says status and diff only. Is a read-only **history of the open file** (last 50 commits, no write) also allowed? | No, keep to status and diff. **ANSWERED no (GIT-NOHISTORY-001, 2026-12-31): no history items in the backlog** | nothing planned |
| Q4 | Next big diagram work after the flowchart editor: basic SVG editing (FR-DIAG-006, P1, M4) or a second Mermaid diagram type (FR-DIAG-004, deferred to M3 by an earlier decision)? | SVG editing (contract SVG-0 first). **ANSWERED SVG editing (NEXT-SVG-001, 2026-12-31): SVG-0 is now FIRST in the backlog** | SVG-0 start |
