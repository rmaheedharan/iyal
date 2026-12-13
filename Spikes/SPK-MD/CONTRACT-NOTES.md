# CONTRACT-NOTES: answers to M0-08a D11.1 and D11.2 (Karthik, proposal; audit file untouched)

Evidence base: `REPORT.md` (SPK-MD-01/02 seed spike). Everything here is a **Technical recommendation** except where marked Deferred.

## D11.1 Text-level intent vocabulary

Principle: the engine accepts *typed intents against one block* (BlockID + byte range inside the block + expectedVersion + editID). It never accepts a "replace document". Every intent runs: splice -> re-parse -> INV-5 check -> accept, or reject, or re-escape-and-retry (VG-09). The spike showed this is mandatory: deleting one `x` from `` ```x``` `` turned the rest of a file into a code fence.

Proposed vocabulary (adds to §3.1 item 5):

| Intent | Effect | Compound effect to declare (item 9) |
|---|---|---|
| `insertText(block, at, text)` | byte-range insert; `at` is on a scalar boundary or rejected | none; context-sensitive escape if line-start syntax would be created (`#`, `-`, `1.`, `>`, `|`, fence, `<`) |
| `deleteText(block, range)` | byte-range delete on scalar boundaries; grapheme cluster policy is the editor's (INV-7 at intent level, SPK-MD-03) | may create syntax (the `x` finding): re-parse check, reject or re-escape |
| `replaceText(block, range, text)` | delete+insert as one intent (IME commit, paste of plain text) | as above |
| `splitBlock(block, at)` (Return) | inserts a block boundary: paragraph -> two paragraphs with a blank line; list item -> new item with detected marker; heading -> heading + paragraph; code block -> newline inside fence (not a split) | new blocks take the EOL of the line being split; list renumbering for ordered lists (listed) |
| `mergeWithPrevious(block)` (Backspace at block start) | joins into previous compatible block; inverse of split; incompatible pairs (opaque, table, code) return `.rejected(.notMergeable)` | removes separator bytes; may change list tightness (listed) |
| `toggleInline(block, range, format)` for `strong, emphasis, code, strikethrough` | Tier 2: wraps or unwraps the range with delimiters | adds/removes delimiter bytes only inside the block; refuses (rejected) if the range crosses an opaque inline or an unknown construct, unless the editor supplies a split |
| `setLink(block, range, destination, title?)` / `removeLink` | wraps range in `[text](dest)`; destination escaped by the emitter | only inside block |
| `transaction([intent])` | atomic ordered list, one editID, one undo step; each step's coordinates refer to the state after the previous step | union of members |

Emphasis delimiter policy (answers Aravind): (1) **unwrap or toggle off** reuses exactly the delimiters found in the source (`*` or `_`, `**` or `__`); (2) **toggle on** next to or inside an existing run of the same kind in that block uses that block's existing delimiter; (3) otherwise the document default `*` / `**` (choose `_` when flanking rules require it, e.g. intraword), recorded as a style default, not detected per file in P0; (4) bytes inside the range are never rewritten, only delimiters are inserted/removed, so a minimal diff is the delimiters. The detect-local-style question is Deferred to SPK-MD-03 corpus data.

What stays out of the text vocabulary: opaque blocks (item 6), tables (structure ops only; cell text edits become `replaceText` on a cell span once SPK-MD-03 shows tables can have cell spans, otherwise "edit source"), HTML blocks, front matter (edit source only).

Open (Deferred decision, TD-003): whether the editor sends per-keystroke intents or a `transaction` per run/composition commit. The contract above supports both; granularity is a latency measurement for SPK-ED-02.

## D11.2 `editID` on `EditResult`

Accept. Proposal:
- Every intent carries `editID: EditID` (opaque, minted by the originator, unique per session; UUID-sized is fine). A transaction has one `editID`.
- `EditResult` and `DocumentPatch` echo `originEditID: EditID?` (nil for patches not caused by an intent: external reload, undo/redo issued by the engine's own log, AI apply carries the AI's editID).
- Rule: a consumer that originated `editID` and already applied the mutation locally **must not re-apply** the text of the patch for the ranges it covers, but must still adopt new spans, new BlockIDs and the new version. The patch therefore carries both "what changed" (block IDs, new spans) and, for the origin, `acceptedAsSubmitted: Bool` (true if the engine stored exactly the submitted bytes) plus, when false (re-escaped, normalised by the emitter), the **authoritative replacement text for the range**, so the editor can correct its local copy without a cursor jump (selection hint expressed as (BlockID, offset)).
- Stale rule unchanged: version mismatch returns `.rejected(.stale(currentVersion))`, no rebasing. The editor reconciles from a snapshot.
- Undo/redo patches carry `originEditID` = the editID of the intent being undone plus `cause: .undo`, so an editor with its own history can ignore them.
