# M0-23 -- Product answers to module-contract items D10 and D9(b)

Author: Kaviya (PM). Date: 2026-12-06. Inputs: `implementation/audit/M0-08a-MODULE-CONTRACT-AGREEMENT.md` section 5 (D9, D10), `implementation/DELIVERY_ROADMAP.md`, `product/PRODUCT_REQUIREMENTS.md`, `acceptance/ACCEPTANCE_SPECIFICATION.md`, `ux/`.

## D10 -- Does M1 include text editing?

**Answer: Yes. [Confirmed existing requirement]** Aravind's reading is correct; Karthik's assumption "no" contradicts the approved roadmap. This is **not** a scope change, so no human decision is needed.

Evidence (`implementation/DELIVERY_ROADMAP.md`):
- Line 47: "A user can open a folder, create a Markdown file, **edit basic content**, save it, close the app and reopen it."
- Line 54: "Basic visual editor for paragraphs, headings, emphasis and lists".
- Scope is lines 49-57. Line 55: "Save, undo/redo and dirty-state indicators"; line 56: "File watching and external-change detection".
- Exit gates, lines 61-66: "Relevant AC-WORK and AC-DOC criteria pass", "Markdown round-trip corpus passes", "Save errors and external edits do not cause silent data loss", "VoiceOver and keyboard navigation pass".

Requirements at stake: FR-DOC-001 (PRD 73, P0) and FR-DOC-002 (PRD 74, P0, "Undo/redo, selection, copy/paste, keyboard navigation"), plus AC-DOC-001, 002 (core marks), 005, 009 as scheduled in M1/M2. The roadmap places the formatting toolbar, tables, images, pasteboard and drag/drop in **M2** (line 74), so M1 editing is deliberately narrow: paragraphs, headings, emphasis, lists.

Interpretation notes:
- "Basic" bounds the M1 vocabulary: paragraph, heading levels, emphasis (strong/emphasis; whether code/strikethrough/link are M1 is not stated -- **Deferred decision**: PM proposes M1 = paragraph, heading, strong, emphasis, ordered/unordered list, because that is the literal roadmap list; links, inline code, strikethrough, blockquote, code block and rules go to M2 with AC-DOC-002 fully passing at M2 exit. Needs Arul/Aravind agreement on which AC-DOC-002 items are "relevant" for M1; any AC split is a roadmap clarification, not an AC change.)
- Aravind's slice in M0-03 section 7 (plain-text NSTextView through block-level intents) is a scaffold, not M1 editing evidence; I agree with his stated reading. It does not satisfy AC-DOC-001.
- Consequence for the contract (Technical recommendation): the engine contract must reach v1 with the text-level vocabulary (insert/delete text, split/merge block, inline toggles, list indent/outdent, block-kind change) before any M1 editor code. This is sequencing, not scope. Karthik's section 4 assumption should be withdrawn or replaced by a hold point on TD-003.

## D9(b) -- Clean document, file changes on disk: silent reload or tell the user?

**What the specs already say [Confirmed existing requirement]:**
- AC-WORK-006 (`ACCEPTANCE_SPECIFICATION.md` 25-26): "Given a document is open and another process modifies the file ... it does not silently overwrite the external modification. It presents a conflict/reload/compare path."
- PRD 119-120 (REL-003): "Autosave must not overwrite externally modified files without conflict handling."
- PRD 118 (REL-001): "No silent loss of user content." PRD 210-212: no assumption that the app is the only writer.
- `ux/SCREEN_INVENTORY.md:23`: UX-17 "Recovery and conflict resolution" exists as a P0 screen, but **no UX-17 screen spec exists** (`ux/screens/` has UX-01, 03, 04, 07, 09, 10, 19 only). AC-TERM-013 (line 273-274) tests only the dirty case.

So the specs do **not** decide the clean case. AC-WORK-006 forbids silent *overwrite* (writing app content over disk content). Reloading a clean document discards nothing the user wrote. However the sentence "It presents a conflict/reload/compare path" can be read strictly as "always show the user something", and AC wording is immutable, so I will not resolve the ambiguity by assertion.

**Proposal (draft; Nila to validate UX -- message sent in Messages below):**

| State when change detected | Behaviour |
|---|---|
| Clean, no composition in progress, file readable | Reload in place automatically. Show a visible, non-modal, VoiceOver-announced notice ("Updated from disk", with a Show Changes/Undo-reload affordance if the engine can keep the prior snapshot). Preserve selection and scroll best-effort. |
| Dirty (unsaved edits) | Never reload. Conflict path: Keep Mine / Reload / Save as Copy / Compare (AC-WORK-006, AC-TERM-013). |
| Clean but IME/composition active | Defer the reload until composition commits; if the user then edits, treat as dirty. |
| File deleted or moved | Never auto-close or auto-discard. Tell the user; keep the buffer; offer Save As / relink. |
| File unreadable, partially written, or fails to decode | Do not reload; retry after a settle interval; tell the user if it persists. |
| Autosave in flight when change arrives | Treated as dirty; the pre-write disk check (ARCHITECTURE_OVERVIEW 72) decides. |

Recommendation rationale: the terminal/AI-TUI workflow (PRD 6A) will rewrite files often, and a modal or banner each time would be hostile, while native macOS document apps reload clean documents. The notice keeps the change visible, which satisfies the strict reading of "presents a ... reload path" in the least intrusive way. Undo history after an external reload is an engine question (TD-003 / LEAD-002): minimum acceptable is that the reload does not corrupt the undo stack; whether it is cleared or kept as one "external change" step is **Deferred decision** for Karthik/Aravind.

**Classification: PROPOSED -- HUMAN APPROVAL REQUIRED**, but only as a narrow interpretation check. Reason: it relies on reading an immutable AC (AC-WORK-006) as allowing automatic reload plus notice. If the owner reads it strictly and wants an explicit prompt, the fallback is a non-modal banner "File changed on disk -- Reload / Compare" with no automatic reload; that is fully conforming and costs only UX annoyance. Until approved, **implement the banner fallback** (it is the safe default and cannot lose data); the auto-reload variant must not ship by default without the approval record.

Test implications (Iniya to confirm testability): XCUITest/integration with an external-write script for each row; assert editor text equals disk text, the notice is exposed to accessibility, no write occurs to the file during the reload, and in the dirty case the disk bytes are unchanged. A new AC (for example AC-WORK-016 "Clean document external change") would be an addition requiring approval; I propose it only if the human approves the auto-reload default.

Open items: Nila to write the UX-17 spec including this table; Karthik `diskState` enum already carries the cases; Iniya to add the test.

## Cross-check with Vignesh's review and LEAD-001

I checked `DELIVERY_ROADMAP.md:49-57` independently and reach the same reading: M1 scope includes basic text editing (line 54). I agree with Vignesh that M1 must not be narrowed. LEAD-001 (resolve TD-003 in M0, editor-only hold point as fallback, M1 scope unchanged, `DECISION_LOG.md:35`) is consistent with the roadmap and needs no scope change; it remains PROPOSED until the owner accepts it. [Technical recommendation: accept LEAD-001; withdraw Karthik's "no text editing in M1" assumption.]
