# Backlog refill, round seven (Kaviya, 2026-12-31)

**Status:** PROPOSED. Every item is inside approved requirements. None changes a file format, a security or privacy default or an acceptance criterion, so none needs an owner card. Rules as in `implementation/M1_BACKLOG.md` section 1: one item = one thread = one branch `m0/<name>` = one PR; Sonnet by default.

**Rules for all items:**
- Pure logic in NEW files with Linux tests, plus rows in `spec/tests.toml`. Menu and view hooks are follow-up rows, because `IYALApp`, `EditorTextView`, `EditorTools`, `SidebarView`, `WorkspaceModel*` and `MarkdownPreview*` belong to open PRs.
- Nothing here writes a file into a workspace. Nothing here uses the network.
- **Check before start:** if the item is already on the latest release branch or in an open PR (rounds 1 to 6 included), close it and tell Arul. Already built, so not repeated: Sort, Reverse and Remove Duplicate Lines (`LineEditor`), Comment toggle, Date insert, Footnote insert, Heading shift, Task toggle, Change Case.
- Test names in the last column are the cases a reviewer should see.

## A. Editor and Markdown tools (Aravind)

| ID | Item | New files | Req / AC | Linux test |
|---|---|---|---|---|
| R7-01 | **Convert List Type and Renumber.** Format > Lists: Bullets, Numbers, Task List for the selected list lines; "Renumber" fixes `1. 1. 3.` to `1. 2. 3.`. Nested levels are kept and counted on their own. | `ListConverter.swift`, `ListConverterTests.swift` | FR-DOC-002, FR-DOC-001; AC-DOC-009 | Bullets to numbers keep the indent; a nested list restarts at 1; a code fence inside an item is untouched. |
| R7-02 | **Links: inline to reference style and back.** `[a](https://x)` becomes `[a][1]` with `[1]: https://x` at the end of the document; the reverse for the selection. Repeated URLs share one number. Anything the function does not understand stays as written. | `LinkStyleConverter.swift`, `LinkStyleConverterTests.swift` | FR-DOC-004, FR-DOC-008; AC-DOC-004 | Same URL twice gives one definition; a link in a code span stays; reverse puts back the title `"t"`. |
| R7-03 | **Copy Table as CSV or TSV.** Edit > Copy Table as CSV / TSV for the table at the caret. Cells with a comma, quote or line break are quoted; the header row is the first CSV row. | `TableExporter.swift`, `TableExporterTests.swift` | FR-DOC-005; AC-DOC-004, AC-DOC-009 | Cell `a,b` is quoted; a Tamil cell is kept as is; alignment row is not exported. |
| R7-04 | **Tidy Document (preview first).** A function that lists the clean-ups it would make: three or more blank lines to one, tabs at line start in lists to spaces, no final newline added, bare `\r` fixed. Returns the new text and a count; the menu shows "N changes" and applies only when the user chooses. Never runs on save. | `DocumentTidy.swift`, `DocumentTidyTests.swift` | FR-DOC-004, FR-DOC-002; AC-DOC-009 | Fence content is unchanged; CRLF file stays CRLF; a clean file gives zero changes. |
| R7-05 | **Reading time and counts.** Words, characters, sentences, paragraphs and "about 4 min read" for the selection and the document. Tamil text is counted by words (not by syllables); the speed is one constant in one place. Read only. | `ReadingTime.swift`, `ReadingTimeTests.swift` | FR-DOC-002; AC-WORK-010 | 0 words gives "less than 1 min"; front matter and fences are not counted as prose; selection of 20 words gives 1 min. |
| R7-06 | **Paste rich text as Markdown.** Turns an HTML fragment from the pasteboard into Markdown: headings, paragraphs, bold, italic, links, lists, code, quotes, images (as `![alt](src)`), simple tables. `script`, `style` and unknown tags drop their tags and keep text. No network, no script runs. Menu: Edit > Paste as Markdown (the normal paste is not changed). | `HTMLToMarkdown.swift`, `HTMLToMarkdownTests.swift` | FR-DOC-002, FR-DOC-003; AC-DOC-009 | `<script>` content is dropped; `<ul>` nested two levels; `<a>` without href gives plain text; unclosed tags do not hang. |

## B. Workspace, files and session (Karthik)

