# ADR-007: Byte-exact span model for Markdown source preservation

- **Status:** Proposed. It refines ADR-002 (which is Proposed). It needs SPK-MD-01…04 and human approval (TD-004).
- **Date:** 2026-12-06
- **Proposed by:** Arul, consolidating KS-01…04 (Karthik) and VG-08/VG-09 (Vignesh)

## Context
ADR-002 requires lossless preservation. Vignesh (VG-08) shows that a `String`-based round-trip test gives false passes. Swift `String` normalizes or hides BOM, CRLF and invalid UTF-8 differences, and parser positions may be in characters rather than bytes. Localized re-serialization can also change the meaning of neighbouring blocks (VG-09).

## Proposed decision
- The document engine keeps the **original bytes** (`[UInt8]`/`Data`) as the source of truth for a session.
- Parser output is used only to build a tiling of **byte-offset spans**: top-level spans cover `[0, n)` exactly once, and child spans nest.
- Edits are span replacements. The serializer emits untouched spans verbatim.
- Encoding policy:
  - BOM and line-ending style are recorded per file and preserved.
  - Non-UTF-8 files open read-only until a human-approved policy exists (DR-K4).
- Invariants INV-1…INV-9 (M0-04 §2.3) become the permanent regression contract. INV-5 (re-parse stability of unedited blocks) addresses VG-09.
- The parser is replaceable behind an adapter. The choice of library (for example swift-markdown or cmark-gfm) is a separate dependency decision after SPK-MD-01.

## Consequences
- Tests compare bytes, never `String`.
- The TD-003 editor must consume and emit span patches. This couples ADR-007 to the editor ADR (VG-10), and the Editor↔DocumentEngine contract is jointly owned (see `implementation/audit/M0-08a-MODULE-CONTRACT-AGREEMENT.md`).
