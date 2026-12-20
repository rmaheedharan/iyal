# UXC-DIAG-01: Flowchart Editor (Core-1)

**Author:** Nila (UX). **Date:** 2026-12-20. **Status:** DRAFT for Aravind (CORE-D1, CORE-D2), Karthik (model), Iniya (tests), Yazhini (web view look).
**Refines:** `ux/screens/UX-07-MERMAID-EDITOR.md`. **Does not** add, remove or change any requirement or acceptance criterion.
**Traces:** AC-DIAG-001, 002, 003 (Core-1 list); AC-DIAG-004 shown as "part" (flowcharts only) by Iniya; also the user-visible side of AC-DIAG-005..008 (round trip, unsupported text kept, undo, accessible alternative).
**Scope:** flowcharts only. Other diagram types (FR-DIAG-004), SVG conversion and styling beyond the list below come later.
**Not decided here:** how the picture is drawn (Mermaid JavaScript in a restricted web view, or our own drawing) and the edit model. That is SPK-MMD and Q3 of the Core-first plan. This note says what the user sees and does. Section 8 lists what the engine must give the UI.
**Not checked:** HIG points are from working knowledge; this note was written without a running build.

## 1. Rules

- DIAG-G01. A diagram is a normal Mermaid fenced block in the Markdown file. The view shows it as a picture inside the document; the user edits it **visually**, without typing Mermaid (AC-DIAG-001).
- DIAG-G02. The saved text is standard Mermaid that GitHub renders (AC-DIAG-003). No IYAL-only syntax, no hidden comments, no position data in the file. If something the user does cannot be written in standard Mermaid, IYAL says so and does not save a non-standard form (UX-07 "Semantic integrity").
- DIAG-G03. **Unknown or unsupported Mermaid text is kept exactly** (AC-DIAG-006, FR-DIAG-003). A block the editor cannot fully understand opens as a read-only picture (if it renders) or as source (if it does not), with the "Edit as Mermaid source" action. Nothing is rewritten unless the user edits that part, and then only the changed lines change.
- DIAG-G04. Layout is automatic. The user does not place nodes by pixels; Mermaid decides positions. This is on purpose: positions are not stored (UX-07). Dragging from a node's handle connects it (section 4). Dragging the node itself does not move it.
- DIAG-G05. Remote data: the diagram is drawn from local files only. No network call, no remote font or script is used to draw it.

## 2. Diagram in the document (CORE-D1, read only first)

| ID | What | Behaviour |
|---|---|---|
| DIAG-D01 | Picture | A Mermaid block shows as a picture, full column width at most, centered. It keeps the aspect ratio. Height is natural, up to 480 pt, then the picture scales down to fit (the editor opens it larger). |
| DIAG-D02 | Selecting it | One click selects the picture (a 2 pt focus ring in the accent colour). The caret moves around it with arrow keys like one character. Return or double-click opens the editor (section 3). Delete removes the whole block after a confirmation sheet only if the diagram is not empty; see D06. |
| DIAG-D03 | Hover / focus actions | A small row top trailing: **Edit Diagram**, **Copy Mermaid Source**. Same in the context menu. Reachable by keyboard and VoiceOver. |
| DIAG-D04 | Light / Dark | The picture follows the appearance. Text in it reaches 4.5:1. If the renderer cannot change theme live, the picture is redrawn when the appearance changes. |
| DIAG-D05 | Loading | A picture area of the same size with a spinner after 300 ms. Never blocks typing in the text. |
| DIAG-D06 | Delete a diagram | Delete or Backspace on a selected picture: a sheet "Delete this diagram?" (Cancel is the default). The deletion is one undo step that brings back the exact original text. An **empty** new diagram deletes without a question. |
| DIAG-D07 | Draw error (Mermaid cannot draw it) | The block shows as source (like a code block) with a banner line: "This diagram could not be drawn. The text is kept as is." and **Edit as Mermaid Source**. Details of the error are on a "Show Details" disclosure, with the line number. Never a blank or a crash. |
| DIAG-D08 | Unsupported type in Core-1 (sequence, class, and so on) | Shown as a picture if it can be drawn, with the label "Editing this type comes later" and only Copy and Edit as Mermaid Source. Not editable visually. |
| DIAG-D09 | Insert | **Insert > Flowchart** (Insert menu, Shift+Option+Cmd+D) puts a new Mermaid block with one node at the caret and opens the editor. The new block is `flowchart TD` with a node labelled "Start". Also in the context menu of an empty paragraph. |