| ID | Item | New files | Req / AC | Linux test |
|---|---|---|---|---|
| R7-07 | **Footnote checker.** For one document: `[^a]` used but never defined, defined but never used, and defined twice. Each finding has its line. Skips fences and code spans. Read only. | `.../Workspace/FootnoteChecker.swift` + tests | FR-DOC-005, FR-DOC-004; AC-DOC-004 | A used-only note and a defined-only note give two findings; `[^1]` in a fence is ignored. |
| R7-08 | **Link statistics.** From the existing link scan: for each file the number of links out and in, the most linked files (top 10) and files with no links out. Read only; no files written. Not the same as the unlinked list (R4-WS-1). | `.../Workspace/LinkStatistics.swift` + tests | FR-DOC-008, FR-WS-007; AC-IO-001 | Hub file with 3 incoming links is first; a link to a missing file is not counted as incoming; self link is ignored. |
| R7-09 | **Recent menu titles that tell files apart.** When two recent files have the same name, the menu shows the parent folder too ("notes.md — Work" and "notes.md — Home"); the full path is the tooltip. Pure title builder over `RecentFiles`. | `RecentTitles.swift`, `RecentTitlesTests.swift` | FR-WS-006; AC-WORK-017 | Two `notes.md` get different titles; unique names have no suffix; a path with a Tamil folder name works. |
| R7-10 | **Window frame restore, safe.** A pure function that takes the saved window frame and the current screens and returns a frame that is fully visible (moved or shrunk if the screen was unplugged), with a minimum size. Storage stays in app storage, never in the workspace. | `WindowFrameRestore.swift`, `WindowFrameRestoreTests.swift` | FR-WS-004; AC-WORK-016 | Frame on a missing second screen moves to the main screen; a frame larger than the screen is shrunk; a good frame is returned unchanged. |
| R7-11 | **Folder as one document (plan).** A planner that joins the Markdown files of a folder in name order into one Markdown text: a heading per file (file name or its first heading), a blank line between, no link rewriting. Used later by Export. Returns the text and a list of the files used. Read only. | `.../Export/FolderJoin.swift` + tests | FR-EXP-002, FR-DOC-003; AC-IO-004 | Order is stable (natural order: `2.md` before `10.md`); a non-Markdown file is skipped; an empty folder gives an empty result. |
| R7-12 | **Folder facts.** For a folder: number of Markdown files, other files, subfolders, total size and total words, newest change. Read only; used for a "Get Info" panel later. | `.../Workspace/FolderFacts.swift` + tests | FR-WS-002; AC-IO-001 | Counts for a tree of 3 files and 1 subfolder; a symbolic link is counted once and not followed outside the workspace. |

## C. Mermaid readers (Karthik, read only; drawing is later)

| ID | Item | New files | Req / AC | Linux test |
|---|---|---|---|---|
| R7-13 | **Diagram type detector.** Reads the first line of a Mermaid fence and returns the type (`flowchart`, `sequenceDiagram`, `pie`, `stateDiagram-v2`, `mindmap`, `erDiagram`, `classDiagram`, `gantt`, other) and a plain sentence for the preview badge: "Shown as source: gantt is not drawn yet". Skips comment lines (`%%`) and a leading `---` config block. Never rewrites source. | `.../Diagrams/MermaidKind.swift` + tests | FR-DIAG-003, FR-DIAG-004; AC-DIAG-003 | A `%%` comment first line is skipped; `graph TD` is a flowchart; an empty fence gives "empty". |
| R7-14 | **State diagram reader.** Reads `stateDiagram-v2`: states, transitions with labels, `[*]` start and end. Anything else (composite states, forks, notes) marks the fence "unsupported". | `.../Diagrams/MermaidState.swift` + tests | FR-DIAG-004, FR-DIAG-003; AC-DIAG-003 | Four states and five transitions are counted; a composite `state X {` is unsupported; `[*] --> A` sets the start. |
| R7-15 | **Mind map reader.** Reads `mindmap`: indent levels give the tree; node text with simple shape marks (`(text)`, `[text]`) is read as the text. Returns the tree and the node count. Good for the ideation use. | `.../Diagrams/MermaidMindmap.swift` + tests | FR-DIAG-004, FR-DIAG-003; AC-DIAG-003 | Three levels read as a tree; a tab and spaces mix is unsupported; Tamil node text is kept. |
| R7-16 | **ER diagram reader.** Reads `erDiagram`: entities with attributes and relations (`\|\|--o{`) with labels. Unknown relation marks make the fence "unsupported". | `.../Diagrams/MermaidER.swift` + tests | FR-DIAG-004, FR-DIAG-003; AC-DIAG-003 | Two entities and one relation counted; an attribute with a key `PK` is read; a bad cardinality mark is unsupported. |

## Order and limits

1. Start now (different files, at most 3 threads): R7-13, R7-07, R7-01. Next: R7-14, R7-06, R7-09, R7-10.
2. All items are independent. R7-14 to R7-16 are easier after R7-13 (they share the type names), but do not wait for it.
3. Each pure item gets one reviewer (Vignesh). R7-06 reads data from the pasteboard, so Yazhini looks at it once (untrusted HTML), not at the save path.
4. Wiring into menus and views is one small follow-up PR per lane after the lane's open PRs merge.

## Not started: would need an owner card

- Anything that sends text to a remote service (grammar check, translation, AI).
- Tidy or trim that runs by itself on save (R7-04 runs only when the user chooses).
- Replace in Workspace across files (REPLACE-WS-001 says not now).
- Templates and snippets (FR-DOC-009, later milestone).
