# M0-08c: Re-review of the M0-08a revision, and SPK-MD as ADR-007 evidence (Vignesh)

**Reviewer:** Vignesh (independent; read-only). Persisted by Arul, 2026-12-05.
**Reviewed:** Karthik's `Spikes/SPK-MD/M0-08a-REVISION-PROPOSAL.md` and the SPK-MD spike (`REPORT.md`, `CONTRACT-NOTES.md`, sources, tests) on branch `spike/md-01`. Vignesh re-ran the spike in a scratch copy (cloud Linux only, not the reference Mac) and reproduced every reported number.

**Overall:** CHANGES REQUIRED for C2 and C18 only (Major, small). APPROVED WITH NON-BLOCKING NOTES for C0, C1, C3, C7, C8, C11, C12. SPK-MD accepted as ADR-007 *architecture* evidence once `REPORT.md` is re-labelled.

## Part 1 — Contract revision

All Critical items answered correctly (C2-1 `.savedDisplacedExternal`; C2-8 plan/execute with reference rewrites through open sessions; `keepMine(seen:)`). All four ACCEPT WITH CHANGE items accepted (C0-3 stricter `.metadataOnly`; C2-9 timeouts on reads only; C2-6 single save in flight in C2, subject to R-1; §3.1 item 2 block-hash precondition, subject to R-6).

| ID | Sev | Finding | Required correction |
|---|---|---|---|
| R-1 | Major | Coalesced saves do not say whose bytes were written; a queued follow-up could land after a displaced external edit (AC-WORK-006). | Each save carries an `OperationID`; `SaveResult` echoes the landed ID; dropped requests get `.superseded(by:)`. Follow-up runs only after `.saved`; after `.conflict`/`.indeterminate`/`.savedDisplacedExternal` it is cancelled and the session re-evaluates. |
| R-2 | Major | Rename routes reference rewrites to open documents into buffers, not disk; a crash leaves broken references while the journal says complete (AC-WORK-007/013). | The plan states whether those sessions are saved as part of the operation; the journal tracks those saves before "complete". |
| R-3 | Major | C18 lists `StateStore` as an actor, but C8-3 needs a synchronous bounded MainActor `flush()`. | `StateStore` = `Sendable` final class with an internal serial queue; the MainActor flush is the single permitted blocking exception. |
| R-4 | Major | Termination drain can deadlock (save completion needs the MainActor). | `applicationShouldTerminate` → `.terminateLater`, async drain, timeout policy, `reply(toApplicationShouldTerminate:)`; termination test in C18 §12. |
| R-5 | Minor | Per-session version counters collide across close/reopen. | Process-wide monotonic counter or `(SessionID, counter)`. |
| R-6 | Minor | FNV is not collision-resistant for the AI-apply precondition. | Direct byte comparison on the MainActor, or SHA-256 (consistent with M0-06c C15). |
| R-7 | Minor | Persistence gaps. | `WorkspaceID` persisted; `DocumentID` not persisted; `.registryUnreadable` keeps the file quarantined, never overwritten (C8-2). |
| R-8 | Minor | Missing `diskState` transitions. | `.savedDisplacedExternal` → synced + notice + `RecoveryRef`; `.indeterminate` → re-stat; `volumeGone`/`permissionLost` → restored; `moved` with weak identity → deleted; external change during an in-flight save. |
| R-9 | Minor | A timed-out read still occupies a single serial coordination queue. | Separate read and write queues. |
| R-10 | Minor | Isolation table gaps. | `NSFilePresenter` objects (nonisolated `NSObject`, on the `@unchecked Sendable` exception list); placeholder approval-authority actor (M0-06c). |
| R-11 | Rec. | Clearing undo at a reload barrier is user-visible. | Needs Nila (see her answer in the session handoff). |

### Verdicts for the shell-slice v0

| Contract | Verdict |
|---|---|
| C0 | READY FOR v0 with R-5, R-7 folded in (text only) |
| C1 | READY FOR v0 (R-7 note) |
| C2 | **CHANGES REQUIRED** — R-1, R-2 |
| C3 | READY FOR v0 |
| C7 | READY FOR v0 |
| C8 | READY FOR v0, provided C18 fixes R-3 |
| C11 | READY FOR v0 |
| C12 | READY FOR v0. SPK-MD seed fixtures have no hash manifest; they count as evidence only once in Iniya's M0-18 manifest (checked by V-FIX-001). |
| §3.1 | Items 1–10 ready except item 7 (needs R-8) |
| **C18** | **Not yet sufficient for production Swift.** After R-3 and R-4 it is sufficient for the non-editor shell slice, provided Aravind countersigns the UI side and it is recorded as the E2-01 section or an ADR. Items 5 and 12 stay "verify on the macOS runner"; nothing may be claimed from Linux. |

## Part 2 — SPK-MD as ADR-007 evidence

Reproduced on cloud Linux: `swift test` 9/9; edit matrix `edits=121 INV-3 pass=121 INV-5 pass=120 INV-6 pass=121 validUTF8-after=121`; `VG-09 hazards detected: 6/6`; random block replacements `checked=3000 unstable=2552`; test fuzz 20,000 iterations 0 failures; release fuzz 1,000,000 iterations (181 MB) 0 failures in ~3 s; parse median 2 ms (1 MB), 13 ms (5 MB).

| Invariant | Assessment |
|---|---|
| INV-1/INV-2 | **Proven for this scanner.** Spans tile `[0,n)` across BOM, CR/CRLF/LF, NUL and invalid UTF-8; byte-exact `[UInt8]` comparisons keep NFC/NFD distinct (VG-08). INV-1 is not independent of INV-2 (`serialize()` concatenates spans). Valid evidence for ADR-007's core claim. |
| INV-3, INV-6 | **Tautological (Major evidence defect).** `replacing()` is prefix + new + suffix; INV-3 compares exactly that; INV-6 is a splice/unsplice. Neither can fail. Meaningful only once an emitter turns typed intents into bytes (SPK-MD-03). |
| INV-5 matrix | Weak power: only top-level paragraphs, first line, single-character edits. The `` ```x``` `` → fence finding is genuine and valuable. |
| INV-5 "2,552/3,000" | Unsupported as a power claim: no oracle; any block-count change is flagged; mostly measures newline truncation. |
| INV-5 as runtime gate | Endorsed, but misses non-local inline semantics: `[a]: /x\n\nSee [a].\n` with the definition renamed to `[b]` reports `stable=true` while the link becomes text. The gate must also compare the link-definition / footnote-label table, and must run on the production parser's structure. |
| INV-7 | Correctly PARTIAL (test picks scalar boundaries itself; grapheme safety untested). |
| Not covered | INV-4, INV-8 (no per-input hang cap), INV-9, any Mac run, the parser audit (DR-K8, human dependency decision). |

**Verdict:** sufficient evidence for the ADR-007 architecture (byte-span tiling, no-op identity, a runtime re-parse gate). Not evidence for locality, inverse edits, the INV-5 hazard rate, or any parser choice. ADR-007 stays **Proposed, conditional on SPK-MD-03/04**.

**Required corrections to `REPORT.md` before ADR-007 cites it:** (1) re-label INV-3/INV-6 "not yet tested (no emitter)"; (2) drop the "real power" claim or add an oracle; (3) add the definition/label-table rule to the INV-5 gate; (4) extend the edit matrix to list items, headings, quotes, tables.
