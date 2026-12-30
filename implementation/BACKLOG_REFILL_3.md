# Backlog refill 3 (Kaviya, 2026-12-30)

**Status:** PROPOSED. No new scope and no acceptance change. Every item traces to an existing requirement or acceptance ID. Rules are in `implementation/M1_BACKLOG.md` section 1 and the project rules (one task, one thread, one branch, one PR; Sonnet by default).

**Rule for all items:** each item adds NEW files only (plus its `spec/tests.toml` rows). It must not touch files that open PRs 195 to 219 change: `WorkspaceView`, `SidebarView`, `WorkspaceModel`, `IYALApp`, `EditorTextView`, `EditorTools`, `GitMarkIndex`, `FileItemOperations`, `WindowTabs`, `WorkspaceFiles`, `Flowchart*` files in `Diagrams/`. A menu or view hook that needs one of those files is a small follow-up after that PR merges. `spec/tests.toml` is shared: rebase before push.

**Check before start:** if an item is already on the latest release branch, close it and tell Arul.

## UI thread (Aravind)

| ID | Item | Files (new) | Acceptance |
|---|---|---|---|
| R3-UI-1 (in review: PR 222) | Go to Line: parse "12", "12:5" and "+3" (pure logic), clamp to the document, return a caret range. Menu hook later. | `Apps/macOS/IYAL/GoToLine.swift`, `IYALTests/GoToLineTests.swift` | Given 10 lines, "12" goes to the last line; "0" and "abc" are refused with a message; "12:5" clamps the column; works with CRLF and emoji lines. FR-DOC family, AC-DOC-009. |
| R3-UI-2 | Paste a URL over selected text makes `[selected](url)`. Only for http, https and mailto; never inside a code fence. | `PasteLinkRule.swift`, `PasteLinkRuleTests.swift` | Selected "docs" + pasted `https://a.b` gives `[docs](https://a.b)`; no selection, a code fence, or `javascript:` leaves the paste unchanged; one undo step. AC-DOC-005, AC-DOC-009. |
| R3-UI-3 (in review: PR 225) | Open file in Finder and "Copy Path" and "Copy Relative Path" strings: build the text only (relative to the workspace root, never leaks the home folder in the relative form). | `FilePathText.swift`, `FilePathTextTests.swift` | Relative path uses `/`, no leading slash, handles spaces and Tamil names; a file outside the root is refused. Traces to UXC-SHELL-01-S23 and M1-11 F3 (Copy Path items), not an AC-WORK ID. |

## Visual thread (Aravind with Karthik)

| ID | Item | Files (new) | Acceptance |
|---|---|---|---|
| R3-VIS-1 (in review: PR 224) | Mermaid fence finder: list every ```` ```mermaid ```` fence in a document with its line range and source, keep all other bytes. | `Packages/DocumentEngine/Sources/MarkdownParser/Diagrams/MermaidFenceScanner.swift` + tests | Finds fences with `~~~`, longer fences and indented fences; ignores a mermaid fence inside another fence; replace-by-range keeps every other byte equal. AC-DIAG-003, AC-DIAG-006. |
| R3-VIS-2 | Flowchart text outline for accessibility: "Node A, Start, connects to B (Yes), C" in reading order from the existing flowchart model (read only). | `.../Diagrams/FlowchartDescription.swift` + tests | Same model gives the same text each time; handles cycles, isolated nodes and an empty chart; new file `FlowchartDescription.swift`; existing Flowchart files untouched. AC-DIAG-008. |
| R3-VIS-3 | Diagram history: a small undo and redo stack of Mermaid source snapshots with a size cap (pure value type). | `.../Diagrams/DiagramHistory.swift` + tests | Push, undo, redo; a new edit after undo clears redo; cap of 100 drops the oldest; one step per user action. AC-DIAG-007. |
| R3-VIS-4 | SVG facts reader: width, height, viewBox and a "safe to preview" yes or no using the existing `SvgSanitizer` result. | `Apps/macOS/IYAL/SvgInfo.swift`, `IYALTests/SvgInfoTests.swift` | `viewBox` without width gives a size; units (`px`, `pt`, none) read; broken XML gives "not previewable", never a crash; script content is reported as removed. AC-SVG-001, AC-SVG-002. |
| R3-VIS-5 | SVG element inventory: list elements as "editable" (rect, circle, ellipse, line, path, text, g) or "kept, not editable" (all others). Used later by the editor so nothing is deleted by an unrelated edit. | `Apps/macOS/IYAL/SvgInventory.swift`, `IYALTests/SvgInventoryTests.swift` | Unknown and namespaced elements are listed as kept; counts are stable; the input bytes are never changed. AC-SVG-004. |

## Workspace thread (Karthik)

| ID | Item | Files (new) | Acceptance |
|---|---|---|---|
| R3-WS-1 (in review: PR 223) | Unused assets list: assets under the workspace that no Markdown file links to (uses existing `LinkScanner`; read only; no delete). | `Packages/DocumentEngine/Sources/MarkdownParser/Links/AssetUsage.swift` + tests | A linked image is not listed; an image linked only from a sub-folder note is not listed; links with `%20`, `./` and `../` resolve; a link to a missing file is ignored. AC-WORK-005, FR-WS family. |
| R3-WS-2 | Name clash check for create, rename and move: a name that differs only by case or Unicode form from a sibling is reported (macOS is case-insensitive). Pure check; the UI hook is a follow-up. | `Packages/DocumentEngine/Sources/MarkdownParser/Workspace/NameClash.swift` + tests | `Notes.md` vs `notes.md` clash; `é` composed vs decomposed clash; the same item is not a clash with itself; follows FILEOPS-CLASH-001. AC-WORK-007. |

## Order and limits

- The three lanes touch separate folders, so they can run in parallel (at most 3 threads).
- Already in review (PRs 222 to 225): R3-UI-1, R3-UI-3, R3-VIS-1, R3-WS-1. Do not start them again. Next picks: R3-VIS-2, R3-VIS-3, R3-WS-2.
- Hooks into menus and views (Go to Line, paste rule, Copy Path, name clash) are written as follow-up rows when the item merges, after the open PRs above land.
- Reviews by risk: UI and visual items one reviewer, one round. R3-WS-1 and R3-WS-2 touch workspace logic: Vignesh, plus Yazhini only if a file is written (they do not write).