## 3. The editor (CORE-D2)

- DIAG-E01. **Where:** the editor opens **in place**: the picture grows to a canvas that fills the editor area below the toolbar, with the rest of the document scrolled out of view, and a header strip: the file name, **Done** (default, Return when no node is being edited; Cmd+Return always) and a Mermaid source toggle (Show Source). Esc **cancels the current gesture**, not the editor. It does not discard work: every change is already an undo step.
- DIAG-E02. **Layout:** canvas in the centre; **inspector** (sidebar trailing, 240 pt, can be hidden with the standard inspector toggle) for the selected object; a small **tool bar** top of the canvas. An **outline list** is a second tab of the inspector (section 7, required by AC-DIAG-008).
- DIAG-E03. **Toolbar items** (also menu items in a **Diagram** menu. The menu is always present once this feature ships; its items are disabled when no diagram editor is open, as in UXC-SHELL-01-M00):

| ID | Item | Shortcut | Notes |
|---|---|---|---|
| DIAG-T01 | Add Node | **Return** with a node selected (adds a connected node after it); **Cmd+Return** is Done. Menu: Diagram > Add Node, Option+Cmd+N (Shift+Cmd+N is New Folder, UXC-FILEOPS-01-M02) | Adds a node with the label selected for typing. |
| DIAG-T02 | Add Connected Node | Tab with a node selected | New node plus an arrow from the selected one; focus in its label. |
| DIAG-T03 | Connect | drag, or Diagram > Connect Selected Nodes | Section 4. |
| DIAG-T04 | Delete | Delete or Backspace | Node (with its edges) or edge. Undo restores. |
| DIAG-T05 | Direction | Diagram > Direction > Top to Bottom / Left to Right / Bottom to Top / Right to Left | Also in the inspector when nothing is selected. Maps to TD, LR, BT, RL. |
| DIAG-T06 | Fit to Content | Cmd+0 | The View menu zoom items act on the focused area, so here they zoom the canvas. Also Zoom In Cmd+=, Zoom Out Cmd+-, pinch and Cmd+scroll. Pan with two-finger scroll or Space+drag. |
| DIAG-T07 | Undo / Redo | Cmd+Z / Shift+Cmd+Z | Every change below is one step. (AC-DIAG-007) |
| DIAG-T08 | Show Source / Hide Source | Option+Cmd+U (same as the document, DOC-G05) | A read-only side view of the Mermaid text that updates as the user edits. **Editing** the source is **Edit as Mermaid Source** (section 6). |

## 4. Making and changing a flowchart (AC-DIAG-001, 002)

