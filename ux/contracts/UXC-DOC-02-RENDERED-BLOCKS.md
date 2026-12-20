# UXC-DOC-02: Rendered View, Basic Blocks (Core-1)

**Author:** Nila (UX). **Date:** 2026-12-20. **Status:** DRAFT for Aravind (CORE-R1), Karthik (edit model), Iniya (tests), Vignesh (review).
**Refines:** `ux/screens/UX-04-DOCUMENT-EDITOR.md`. **Does not** add, remove or change any requirement or acceptance criterion.
**Traces:** AC-DOC-001, 002 (Core-1 list), FR-DOC-001 (P0), FR-DOC-004 (source bytes), AC-DOC-006..010 (edit, save, bytes: owned by the M1 editor tasks, not changed here).
**Also gives:** the "block visuals" condition of EDITOR-TK2-001 (condition 5). It says **what the blocks look like and how they act**. It does not pick how they are built (layout fragments or attachment views): that is the block-visuals spike, Aravind and Karthik.
**Scope:** headings, paragraphs, bold, italic, strikethrough, inline code, links, ordered / unordered lists (and task lists), blockquotes, fenced code blocks, horizontal rules. **Later (not here):** tables, images, outline, link navigation features, SVG (FR-DOC-005..008). Mermaid blocks are in UXC-DIAG-01.
**Not checked:** HIG points are from working knowledge; check on a Mac. This note was written without a running build.

## 1. Rule of the whole view

- DOC-G01. The user sees formatted text. Normal typing and formatting never show Markdown marks (`#`, `**`, `_`, `` ` ``, `>`, `-`, `1.`, ``` fences) in the text (AC-DOC-001). The user can do every action in section 3 without knowing Markdown.
- DOC-G02. The file on disk is ordinary Markdown. Only what the user changed is rewritten; everything else keeps its exact bytes (FR-DOC-004, AC-DOC-006). The view never "tidies" the file on open or on save.
- DOC-G03. Typing Markdown by habit still works as a shortcut (see 4), and the marks then vanish into formatting. The user is never forced to type marks.
- DOC-G04. **Safe fallback:** anything the view cannot edit safely (unknown constructs, HTML blocks, footnotes, front matter, tables until their milestone, Mermaid until UXC-DIAG-01) is shown as a **source block** (section 5) and saved unchanged. It is never dropped, hidden or rewritten.
- DOC-G05. **Whole-document escape hatch:** View > **Show Markdown Source** / **Hide Markdown Source** (menu title flips; shortcut **Option+Cmd+U**). It shows the same document as styled Markdown source, edited as text. Caret and scroll position stay. This is the fallback if a block cannot be edited in the rendered view, and the way for power users to see the file. It is a view mode, not a different document: undo history is shared. (Pending Q1.)
- DOC-G06. **If the team finds (risk 4 of the Core-first plan) that the rendered view cannot keep the source bytes exact, ship "styled source" (DOC-G05 as the only view) and report it to the owner.** Do not ship a rendered view that rewrites files.

## 2. Look of each block

All sizes are the system text styles so they follow Text Bigger / Smaller / Actual Size and Dynamic Type-like scaling (UXC-SHELL-01 View menu). Body text 15 pt at default; line height 1.4. Content column is centered, readable width at most 720 pt; wider windows add side margin, narrower ones fill the window with 20 pt margins.

