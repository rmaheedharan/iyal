# Backlog refill, round five (Kaviya, 2026-12-31)

Every item is inside approved requirements. None changes a file format, a security or privacy default, or an acceptance criterion, so none needs an owner card. Items that would need one are listed at the end and are not started.

Rules as before: one item = one thread = one branch `m0/<name>` = one PR. Pure logic goes in its own Linux-tested file; the Mac look is checked by CI and the owner hand check. "Lane" shows the hot files, so two items with the same lane do not run at the same time. Sonnet is the default model.

## A. UI and editor (first)

| ID | Item | Owner; review | Req / AC IDs | Files it may touch | Lane | Risk |
|---|---|---|---|---|---|---|
| R5-01 | **Editor zoom.** View > Bigger (Cmd+=), Smaller (Cmd+-), Actual Size (Cmd+0). Size 9 to 36 pt, step 1; one app setting for all windows; the status bar shows nothing new. Tamil text scales with it. | Aravind; Vignesh | FR-DOC-002; AC-DOC-005 | new `EditorZoom.swift` (pure clamp and step), `MarkdownStyler.swift` (font size input), `EditorTextView.swift`, `IYALApp.swift`, `EditorZoomTests.swift` | editor view | L |
| R5-02 | **Wrap Lines on/off.** View > Wrap Lines (Opt+Cmd+W). Default on. Off gives a horizontal scroll bar. App setting only; the file is not touched. | Aravind; Vignesh | FR-DOC-002; AC-DOC-005 | `EditorTextView.swift`, `EditorTools.swift`, `IYALApp.swift` | editor view | L |
| R5-03 | **Insert > Table of Contents.** Types a bullet list of links to every heading of the file (levels 2 to 4, GitHub anchors as in PREVIEW-6, repeated names get -1, -2) at the caret as one undo step. Not live: the user inserts it again to refresh. Code and front matter are skipped. | Aravind; Vignesh | FR-DOC-006; AC-DOC-009, AC-DOC-011 | new `TableOfContentsInserter.swift` (pure, uses `DocumentOutline`), `IYALApp.swift`, tests | menu only | L |
| R5-04 | **Format > Clear Formatting** (Ctrl+Cmd+\\). Takes bold, italic, strikethrough and code marks out of the selected lines, and a link `[text](url)` becomes `text`. Heading and list marks stay. Code fences, front matter and escaped marks are left alone. | Aravind; Vignesh | FR-DOC-002; AC-DOC-009 | new `FormatClearer.swift` (pure), `IYALApp.swift`, tests | menu only | L |
| R5-05 | **Edit > Copy as HTML** and **Copy as Rich Text** for the selection (or the whole file with no selection). Uses the same renderer as Export as HTML, so the result matches; local clipboard only, no network. | Aravind; Vignesh | FR-EXP-003; AC-DOC-009 | `PreviewHTMLExporter.swift` (one public call), `PreviewHTMLExport+Mac.swift`, `IYALApp.swift`, tests | export | L |
| R5-06 | **Status bar: line endings and encoding shown** (for example `UTF-8 · LF`; CRLF, a byte order mark and mixed endings are named). Display only. Click does nothing yet. | Aravind; Vignesh | FR-DOC-002, FR-DOC-004; AC-DOC-005 | `DocumentStatistics.swift`, `EditorTools.swift`, tests | status bar | L |
| R5-07 | **Current line highlight** (View > Highlight Current Line, default on): a soft band behind the caret line, which follows the system accent in light, dark and Increase Contrast. | Aravind; Vignesh | FR-DOC-002; AC-DOC-005 | `EditorTextView.swift`, `EditorTools.swift` | editor view | L |

## B. Workspace

| ID | Item | Owner; review | Req / AC IDs | Files it may touch | Lane | Risk |
|---|---|---|---|---|---|---|
| R5-08 | **Duplicate file.** File > Duplicate (Cmd+D on a sidebar row): `name copy.md`, `name copy 2.md` and so on. Uses the safe create core of SHIP-11(a) (never overwrites, symlink rule SYMLINK-001); the copy opens. One undo. | Karthik (core), then Aravind (menu); Vignesh, Yazhini | FR-WS-003; AC-WORK-007, AC-WORK-008, AC-WORK-009 | `WorkspaceFiles.swift`, `FileItemOperations.swift`, `WorkspaceModel+FileOperations.swift`, `SidebarView.swift`, tests | file operations | R |
| R5-09 | **Reveal in Sidebar.** Go > Reveal in Sidebar (Shift+Cmd+J): opens the folders above the open file, selects its row and scrolls to it. | Aravind; Vignesh | FR-WS-002; AC-WORK-002 | `SidebarView.swift`, `WorkspaceModel.swift` (small), `IYALApp.swift` | sidebar | L |
| R5-10 | **Back and Forward between documents.** Go > Back (Opt+Cmd+[) and Forward (Opt+Cmd+]): a list of the last 50 files opened in this window; a file that was deleted or moved is skipped with a quiet note. Kept in memory only; nothing is written. | Aravind; Vignesh | FR-WS-004; AC-WORK-016 | new `NavigationHistory.swift` (pure), `WorkspaceModel.swift` (small), `IYALApp.swift`, tests | menu and model | L |
| R5-11 | **Filter the sidebar by name.** A field at the top of the sidebar (Cmd+Opt+F focuses it); matches by the Quick Open ranking; folders with a match stay open; Escape clears. No change to the folder. | Aravind; Vignesh | FR-WS-002, FR-WS-007; AC-WORK-002, AC-IO-001 | `SidebarView.swift`, `QuickOpenMatcher.swift` (read only use), tests | sidebar | L |
| R5-12 | **Sidebar sort.** View > Sort By: Name (default), Date Modified, Kind. Folders stay first. App setting. | Aravind; Vignesh | FR-WS-002; AC-WORK-002 | `SidebarView.swift`, `WorkspaceFiles.swift` (listing order only), tests | sidebar | L |

