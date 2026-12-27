# Proposal: DOCX export fidelity (TD-018, FR-EXP-004, AC-IO-005)

Status: PROPOSED. Owner: Karthik (draft). Not a decision. Nothing is built before the owner decides.
Scope: DOCX only. PDF (AC-IO-004) is a separate question and stays open in TD-018.

## Why this is needed
AC-IO-005 says "to the documented fidelity level", but no level is documented. The roadmap says "DOCX export if quality meets need" (M7).

## Proposal
1. **No new dependency.** A DOCX file is a zip of XML files. The app writes a plain "stored" zip (no compression) and the XML itself, in the `DocumentEngine` package. It reads the Markdown with the cmark-gfm parser that is already there. It is portable Swift, so it is tested on Linux.
2. **Export never changes the source files.** The result is a new file the user chooses. Nothing is written in the workspace unless the user picks a place in it.
3. **Export is explicit** (menu item and save panel). No data leaves the Mac.

## What maps (fidelity level "F1: structure")
| Markdown | Word |
|---|---|
| Headings 1-6 | Heading 1-6 styles |
| Paragraphs, soft and hard line breaks | Paragraphs, line breaks |
| Bold, italic, strikethrough, inline code | Run properties, a monospace font |
| Links | Hyperlinks (external) ; relative links to other files become plain text with the path |
| Bullet, numbered and task lists (nested) | List numbering; task lists show a box character |
| Block quotes | Indented paragraph style |
| Code blocks | Monospace paragraphs, language name kept in a comment-free way (not shown) |
| Tables (GFM) | Word tables with a header row |
| Images (local files: png, jpg, gif) | Embedded pictures, alt text kept; a missing image shows its alt text and a note in the report |
| Horizontal rule | A bottom border paragraph |
| Tamil and other scripts | Written as UTF-8 text; the font is set for complex scripts too (`w:cs`), so Word uses a Tamil-capable font |
| Front matter | Not shown |

## What is out (F1)
- Mermaid diagrams and SVG: shown as the source in a code block, and listed in the export report (a later level can add pictures).
- Math, footnotes, raw HTML: kept as plain text; listed in the report.
- Page layout, headers and footers, table of contents, comments, tracked changes.
- Round trip (DOCX back to Markdown). Not promised.

## Export report
After export the app lists what was kept as text only (the "out" items above), using the same wording style as the compatibility check (FR-EXP-005).

## Checks (Linux, no Mac needed)
- The zip opens with a standard unzip tool and has the required parts (`[Content_Types].xml`, `_rels/.rels`, `word/document.xml`, styles, numbering, media).
- The XML parses and is the same on every run for the same input (deterministic bytes, fixed zip time stamp).
- A sample with every row of the table above, and a Tamil paragraph, gives the expected elements.
- Large input and hostile input (huge table, deep lists) stay within time and size limits.

## Questions for the owner
1. Is level F1 (structure, no diagrams as pictures) enough for the first DOCX export? **Recommended: yes.**
2. Is "no new dependency, own writer" accepted? **Recommended: yes** (a zip library would be a major dependency).
3. Should DOCX stay M7 (P1 in the requirement, P2 in TD-018)? **Recommended: keep M7.**

If approved, the decision goes to `spec/decisions.toml` and `project/DECISION_LOG.md` on main. The acceptance text of AC-IO-005 stays as it is; this file becomes the "documented fidelity level".