- DIAG-N01. **Label:** double-click a node, or select it and press Return (when no node is being created) or F2. The label becomes a text field in place, all text selected. Return or click away saves. Esc restores the old label. Multi-line labels with Option+Return. Labels with special characters are saved in a safe Mermaid form (quoted) and the user does not see the quotes. Tamil and other languages work (marked text is not committed before it is finished).
- DIAG-N02. **Shape** (inspector popup, and Diagram > Shape): the shapes of the **supported list**: Rectangle, Rounded Rectangle, Stadium, Diamond (decision), Circle. The exact list is fixed with the compatibility profile (SPK-MMD); a shape not in it is not offered. A shape the file has but the list lacks is kept (G03).
- DIAG-N03. **Connect:** drag from the small round handle that appears on a selected or hovered node onto another node. While dragging, the possible target highlights and a line follows the pointer. Release on empty canvas cancels (no new node). Release on a node adds the edge. Connect also works from the keyboard: select a node, Diagram > Connect To…, then arrow keys or typing a node name in a small popover list, Return. A self-loop is allowed. A second edge between the same two nodes is allowed.
- DIAG-N04. **Edge label:** double-click an edge, or select it and press Return; same field behaviour as N01. Empty text removes the label.
- DIAG-N05. **Edge style** (inspector popup): Arrow (default), Line, Dotted arrow, Thick arrow. Only the supported list.
- DIAG-N06. **Node IDs** are never shown to the user in the canvas. New IDs are made automatically (A, B, C… or a short name from the label) and never reuse a name. Existing IDs in the file are kept. Renaming the label never changes an ID (so other text in the file that refers to it, such as styles and clicks, keeps working).
- DIAG-N07. **Select:** click, Shift-click to add, drag a box on empty canvas, Cmd+A for all. Arrow keys move the selection to the nearest node in that direction. Tab and Shift+Tab move through nodes in source order.
- DIAG-N08. **Not offered in Core-1:** subgraphs, styling and colours, icons, click links, comments. If the file has them they are kept and shown (if the renderer draws them) and the inspector says "This part is kept as is."
- DIAG-N09. **Duplicate / copy:** Cmd+C / Cmd+V of selected nodes copies them with their inner edges and gives new IDs. Optional if the model cannot do it by the end of D2: report it, do not fake it.
- DIAG-N10. Auto layout can move things after each change. The selection stays selected and the view does not jump more than needed: the selected object stays at the same screen place when it can.

## 5. Saving and the document (AC-DIAG-003, 005)

