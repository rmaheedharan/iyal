# Markdown Compatibility Profile (APPROVED for M1)

Task M0-15 · Owner of this draft: Kaviya · Status: **ACCEPTED for M1** by the owner on 2026-12-16 (decisions MD-PROFILE-001 and DR-K4-001; D-16(b))
Requirement: FR-EXP-002 (P0, M1). Related: FR-DOC-004, REL-004, AC-DOC-003, AC-DOC-006, AC-DOC-007, AC-DOC-008, AC-DIAG-004.
Inputs: ADR-002, ADR-007, DR-K8-PARSER-003, `Spikes/SPK-MD/PARSER-AUDIT.md`, fixtures from PR #26 (`Tests/Fixtures/Markdown/FX-MD-03..07,10`).

This draft changes no requirement and no acceptance criterion. It only fills in the "declared profile" that FR-EXP-002, AC-DOC-003 and AC-DIAG-004 point to. Items that need an owner choice are in section 8.

## 1. Plain summary

- The base is **GitHub Flavored Markdown (GFM)**, as rendered by github.com. IYAL files must look right on GitHub.
- IYAL **edits** a small set of constructs (section 3). Everything else is **kept byte for byte** (section 4).
- IYAL **writes** only syntax from this profile when it creates or changes a construct (section 5).
- The file on disk is the truth. IYAL does not tidy, reformat or "fix" what the user did not touch (ADR-007).

## 2. Words used

- **Supported**: IYAL shows it in the visual editor and can edit it.
- **Preserved**: IYAL does not edit it, but keeps the exact bytes on open, edit elsewhere, and save (AC-DOC-007, AC-DOC-008).
- **Written**: the exact syntax IYAL produces when the user creates or edits a supported construct.

## 3. Supported constructs (edited in the visual editor)

| Construct | Source form IYAL reads | Form IYAL writes | Req / AC | Priority |
|---|---|---|---|---|
| Paragraph, line break | CommonMark | CommonMark | AC-DOC-002 | P0 |
| Heading levels 1 to 6 | ATX `#`; setext is read | ATX `#` | AC-DOC-002 | P0 |
| Bold, italic | `**`, `__`, `*`, `_` | `**bold**`, `*italic*` | AC-DOC-002 | P0 |
| Strikethrough | `~~text~~` (GFM) | `~~text~~` | AC-DOC-002 | P0 |
| Inline code | backticks | backticks | PRD document editor | P0 |
| Link | inline `[t](url)` and reference style | inline `[t](url)` | AC-DOC-002 | P0 |
| Bullet and ordered list | `-`, `*`, `+`, `1.`, `1)` | `-` and `1.` | AC-DOC-002 | P0 |
| Blockquote | `>` | `>` | AC-DOC-002 | P0 |
| Fenced code block | backtick or tilde fence, any info string | backtick fence | AC-DOC-002 | P0 |
| Horizontal rule | `---`, `***`, `___` | `---` | AC-DOC-002 | P0 |
| Image | `![alt](relative/path)` | `![alt](relative/path)` | AC-DOC-004 | P0 |
| Mermaid diagram | fence with info string `mermaid` | backtick fence `mermaid` | AC-DIAG-004 | P0 |
| SVG diagram | `![alt](diagram.svg)` to a standalone `.svg` file | same (ADR-002) | AC-SVG-005 | P0 |
| Table (GFM pipe table) | GFM table | GFM pipe table, `\|` for a pipe in a cell | AC-DOC-003 | P1 |
| Task list | `- [ ]`, `- [x]` | same | PRD P1 | P1 |

Rules:
1. "Written" form is used only for a construct the user creates or edits. A construct the user did not touch keeps its original form (for example `*` bullets stay `*`).
2. Image paths are relative and portable (AC-DOC-004). IYAL never writes an absolute path or a `file://` URL.
3. Tables that GFM cannot express (merged cells, multi-line cells) are not created. See question Q3.

## 4. Preserved constructs (never edited, never lost)

IYAL keeps these as raw source inside the document. They show in the editor as a clearly marked source block. Nothing is removed, rewritten or "approximated" (AC-DOC-007, AC-DOC-008).

