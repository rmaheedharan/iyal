# Backlog refill 4 (Kaviya, 2026-12-30)

**Status:** PROPOSED. No new scope and no acceptance change. Every ID below was checked against `spec/requirements.toml` and `spec/acceptance.toml`. Rules are in `implementation/M1_BACKLOG.md` section 1 (one task, one thread, one branch, one PR; Sonnet by default).

**Rule for all items:** NEW files only, plus `spec/tests.toml` rows. Do not touch files of open PRs 195 to 232: `WorkspaceView`, `SidebarView`, `WorkspaceModel*`, `IYALApp`, `EditorTextView`, `EditorTools`, `GitMarkIndex`, `FileItemOperations`, `WindowTabs`, `WorkspaceFiles`, `WorkspaceSearch`, `Flowchart*`, the AI assistant files, `MarkdownPreview*`. Menu and view hooks are follow-up rows after the open PRs merge. `spec/tests.toml` is shared: rebase before push. **Check before start:** if an item is already on the latest release branch, close it and tell Arul.

## UI thread (Aravind), 5 items

| ID | Item | New files | Acceptance and requirement |
|---|---|---|---|
| R4-UI-1 | **Settings values.** Pure preferences type for the future Settings window (Cmd+,): editor font size, wrap lines on or off, preview font size. Saved in UserDefaults (never in the workspace). Out of range or wrong-type stored values fall back to the default. | `EditorPreferences.swift`, `EditorPreferencesTests.swift` | AC-WORK-010 (state stored outside the workspace), AC-UX-007 (one source of truth for sizes). FR-DOC-002. Test: size 3 clamps to the lowest, "abc" in storage gives the default, reset restores defaults. |
| R4-UI-2 | **Export file name.** Suggested name for PDF, HTML and DOCX export from the document name: keeps Tamil letters, removes `/` and `:`, adds the right extension, adds " 2", " 3" if the name is taken. Pure. | `ExportFileName.swift`, `ExportFileNameTests.swift` | AC-IO-004, AC-IO-005. FR-EXP-003, FR-EXP-004. Test: `தமிழ் குறிப்பு.md` gives `தமிழ் குறிப்பு.pdf`; `a/b:c.md` gives `a-b-c.pdf`; taken name gives `... 2.pdf`; empty name gives "Untitled". |
| R4-UI-3 | **Insert Table of Contents text.** Builds a nested Markdown list of links from the headings (levels 2 to 4), with the same heading slugs as the existing `LinkResolver.slug`, and a repeated heading gets `-1`. Headings inside code fences are skipped. Pure; the menu hook is a follow-up. | `TableOfContentsBuilder.swift`, `TableOfContentsBuilderTests.swift` | AC-DOC-011, FR-DOC-006. Test: two headings "Setup" give `#setup` and `#setup-1`; a `#` line inside a fence is ignored; a document with no headings gives an empty result. |
| R4-UI-4 | **Copy as HTML.** Turns the selected Markdown into an HTML fragment for the pasteboard (plain text stays Markdown). Calls the existing HTML exporter read only. | `CopyAsHTML.swift`, `CopyAsHTMLTests.swift` | FR-DOC-002 (copy and paste), AC-DOC-009. Test: `**a**` gives `<strong>a</strong>`; `<script>` in the text is escaped; empty selection gives nothing. |
| R4-UI-5 | **Window layout rules.** Pure function from window width to which panels show (sidebar, preview, inspector) and their widths, for compact MacBook, typical laptop, large display, full screen. The editor always stays usable. | `WindowLayoutRules.swift`, `WindowLayoutRulesTests.swift` | AC-UX-006, UX_SPECIFICATION section 13. Test: at 800 wide the inspector hides first, then the preview; the editor is never under its minimum (520). |

## Visual thread (Aravind with Karthik), 2 items

| ID | Item | New files | Acceptance and requirement |
|---|---|---|---|
| R4-VIS-1 | **Mermaid starter snippets.** Text for a new flowchart (top-down and left-right) that the existing scanner and parser read back without loss; used later by an "Insert Diagram" menu. | `Packages/DocumentEngine/Sources/MarkdownParser/Diagrams/MermaidTemplates.swift` + tests | AC-DIAG-003, AC-DIAG-005. FR-DIAG-001, FR-DIAG-002. Test: each snippet parses to a model and serializes to the same text. |
| R4-VIS-2 | **SVG preview size.** Fit an SVG into a preview width keeping the aspect ratio; no upscaling past 100%; a missing or zero size uses a safe default. Pure. | `Apps/macOS/IYAL/SvgPreviewSizing.swift`, `IYALTests/SvgPreviewSizingTests.swift` | AC-SVG-001. FR-DIAG-005. Test: 2000x1000 into 500 gives 500x250; 100x50 stays 100x50; width 0 gives the default; a tall image obeys a max height. |

## Workspace thread (Karthik), 2 items

| ID | Item | New files | Acceptance and requirement |
|---|---|---|---|
| R4-WS-1 | **Unlinked notes list.** Documents that no other Markdown file links to (read only, uses `LinkScanner`; no delete). Index and README can be excluded by the caller. | `Packages/DocumentEngine/Sources/MarkdownParser/Links/UnlinkedDocuments.swift` + tests | FR-DOC-008, AC-WORK-002 (browse the workspace). Test: a note linked from a sub-folder is not listed; a self-link does not count; links with `%20`, `./`, `../` and `#heading` resolve. |
| R4-WS-2 | **Broken link suggestions.** For a link to a missing file, suggest up to 3 existing files with the closest name (case and Unicode form ignored, same folder first). Pure; no edit is made. | `.../Links/LinkSuggestions.swift` + tests | FR-DOC-008, AC-WORK-005 (relative references). Test: `notes/Plan.md` missing and `notes/plan.md` present gives that file first; result is stable; no suggestion when nothing is close. |

## Order and review

- The three lanes use separate folders and can run in parallel (at most 3 threads). Suggested first picks: R4-UI-2, R4-UI-3, R4-WS-1.
- Review by risk: all items are pure and read only, so one reviewer, one round (Vignesh). R4-UI-4 gets a quick security look at the HTML escaping (Yazhini) in the same round.
- Hooks (Settings window, export dialog name, TOC menu, Copy as HTML menu, layout use in `WorkspaceView`, Insert Diagram, broken link fix list) are follow-up rows after PRs 195 to 232 land.
