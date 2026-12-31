# Backlog refill, round six (Kaviya, 2026-12-31)

**Status:** PROPOSED. Every item is inside approved requirements. None changes a file format, a security or privacy default or an acceptance criterion, so none needs an owner card. Rules as in `implementation/M1_BACKLOG.md` section 1: one item = one thread = one branch `m0/<name>` = one PR; Sonnet by default.

**Rules for all items:**
- Pure logic in NEW files with Linux tests, plus rows in `spec/tests.d` / `spec/tests.toml`. Menu and view hooks are follow-up rows, because `IYALApp`, `EditorTextView`, `EditorTools`, `SidebarView`, `WorkspaceModel*` and `MarkdownPreview*` belong to open PRs.
- Nothing here writes a file into a workspace. Nothing here uses the network.
- **Check before start:** if the item is already on the latest release branch or in an open PR (rounds 1 to 5 included), close it and tell Arul.
- Test names in the last column are the cases a reviewer should see.

## A. Editor and Markdown tools (Aravind)

| ID | Item | New files | Req / AC | Linux test |
|---|---|---|---|---|
| R6-01 | **Sort Lines.** Edit > Sort Lines Ascending / Descending / Reverse for the selected lines. Tamil text sorts by Unicode order of the syllables, numbers inside a line by value ("a2" before "a10"). Only the selected whole lines change; the final newline stays. | `LineSorter.swift`, `LineSorterTests.swift` | FR-DOC-002; AC-DOC-009 | `a10,a2` gives `a2,a10`; empty selection returns no change; CRLF stays CRLF. |
| R6-02 | **Remove Duplicate Lines and Trim Trailing Spaces** for the selection. Two spaces at the end of a Markdown line are a hard break, so Trim keeps exactly two when asked ("keep line breaks") and never touches fenced code. | `LineCleaner.swift`, `LineCleanerTests.swift` | FR-DOC-002, FR-DOC-004; AC-DOC-009 | Fence content is unchanged; hard break kept in keep mode; second duplicate removed, first kept. |
| R6-03 | **Smart punctuation (opt-in).** A function that turns straight quotes into curly quotes and `--` into an en dash when the user chooses Format > Convert Quotes. Skips code spans, fences, links, URLs and front matter. Never automatic while typing (the Tamil and code writers would not want it). | `QuoteConverter.swift`, `QuoteConverterTests.swift` | FR-DOC-002, FR-DOC-004; AC-DOC-009 | `"hi"` becomes curly; a quote inside backticks stays; apostrophe in `don't` becomes a right single quote. |
| R6-04 | **Reflow paragraph.** Format > Hard Wrap to N columns (72, 80, 100) for the selected paragraphs, and Unwrap (join hard-wrapped lines). Lists, quotes, tables, headings and code are left as they are. Tamil words are never split inside a syllable. | `ParagraphReflow.swift`, `ParagraphReflowTests.swift` | FR-DOC-002, FR-DOC-004; AC-DOC-009 | List item keeps its indent on wrapped lines; a table is unchanged; wrap then unwrap gives the original paragraph. |
| R6-05 | **Move line or block up and down** (Opt+Cmd+Up and Down): move the selected lines, or a whole list item with its children, above or below the neighbour as one undo step. | `LineMover.swift`, `LineMoverTests.swift` | FR-DOC-002; AC-DOC-009 | Top line moved up returns no change; child items travel with the parent; last line without a newline stays valid. |
| R6-06 | **Select Word, Sentence, Paragraph, Block.** "Expand Selection" (Ctrl+Opt+Up) grows from the caret to word, sentence, line, paragraph, section (to the next heading of the same or higher level) and the document; "Shrink" goes back. Pure range functions. | `SelectionExpander.swift`, `SelectionExpanderTests.swift` | FR-DOC-002, FR-DOC-006; AC-DOC-005 | Tamil word with a combining sign is selected whole; a section stops before the next `##`; shrink after expand returns to the first range. |
| R6-07 | **Table: sort by column and add or delete a row or column.** Table menu on the caret table: Sort by Column (text or number), Insert Row Above/Below, Insert Column Left/Right, Delete Row/Column. Output is aligned like the existing formatter. Plain GFM only. | `TableEditor.swift`, `TableEditorTests.swift` | FR-DOC-005; AC-DOC-004, AC-DOC-009 | Alignment markers `:--:` stay; a cell with an escaped `\|` stays one cell; sort is stable. |
| R6-08 | **Image alt text and caption check.** A list of images in the document with no alt text (`![](a.png)`), each with its line, plus a "Fix" text that adds a placeholder alt from the file name. Read only. | `ImageAltScanner.swift`, `ImageAltScannerTests.swift` | FR-DOC-005, FR-DOC-007; AC-DOC-004 | Two empty alts listed with lines; an image inside a fence is ignored; `![x](a.png "t")` is not listed. |

## B. Workspace, search and links (Karthik)