| ID | Block | Look | Notes |
|---|---|---|---|
| DOC-B01 | Paragraph | Body text, 10 pt space after. | |
| DOC-B02 | Headings 1 to 6 | Default sizes 28, 22, 19, 17, 15, 15 pt, defined as system text styles and scaled with Text Bigger/Smaller (not fixed points). H1 to H4 semibold, H5 and H6 semibold with secondary colour for H6. Space above 18 pt, below 6 pt. | Level is stored by the Markdown heading level; the look never decides it. |
| DOC-B03 | Bold, italic, strikethrough | Bold weight, italic slant, line through. Nested bold + italic works. | Text colours do not change. |
| DOC-B04 | Inline code | Monospaced, a light fill behind (secondary fill), 2 pt padding. | Copy keeps the text without backticks (plain copy) and with backticks when pasting into another Markdown app: see 6. |
| DOC-B05 | Link | System link colour and underline. Cmd+click opens it (web link in the default browser; link to another file in the workspace opens that file, later). Plain click places the caret. | No tooltip with the marks. The URL is shown in a small popover when the caret is in the link (section 3, DOC-F05). |
| DOC-B06 | Unordered list | Bullet marker drawn by the view (disc, then circle, then square by depth), 20 pt indent per level. | The marker is not editable text. |
| DOC-B07 | Ordered list | Number drawn by the view, right-aligned to a common column, "1." style. | The number shows the **real** number from the saved order; see Q2 for "1. 1. 1." files. |
| DOC-B08 | Task list item | A native checkbox control before the text. Click or Space toggles it. | Toggle is one undoable edit; it changes only the `[ ]` / `[x]` characters. |
| DOC-B09 | Blockquote | 3 pt vertical bar on the leading edge in secondary colour; text indented 12 pt; body text in secondary-leaning colour (contrast still at least 4.5:1). | Nesting adds a bar per level. |
| DOC-B10 | Fenced code block | Monospaced, full-column rounded rectangle (6 pt radius) with a fill, 10 pt padding. No wrapping by default: long lines scroll sideways inside the block. Language name (if any) in small secondary text, top trailing, and a **Copy** button that appears on hover or focus (also in the context menu). | No syntax colouring in Core-1 (later). The language label is editable via a small popup (DOC-F07). |
| DOC-B11 | Horizontal rule | A thin line across the column, 1 pt, separator colour, 12 pt space around. | The caret can sit before or after; Backspace after it deletes it. |
| DOC-B12 | Hard line break, soft break | Soft break (single newline inside a paragraph) is shown as a space; a hard break as a line break. | Pressing Return makes a new paragraph; Shift+Return makes a hard line break. |

Colours follow Light and Dark. No custom colours in the document file (no front-end styling is saved).

## 3. Doing it: formatting commands (AC-DOC-002)

Every item below exists as a **menu command with a shortcut** and, where it fits, in a **formatting bar**. Menu: **Format** (present from the day this ships; not empty before).