- DIAG-S01. Every edit changes the Mermaid text in the document immediately, so the document's normal Save, autosave and undo apply. The user never has an extra "Save diagram" button. **Done** only closes the editor.
- DIAG-S02. After each edit the block text is **regenerated for the changed part only**. Lines the user did not touch keep their exact bytes, including spacing and comments (G03). If the model must regenerate the whole block (when the block is fully understood and was written by IYAL), it is written in one stable style: two spaces indent, one statement per line, so a second open and save changes nothing.
- DIAG-S03. **Round trip:** open, edit, save, open again gives the same graph (nodes, edges, labels, direction, shapes).
- DIAG-S04. The fence stays ```mermaid with the user's own fence marks (length, tildes). IYAL does not change a fence it did not create.
- DIAG-S05. Undo in the editor and undo in the document are one stack. After **Done**, Cmd+Z can still undo the last diagram edit.

## 6. Source and errors

- DIAG-X01. **Edit as Mermaid Source** puts the block into the text as source (like a code block, with a Done button "Draw Diagram"). While the text is invalid the picture shows the last good drawing greyed with "Out of date. Fix the text to update the drawing." and the error line is marked. Nothing the user typed is lost or changed.
- DIAG-X02. When the user returns to the visual editor and the text is valid, the picture is drawn from the text. If the text uses something unsupported, G03 applies (kept; limited editing).
- DIAG-X03. **If a visual change cannot be written in standard Mermaid** (G02): the change is not made, and a non-modal banner says why in plain words. Offering "Convert to SVG" is **not** part of Core-1 (SVG is a later milestone); the banner only says "This can't be saved as a Mermaid diagram."
- DIAG-X04. Error wording is short and says what to do: what happened, what is kept, what the user can do. No raw parser text as the main message (it is in "Show Details").

## 7. Accessibility (AC-DIAG-008, A11Y-001)

- DIAG-A01. **Everything done with the mouse can be done with the keyboard** (select, add, label, connect, shape, edge style, delete, direction, zoom).
- DIAG-A02. **Outline tab** in the inspector lists the diagram as text: "Diagram, flowchart, top to bottom, 4 nodes, 4 connections", then each node "Node: Start, rounded rectangle, connects to: Check, Stop", and each connection "From Start to Check, label: yes". Selecting an item in the list selects it on the canvas, and the other way round. The list can **do** the same edits (add, label, connect via Connect To…, delete, shape) so a VoiceOver user does not need the canvas.
- DIAG-A03. Canvas elements are accessibility elements: nodes (label, shape, connections count), edges (from, to, label), in the same order as Tab. The canvas has one container label "Flowchart canvas".
- DIAG-A04. Announcements (polite): "Added node Check", "Connected Start to Check", "Deleted node Stop and 2 connections". No announcement on every layout move.
- DIAG-A05. Selection never uses colour alone (a thick outline plus handles). Colours in the picture meet 4.5:1. Increase Contrast thickens lines. Reduce Motion: no animated layout transitions (jump to the new layout).
- DIAG-A06. Focus: opening the editor puts focus on the selected node (or the first node). Done returns focus to the picture in the document. After any toolbar or menu action, focus stays on the canvas (no focus loss).
- DIAG-A07. Identifiers for Iniya: `diagram.picture`, `diagram.editor`, `diagram.canvas`, `diagram.node.<id>`, `diagram.edge.<id>`, `diagram.inspector`, `diagram.outline`, `diagram.done`, `diagram.source`.

## 8. What the engine must give the UI (for SPK-MMD and the edit model)

If the chosen way cannot give one of these, the spike reports it as a gap with a workaround.

1. A model of the flowchart: nodes (id, label, shape), edges (from, to, label, style), direction. Text to model and model to text without loss of what we support (AC-DIAG-005).
2. A way to **keep the original text** for parts we do not understand and to **change only the edited lines** (G03, S02).
3. A picture with **hit-testing**: which node or edge is at a point, and each node's rectangle, so handles and selection can be drawn natively (or the canvas is drawn natively and Mermaid is used for the picture and checks only).
4. Light and Dark drawing; text size that follows the document zoom.
5. Draw errors with a line number and a message, without a crash.
6. No network, no remote assets; a restricted web view if a web view is used (Yazhini).
7. Accessibility: the model, not the picture, feeds the outline and the accessibility elements (A02, A03). A picture alone is never enough.

## 9. Questions (all answered A by the owner, 2026-12-20)

- **Q1 [ANSWERED A, DIAG-UX-001]. Where does the editor open?** (A, recommended) In place, growing the picture to fill the editor area (E01). The user stays in one window and one document. (B) A separate window per diagram. Cleaner for big diagrams, but two windows for one file make focus, undo and saving harder.
- **Q2 [ANSWERED A, DIAG-UX-002]. Show node IDs?** (A, recommended) Never in the canvas, only in "Show Source" (N06). (B) Show IDs in the inspector as a read-only field. Useful for people who edit the text by hand, costs little. B can be added later without breaking A.
- **Q3 [ANSWERED A, DIAG-UX-003]. A large diagram.** (A, recommended) Core-1 sets no limit but must stay responsive up to 200 nodes; beyond that it shows the source with a note (to be confirmed by the SPK-MMD measurement). (B) Hard limit with an error. A is kinder to users.

## 10. Traceability

| Contract IDs | Supports |
|---|---|
| G01, D01..D09, E01..E03, T01..T06, N01..N05, N07, A01 | AC-DIAG-001 |
| N01..N05, T05, inspector | AC-DIAG-002 |
| G02, S01..S04, X03 | AC-DIAG-003 (AC-DIAG-004 part: flowcharts only) |
| S03 | AC-DIAG-005 |
| G03, D07, D08, X01, X02, N08 | AC-DIAG-006, FR-DIAG-003 |
| T07, S05 | AC-DIAG-007 |
| A01..A07, D02 | AC-DIAG-008, A11Y-001 |

Note for Kaviya and Iniya: AC-DIAG-007 uses the word "movement". Because layout is automatic (DIAG-G04), nodes are not moved by hand. How the word is read is to be written in the evidence table. The AC text is not changed.