## C. Visual: Markdown preview, Mermaid and SVG

| ID | Item | Owner; review | Req / AC IDs | Files it may touch | Lane | Risk |
|---|---|---|---|---|---|---|
| R5-13 | **Click a task box in the preview.** A click on `[ ]` or `[x]` in the preview toggles that one box in the file as one typed edit with its own undo step. The model checks the line still reads as before; if not, nothing changes. | Aravind; Vignesh | FR-DOC-005; AC-DOC-004, AC-DOC-009 | `MarkdownPreviewView.swift`, `MarkdownPreviewModel.swift`, `ListEditor.swift` (reuse), tests | preview | L |
| R5-14 | **Preview follows the caret.** The preview scrolls to the block of the editor caret (off while the user scrolls the preview by hand; View > Sync Preview Scroll, default on). | Aravind; Vignesh | FR-DOC-002; AC-DOC-005 | `MarkdownPreviewView.swift`, `MarkdownPreviewModel.swift` (source line to block map), `EditorTools.swift` | preview | L |
| R5-15 | **Mermaid flowchart reader (engine).** Reads the supported flowchart subset (`flowchart` or `graph`, TD/LR/TB/RL, `A[text]`, `A(text)`, `A{text}`, `-->`, `---`, `-->|label|`) into a model. Anything else (other diagram types, `subgraph`, `click`, styles) marks the whole fence "unsupported" and the source is kept as is. Never rewrites source. | Karthik; Vignesh | FR-DIAG-001, FR-DIAG-003; AC-DIAG-003, AC-DIAG-005 | new `Packages/DocumentEngine/Sources/Diagrams/MermaidFlowchart.swift`, `Package.swift`, tests with fixtures | engine | L |
| R5-16 | **Draw Mermaid flowcharts in the preview and the HTML and PDF export.** Layered layout (rank by depth, order by first use), boxes, diamonds, rounded boxes, arrows, edge labels; light and dark; VoiceOver reads nodes and edges as text. Unsupported fences keep today's code view with a one-line note. Read only; no editing yet. | Aravind; Vignesh | FR-DIAG-001, FR-DIAG-007; AC-DIAG-001, AC-DIAG-007 | new `MermaidLayout.swift` (pure), new `MermaidFlowchartView.swift`, `MarkdownPreviewView.swift`, `PreviewHTMLExporter.swift` (SVG output), tests | preview | R (own review of the layout cost: 500 nodes in under 1 s) |
| R5-17 | **SVG picture preview.** An `.svg` file opened from the sidebar shows as a picture (fit to window, Cmd+= and Cmd+- zoom, read only, "Show Source" opens it as text). Rendering never loads outside files or web addresses and never runs scripts. `![](x.svg)` in the Markdown preview uses the same rule. | Aravind; Vignesh, Yazhini | FR-DIAG-005, FR-DIAG-007; AC-SVG-001 | new `SVGPreviewView.swift`, `SVGSafety.swift` (pure: refuses `<script>`, `<foreignObject>`, `href` outside the file, `data:` and `file:`), `SidebarView.swift` (kind), `MarkdownPreviewView.swift`, tests with hostile fixtures (exploit strings go to the security repo, one-line pointer only) | preview and viewer | R |

## Order and limits

1. Start now (no overlapping lanes, at most 3 threads): R5-01, R5-09, R5-13. Next slots: R5-03, R5-04, R5-08 (Karthik core).
2. R5-02, R5-07 and R5-01 share `EditorTextView.swift`: one after the other. R5-09, R5-10, R5-11, R5-12 share `SidebarView.swift`/`WorkspaceModel.swift`: one after the other.
3. R5-15 (Karthik) runs in parallel with any UI item. R5-16 waits for R5-15 merged. R5-17 is independent but is the only item here that reads untrusted picture files, so it gets both reviewers.
4. Each item that adds a menu command also adds its row to the Quick Open command list if one exists by then; no new row is needed before.

## Not started: would need an owner card

- Anything that sends text to a remote service (AI chat, grammar check, translation).
- A setting that changes saved bytes (trim trailing spaces, add a final newline on save).
- Mermaid or SVG visual editing that rewrites the user's source (FR-DIAG-001 editing part, FR-DIAG-006): needs the ADR for source preservation first.
- Plugins, themes that load code, and an in-app update check.