| Construct | Example | Fixture |
|---|---|---|
| YAML front matter | `---` block at file start | FX-MD-03 `front-matter-yaml.md` |
| HTML blocks and inline HTML, comments | `<details>`, `<div>`, `<!-- ... -->` | FX-MD-03 `unsupported.md` |
| Footnotes (use and definition) | `[^1]`, `[^1]: text` | FX-MD-03 |
| Reference link definitions | `[ref]: <url> "Title"` | FX-MD-03 |
| Math | `$a^2$`, `$$ ... $$` | FX-MD-03 |
| Definition lists | `Term` then `: Definition` | FX-MD-03 |
| Custom containers and directives | `:::note` | FX-MD-03 |
| Wiki links | `[[Page]]`, `[[Page\|alias]]` | FX-MD-03 |
| Heading and block attributes | `{#id .class}` | FX-MD-03 |
| Obsidian and other extensions | `%% comment %%`, `==mark==`, `^[note]`, `:emoji:`, `H~2~O` | FX-MD-03 |
| Code fences with unknown info strings | ` ```unknown-lang {linenos=true} ` | FX-MD-03 |
| Mermaid or other fence with tilde fence | `~~~mermaid` | FX-MD-03 |
| Malformed or incomplete source | unterminated emphasis, broken tables, fence open to end of file, deep nesting | FX-MD-06 |

Also preserved, always: BOM, line endings (LF, CRLF, mixed), missing final newline, trailing spaces, tabs, Unicode form (NFC or NFD), and file name bytes (FX-MD-04, FX-MD-05).

A preserved construct can become supported later. That is a profile change and follows section 9.

## 5. What IYAL writes when it creates something

- It uses only the "Written" forms in section 3. No HTML, no extension syntax.
- It keeps the file's line ending (CRLF files stay CRLF) and its BOM.
- It edits only the bytes of the changed block. Unchanged blocks are emitted verbatim (ADR-007, AC-DOC-008).
- AI changes follow the same rule: generated Markdown must pass the profile check (section 7) before it can be applied (architecture overview, "generate only syntax supported by the declared compatibility profile").

## 6. Encoding and bytes

- UTF-8 is the supported encoding. A UTF-8 BOM is kept if present.
- The original bytes are the source of truth for a session (ADR-007). Tests compare bytes, never `String`.
- Not valid UTF-8 (Latin-1, UTF-16, broken UTF-8, NUL byte; fixtures FX-MD-10): ADR-007 says these open **read-only and are never rewritten** until the owner decides DR-K4. See question Q1.
- Size: the profile is tested against the ladder S, M, L (FX-MD-07). Numbers for open and edit time are not part of this profile (AC-NFR-002).

## 7. How the profile is checked (FR-EXP-002 "validation")

1. **Parser**: the accepted parser is upstream `github/cmark-gfm` 0.29.0.gfm.14 behind the IYAL wrapper (DR-K8-PARSER-003). The parser only finds block boundaries and structure. It never rewrites the file (ADR-007).
2. **Check on save and on AI apply**: every construct IYAL wrote is checked against section 3. A construct outside the profile is a defect in IYAL, not a user problem.
3. **Diagnostics (P1)**: a "compatibility" notice may tell the user that a preserved construct will not show the same on GitHub. It never changes the file.
4. **Mermaid (AC-DIAG-004)**: generated Mermaid uses only the diagram types and syntax that GitHub renders. The exact allowed list needs the Mermaid spike. See question Q4.
5. **Tests**: round-trip tests by bytes over FX-MD-03 to FX-MD-07 and FX-MD-10; no-op open and save must give identical bytes (AC-DOC-007).

Known gaps in the parser today, from the audit: autolink and footnote extensions are not turned on by default (`PARSER-AUDIT.md`); link reference and footnote label tables are not yet checked after edits (ADR7-C2). Both are safe because those constructs are preserved, not edited.

## 8. Owner answers (2026-12-16)

The owner accepted all six recommendations ("Apply all 6"). The text of each question is kept below for the record. The recommended option (A) is the one chosen.

- **Q1 (chosen A, DR-K4-001). Files that are not UTF-8 (DR-K4).** (A, recommended) Open read-only with a notice, never rewrite. (B) Refuse to open. (C) Open and save in the original encoding. Why A: safest for data, matches ADR-007 today, and can be widened later. Needed before M1 save is final.
- **Q2 (chosen A). Approve this draft as the declared profile (D-16(b)).** (A, recommended) Approve sections 3 and 4 as the M1 profile; section 4 grows only by owner-approved change. (B) Approve with changes (owner lists them). (C) Not yet.
- **Q3 (chosen A). Tables (AC-DOC-003 says "resize columns").** GFM pipe tables have no column widths. (A, recommended) Keep the saved form plain GFM and keep column width as app-only view state outside the workspace; widths are lost when the file is opened elsewhere. (B) Write widths into the file with an HTML table, which does not keep plain GFM. (C) Drop column resizing from M1. This touches the meaning of an acceptance criterion, so only the owner can choose.
- **Q4 (chosen A). Mermaid on GitHub.** Which diagram types does IYAL write in M1? (A, recommended) Flowchart only for visual editing (PRD P0), other types preserved. (B) Flowchart plus sequence and class.
- **Q5 (chosen A). Footnotes and math.** GitHub shows both. (A, recommended) Keep them preserved only in M1 and decide editing later. (B) Make footnotes editable in M1.
- **Q6 (chosen A). Line endings for new files.** (A, recommended) LF. (B) Follow the system. Existing files always keep their own style.

## 9. Changing this profile

- Adding or removing a supported construct, or changing a "Written" form, is a file-format and portability change. It needs owner approval and a decision entry in `spec/decisions.toml` and `project/DECISION_LOG.md` on `main`.
- Kaviya keeps this file; Karthik confirms parser facts; Iniya adds a fixture for each new construct before it moves from section 4 to section 3.
- Status: ACCEPTED, decision MD-PROFILE-001 (see `spec/decisions.toml`).

## 10. Not in scope of this draft

- Mermaid and SVG editing rules beyond how they sit in Markdown (separate specs).
- PDF or DOCX export (FR-EXP-003, later).
- Any change to requirements or acceptance criteria text.