| ID | Command | Shortcut | Where |
|---|---|---|---|
| DOC-F01 | Bold | Cmd+B | Format menu, bar |
| DOC-F02 | Italic | Cmd+I | Format menu, bar |
| DOC-F03 | Strikethrough | Shift+Cmd+X | Format menu, bar |
| DOC-F04 | Inline Code | Cmd+E is taken by Find. Use **Shift+Cmd+K**. | Format menu, bar |
| DOC-F05 | Add / Edit Link… | Cmd+K | Format menu, bar. Opens a small popover (not a sheet) with one URL field and **Done**, **Remove Link**. With text selected, the text stays; with none, a Text field also shows. A link in a document is edited the same way: place the caret in it and press Cmd+K. |
| DOC-F06 | Heading 1..6, Paragraph | Cmd+1 and Cmd+2 are used by the shell contract (Focus Sidebar/Document); the rest are kept free here to avoid a half-used range. Use **Option+Cmd+1..6** and **Option+Cmd+0** for Paragraph. | Format > Heading submenu, bar popup |
| DOC-F07 | Code Block | Shift+Option+Cmd+C | Format menu, bar. In a code block, the language popup is on the block. |
| DOC-F08 | Bulleted List, Numbered List, Task List | Shift+Cmd+7, Shift+Cmd+8, Shift+Cmd+9 | Format > List submenu, bar |
| DOC-F09 | Quote | Option+Cmd+. | Format menu, bar |
| DOC-F10 | Horizontal Rule | Format menu only | |
| DOC-F11 | Increase / Decrease List Level (indent) | Tab / Shift+Tab inside a list item; Cmd+] and Cmd+[ also | Format > List |

Shortcut note: these follow common Mac writing apps but were not checked against the approved shortcut map or the system on a real Mac. Aravind and Iniya check for clashes before build. Cmd+K is Add Link here and Clear Screen in the terminal (UXC-TERM-01); the focused area decides, and neither menu item is enabled in the other area.

Rules for all of them:

- DOC-F20. Menu items are always shown; unavailable ones are disabled. A toggle shows a check mark (Bold is checked when the whole selection is bold). Mixed selection shows a dash.
- DOC-F21. **No focus loss.** After a toolbar or menu command the caret and selection remain in the text and keep focus. The formatting bar is not in the key-view loop for typing; it is reachable by F6 and VoiceOver (AC: UX-04 "No focus loss after toolbar/menu operations").
- DOC-F22. The formatting bar is a native toolbar item group in the window toolbar (not a floating HTML bar), customisable by the user (UXC-SHELL-01 toolbar rules). It can also be hidden (View > Hide Toolbar).
- DOC-F23. Each command is one undo step (Cmd+Z / Shift+Cmd+Z). Undo restores the exact previous bytes of that part of the file. Typing is grouped by the editor's undo-grouping rule (EDITOR-TK2-001 condition 7).
- DOC-F24. A command that cannot apply (for example Heading inside a code block) is disabled, never silently ignored.

## 4. Typing shortcuts and keys

- DOC-T01. Return in a list item makes a new item. Return on an **empty** item ends the list. Return at the end of a heading makes a normal paragraph.
- DOC-T02. Backspace at the start of a list item removes the marker (one step: item becomes paragraph text), then another step joins it to the previous paragraph. Same at the start of a quote and a heading (turns into a paragraph first).
- DOC-T03. Typing `# ` at the start of a line makes a heading; `- ` or `* ` a bullet; `1. ` a numbered item; `> ` a quote; ``` ``` ``` a code block; `---` a rule; `**text**` and `_text_` become bold and italic once the closing mark is typed. Each is **one undoable step, and Cmd+Z once puts back the typed characters** (so the user can undo the "magic"). This respects the guard for automatic changes (TEXTSUBST-001 / M1-33): nothing converts inside a code block or inline code.
- DOC-T04. Marked text (IME composition, for example Tamil) is never converted or restyled until it is committed (EDITOR-TK2-001 condition 6).
- DOC-T05. Arrow keys move over **visible** characters only; the hidden marks are never a caret stop. A left-arrow from the first character of a list item goes to the end of the previous line, not into the marker.
- DOC-T06. Tab inside a code block inserts a tab character; Tab in a list item indents it (T11). Tab elsewhere moves normally (focus rules of UXC-SHELL-01 apply when the caret is not in text).
- DOC-T07. Paste: plain text pastes as text (marks in it that form Markdown are **not** converted automatically; the user can choose Edit > Paste as Markdown, later). Rich text from other apps pastes as plain text with its line structure in Core-1 (no conversion of formatting); this is the safe default, and Q3 asks if the owner wants more.
- DOC-T08. Copy: plain text for other apps; the Markdown form is also put on the pasteboard so IYAL-to-IYAL paste keeps formatting.

## 5. Source blocks (the safe fallback, DOC-G04)

- DOC-U01. An unsupported or unsafe construct is shown as a **source block**: monospaced text on a fill like a code block, with a small label at the top trailing: "Markdown source" (or "Front matter", "HTML", "Footnote", "Table (editing comes later)", "Diagram (see UXC-DIAG-01)"). The label tells the user why it looks different.
- DOC-U02. The text in a source block is editable as plain text, unless it is front matter and is read-only in Core-1 (then it shows a lock symbol and its label says "Front matter, kept as is"). Whatever is typed is saved as typed.
- DOC-U03. A source block is never converted into another look without the user choosing an action (nothing happens on its own).
- DOC-U04. VoiceOver reads it as "Markdown source, code" with the label.

## 6. Selection and copy details

- DOC-S01. Selection across blocks works as in any text view, including across a list, a quote and a code block. Selecting all and typing replaces everything (one undo step).
- DOC-S02. Dragging text moves it, as the system does; Option-drag copies.
- DOC-S03. Cmd+C of a selection that includes inline code or a bold word gives plain text without marks, plus the Markdown form on the pasteboard (T08).

## 7. States

| ID | State | What the user sees |
|---|---|---|
| DOC-ST01 | Empty file | Empty page with a placeholder line "Start writing…" in secondary text, caret in place. The placeholder is not saved. |
| DOC-ST02 | Loading a large file | The first screen appears first; a progress mark is not shown for under 1 s. If the whole file takes longer than 1 s, a thin progress bar under the toolbar. Typing is allowed once the part around the caret is ready (M1 editor tasks decide the engineering; this is the visible rule). |
| DOC-ST03 | File not valid UTF-8 / cannot be read / render failure | The UXC-SHELL-01 D04..D09 messages apply. If the rendered view fails on a file, the view falls back to Show Markdown Source for that file with a banner: "IYAL could not show this document formatted. You can still edit it as Markdown source." No data is lost. |
| DOC-ST04 | Changed on disk while open | UXC-EDIT-01 and the shell contract rules apply. This note adds nothing. |
| DOC-ST05 | Read-only file | Formatting commands are disabled; typing does nothing; the title shows "Locked" as the system does. |

## 8. Accessibility

- DOC-X01. The text view is a real text view (VoiceOver reads and navigates by character, word, line; Rotor lists headings, links, lists). Heading levels are exposed as the heading level. Links as links.
- DOC-X02. Lists read as "list, n items", item "n of m" with its marker text ("bullet", "3."). Task items read as a checkbox with "checked / not checked".
- DOC-X03. The code block reads as a code region. Its Copy button has a label ("Copy code") and is reachable with VoiceOver and keyboard (Tab inside the block does not move to it because Tab is a character there: use the VoiceOver rotor, F6 region keys, and the context menu).
- DOC-X04. All formatting commands exist in the menu (so no function depends on a toolbar the user cannot reach).
- DOC-X05. Colours reach contrast 4.5:1 (body, quote, link, inline code, code block, secondary text). Check marks and bars never carry meaning alone: the checkbox has a state value, the quote has an accessible label "block quote".
- DOC-X06. Reduce Motion: no animation of marks vanishing and no animated list marker changes. Increase Contrast: the quote bar and the rule use the high-contrast separator.
- DOC-X07. Identifiers (for Iniya): `doc.text`, `doc.format.bold` (and so on, one per command in section 3), `doc.codeblock.copy`, `doc.source.toggle`, `doc.source.block`.

## 9. Questions (all answered A by the owner, 2026-12-20)

- **Q1 [ANSWERED A, DOC-UX-001]. Show Markdown Source for the whole document (DOC-G05).** (A, recommended) Yes, a view mode with Option+Cmd+U. It is the safe fallback and costs little because the M1 editor already edits source. (B) No such mode. Then any file the view cannot show would have no way to be edited. Not recommended.
- **Q2 [ANSWERED A, DOC-UX-002]. Numbered lists whose numbers are all "1."** (A, recommended) Show the real numbers 1, 2, 3 but save the file as the user wrote it until the user edits that list. (B) Show the saved numbers "1. 1. 1." as they are. A looks like GitHub and does not change bytes.
- **Q3 [ANSWERED A, DOC-UX-003]. Paste of rich text from other apps (DOC-T07).** (A, recommended) Core-1 pastes plain text only; richer conversion comes after. (B) Convert bold, italic, links and lists on paste. B is more work and risks changing meaning; it also needs the typed-edits rules.

## 10. Traceability

| Contract IDs | Supports |
|---|---|
| G01, G03, B01..B12, T03, X01 | AC-DOC-001 |
| F01..F11, F20..F24, X04 | AC-DOC-002 |
| G02, G04, G06, U01..U03, T07, ST03 | FR-DOC-004 (AC-DOC-006..008, not changed) |
| All of section 2 and 5 | Block visuals condition of EDITOR-TK2-001 (condition 5) |