| ID | Item | New files | Req / AC | Linux test |
|---|---|---|---|---|
| R6-09 | **Task list across the workspace.** A read only list of all open tasks (`- [ ]`) in all Markdown files: file, line, text, and done/open counts per file. Uses the existing scanner style; skips fences and front matter. | `Packages/DocumentEngine/Sources/MarkdownParser/Workspace/TaskIndex.swift` + tests | FR-WS-007, FR-DOC-005; AC-IO-001 | Counts 3 open, 2 done over 2 files; `- [X]` counts as done; a task in a fence is not counted. |
| R6-10 | **Headings index and duplicate heading check.** For one document: list headings with level and line, and warn when two headings of the same text make an ambiguous link anchor, or a heading level jumps (`#` to `###`). Read only. | `.../Workspace/HeadingChecker.swift` + tests | FR-DOC-006, FR-DOC-008; AC-DOC-011 | Two "Setup" headings give one warning with both lines; `#` then `###` gives a "level jump" note; a clean file gives none. |
| R6-11 | **Front matter reader.** Reads the simple `key: value` and `tags: [a, b]` lines of a leading `---` block into a read only model (title, tags, date). Anything it does not understand is kept as raw text and never rewritten. Used later for tag filter and the document title. | `.../MarkdownParser/FrontMatterReader.swift` + tests | FR-DOC-004, FR-DOC-003; AC-DOC-007 | CRLF block works; an unterminated block is not front matter; a nested map is returned as raw text; Tamil tags kept. |
| R6-12 | **Tag index.** From R6-11 and inline `#tag` words (not inside code, not headings, not URL fragments) build a map tag → files. Read only; no tag files written. Depends on R6-11. | `.../Workspace/TagIndex.swift` + tests | FR-WS-007; AC-IO-001 | `#todo` in prose counted; `# Title` heading is not a tag; `http://x/#top` is not a tag; tag case-insensitive. |
| R6-13 | **Replace preview (single file) as a pure planner.** Given text, a plain search string and options (match case, whole word), return the list of replacements with before and after context. No write. Replace in Workspace stays off (REPLACE-WS-001); this is only for the open document's Find and Replace. | `FindReplacePlanner.swift`, `FindReplacePlannerTests.swift` | FR-DOC-002; AC-DOC-009 | Whole word skips `cat` inside `catalog`; replacing with a longer text keeps the other ranges right; empty search gives nothing. |
| R6-14 | **Word and character goal.** A per document goal (for example 500 words) kept in app storage (not in the workspace), with a function that gives progress "320 of 500" from the existing statistics, and a "reached" flag. | `WritingGoal.swift`, `WritingGoalTests.swift` | FR-DOC-002; AC-WORK-010 | Goal 0 or negative means no goal; progress over 100% is capped for the bar, not for the text. |

## C. Export and visual (Aravind with Karthik)

| ID | Item | New files | Req / AC | Linux test |
|---|---|---|---|---|
| R6-15 | **Export Markdown as plain text.** File > Export > Plain Text: strips marks (headings, emphasis, link URLs kept in brackets, images as their alt text, tables as tab separated rows), one blank line between blocks. Pure; uses the existing parser. | `PlainTextExporter.swift`, `PlainTextExporterTests.swift` | FR-EXP-003; AC-IO-004 | `**a** [b](u)` gives `a b (u)`; a table row gives tabs; a code fence keeps its text. |
| R6-16 | **Mermaid sequence diagram and pie chart readers (read only).** Reads `sequenceDiagram` (participants, `->>`, `-->>`, notes) and `pie` (title, labels, values) into a model with counts. Anything else marks the fence "unsupported" and the source stays as is. Never rewrites source. Drawing is a later item. | `.../Diagrams/MermaidSequence.swift`, `MermaidPie.swift` + tests with fixtures | FR-DIAG-001, FR-DIAG-003; AC-DIAG-003, AC-DIAG-005 | Three participants and four messages are counted; `loop` blocks mark the fence unsupported; pie values that are not numbers mark it unsupported. |
| R6-17 | **SVG simple shapes list for the inspector.** From the element inventory (R3-VIS-5) build rows "Rectangle 40 x 20 at 10, 10" for the editable shapes (rect, circle, ellipse, line, text), in file order. Read only. Depends on R3-VIS-5 merged. | `SvgShapeSummary.swift`, `SvgShapeSummaryTests.swift` | FR-DIAG-005; AC-SVG-001 | A `rect` with `rx` is described; a `path` is listed as "Path (not editable)"; units like `px` are read, `%` is shown as written. |

## Order and limits

1. Start now (different files, at most 3 threads): R6-09, R6-01, R6-15. Next: R6-11 then R6-12; R6-10; R6-04; R6-07.
2. R6-12 waits for R6-11. R6-17 waits for R3-VIS-5. All others are independent.
3. Each pure item gets one reviewer (Vignesh). R6-02, R6-04 and R6-13 change the user's text, so they get a second look from Yazhini only if the item touches the save path (it does not here).
4. Wiring into menus and views is one small follow-up PR per lane after the lane's open PRs merge.

## Not started: would need an owner card

- Anything that sends text to a remote service (grammar check, translation, AI).
- Replace in Workspace across files (REPLACE-WS-001 says not now).
- A setting that changes saved bytes on save (trim spaces or add a final newline automatically).
- Writing tags or goals into the user's files or folders.
