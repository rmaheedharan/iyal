# M0-08b: Contract v0 review of M0-08a (Vignesh)

**Reviewer:** Vignesh (independent; read-only). Persisted by Arul from the review report, 2026-12-05.
**Scope:** v0 freeze of C0, C1, C2, C3, C7, C8, C11, C12 and the experiment-independent §3.1 items of `implementation/audit/M0-08a-MODULE-CONTRACT-AGREEMENT.md`.
**Evidence read:** M0-08a (including "Aravind review"), M0-04 §3.3–3.4, §4.1–4.2, §12; ADR-006; `acceptance/ACCEPTANCE_SPECIFICATION.md` (AC-WORK-001…015, AC-DOC-005…010); `implementation/DELIVERY_ROADMAP.md:41-62`; `implementation/REPOSITORY_STRUCTURE.md:70-116`; M0-05/M0-05b.

**Overall verdict: CHANGES REQUIRED.** The corrections are shape-level and cheap. Countersignature withheld until the revised M0-08a is re-reviewed.

All findings are **Technical recommendations** unless marked otherwise.

## 1. Per-contract findings

### C0 Shared value types — CHANGES REQUIRED

| ID | Sev | Finding | Required correction |
|---|---|---|---|
| C0-1 | Major | `DocumentID(path:workspace:)` (M0-04:702) makes identity path-based. Rename/move orphans the session, tabs and restoration; two spellings of one file (case, NFC/NFD) give two sessions (VG-12). | Opaque ID minted by C2, keyed to file identity (volume + file ID). Path is an attribute. One session per file identity. |
| C0-2 | Major | `DocumentVersion` is `(counter, contentHash)` in M0-08a §3.1.2 but "contentHash + fileFingerprint" in M0-04:416. Hashing per keystroke conflicts with the 16 ms p95 target. | Equality/staleness by counter only; monotonic per session, never reused, **keeps increasing across reload**. Content hash lazy/optional. Disk identity only in `Fingerprint`. |
| C0-3 | Major | `Fingerprint` with optional `contentHash` has no defined comparison. | Comparison function returning `.identical / .metadataOnly / .contentDiffers / .undeterminedNeedsHash`. `.metadataOnly` lets `git checkout` back to identical bytes raise no conflict. Fix the hash algorithm (SHA-256 of raw bytes); it is persisted in the journal. |
| C0-4 | Major | `RelativePath` "normalized only for comparison" cannot be a value property; case sensitivity varies by volume. | `Hashable` is byte-exact; volume-aware comparison and resolution are C2 operations. Reject absolute, `..`, empty components, NUL. Symlink-escape checks at C2 resolution. |
| C0-5 | Minor | One `ByteRange` for block- and document-relative ranges invites off-by-base bugs. | Two types: `BlockByteRange`, `DocumentByteRange`. |
| C0-6 | Major | Missing types. | Add `OperationID` (the `editID` of D11.2; also AI change-set correlation). State which C0 types are persisted and freeze their `Codable` encoding. |

### C1 WorkspaceRegistry — CHANGES REQUIRED

- **C1-1 (Major):** `OpenResult` (`.opened | .needsRelink | .denied`) cannot express: volume unavailable / path not found; not a directory; ambiguous clone (M0-04 §4.2); already open; registry unreadable or migration failed (VG-13: rebuild registry, never touch source files).
- **C1-2 (Major):** no `close(handle)`. Close must stop FSEvents and presenters, finish change streams, release scope, and define ordering against in-flight saves (drain or reject).
- **C1-3 (Major), dependency direction:** `REPOSITORY_STRUCTURE.md:108` says AppInfrastructure implements interfaces declared by domain modules. Declare `StateStore`, `StateLocation` and registry-storage protocols in AppDomain (or a contract target); implement in AppInfrastructure; wire in the app. WorkspaceAccess must not import AppInfrastructure (same for the ADR-006 journal).
- **C1-4 (Minor):** status line is stale — bundle ID decided by D-07b (`io.github.rmaheedharan.iyal`). Keep bookmarks behind a scope-provider abstraction (D11.4).

### C2 WorkspaceAccess — CHANGES REQUIRED (two Critical)

- **C2-1 (Critical, AC-WORK-006):** no "saved, but a displaced external edit was detected" case, although ADR-006 §1 and M0-04 §3.4 produce it. Without it the implementer must report `.saved` (silent loss) or `.failed` (false). **Add `.savedDisplacedExternal(newFingerprint, preserved: RecoveryRef)`.**
- **C2-2 (Major):** `.conflict(current: Fingerprint)` cannot express a deleted target, a directory, or a symlink. Use `current: Fingerprint?` plus enumerated `kind`: `modified`, `deleted`, `replacedByDirectory`, `typeChanged`, `symlinkUnsupported`.
- **C2-3 (Major, AC-WORK-013):** no indeterminate outcome after replace-issued-but-unverified. Add `.indeterminate(DomainError)`. Rule: after any non-`.saved` result the session stays dirty and re-fingerprints before the next save.
- **C2-4 (Major):** cancellation undefined. Before staging → `.cancelled`, nothing written. From replace onward → not cancellable, runs to a definite result. Cancellation is never a `DomainError`.
- **C2-5 (Major):** `expected: nil` must mean "must not exist" (exclusive create).
- **C2-6 (Major), actor reentrancy:** a second `save` can interleave with the old `expected` fingerprint and report our own first write as a conflict. One save in flight per file identity; later requests coalesce into one follow-up save of the latest version (rule lives in C2 or C4 — pick one).
- **C2-7 (Minor):** `.saved` should carry the guarantee achieved (`atomic` / `inPlaceNonAtomic`), per ADR-004 "do not claim atomicity".
- **C2-8 (Critical, AC-WORK-006/007):** file operations that rewrite references inside an open, dirty document bypass the session's single ownership (§3.1.1). Make operations two-phase: `plan(op) -> OperationPlan(impact, expected fingerprints)` (no writes; supports confirmation) then `execute(plan)`. Reference edits to open documents go as typed intents through their sessions, or the operation is refused. Result expresses `partiallyApplied(completed, failed, journalState)` per ADR-006. Trash returns the resulting Trash URL.
- **C2-9 (Major, needs C18), presenter-queue deadlock:** presenter `operationQueue` is never the coordination queue; directory/root presenters count; the app's own presenter is passed to every coordinate call; one slow volume or a foreign coordination hold must not stall `enumerate` (separate read/write queues, or a timeout surfaced as `.unavailable`).
- **C2-10 (Minor):** `read` returning `ContiguousBytes` (non-`Sendable` existential) will not compile across the actor boundary in Swift 6 — use `Data`/`[UInt8]`. `enumerate` should page/stream and define symlink loops, packages and `.git`.

### C3 WorkspaceChangeEvent — CHANGES REQUIRED

- **C3-1 (Major, AC-WORK-006):** no overflow event. Add `.rescanRequired(under:)`; consumers re-stat open documents. Choose an explicit bounded buffering policy; never silent `bufferingNewest`.
- **C3-2 (Major):** `AsyncStream` is single-consumer, but the file tree and DocumentEngine both consume. Each `changes()` call returns a new subscriber stream; `onTermination` releases it; streams finish on `close`.
- **C3-3 (Major):** events too thin for `diskState`. `.moved(from:to:)` with `to = nil` = left the workspace; add root moved/deleted, permission changed, volume unmounted. Publish an event → `diskState` mapping table.
- **C3-4 (Minor):** self-write tagging is done inside C2 (it knows the post-replace fingerprint). Consumers never filter by time.

### C7 AppCommand / CommandRegistry — READY FOR v0 (minor notes)

`AppCommand` as a `Sendable` value is fine. `CommandRegistry` evaluates enabled predicates over UI state → `@MainActor`, not Val. The AppDomain shortcut representation must not import AppKit/SwiftUI. Shortcuts depend on Nila's approved map.

### C8 AppStateStore / StateStore — CHANGES REQUIRED (small)

- **C8-1 (Major):** same dependency inversion as C1-3. The "resolved path is not under any open workspace root" guard needs the open roots injected by the app (C1 → closure); AppInfrastructure must not import WorkspaceAccess.
- **C8-2 (Major, AC-WORK-015):** unreadable data or data from a newer schema must never crash and never be overwritten; a failed migration keeps the original file and starts from defaults.
- **C8-3 (Minor):** synchronous bounded `flush` callable from the MainActor at termination, whose queue never hops to main. Injectable root so tests use `$TMPDIR` (YZ-01).

### C11 DomainError — CHANGES REQUIRED (small)

- **C11-1 (Major):** cancellation is never a `DomainError`; it propagates as `CancellationError` and is not shown to the user (VG-13).
- **C11-2 (Major):** codes are namespaced and never reused; payloads carry no content or absolute paths (safe to log); an underlying-error slot for diagnostics only; one defined mapping from `SaveResult` cases to codes; cover registry, migration, journal and recovery failures.

### C12 Fixtures and manifest — READY FOR v0 (minor notes)

Same format and validator family as LEAD-004 (TOML). SHA-256 over raw bytes. Corpus includes NFC/NFD, BOM, CRLF, invalid UTF-8, NUL, missing final newline (VG-08). Fixtures are read-only inputs: tests copy them to `$TMPDIR` and never open the repository tree as a workspace.

### §3.1 experiment-independent items

- **Ready:** items 1, 4 (with D4 cluster safety), 5 (scaffold use only), 6, 10.
- **Item 2 (Major), staleness:** exact version matching makes every AI/diagram intent stale as soon as the user types anywhere. Keep M0-04's `precondition: BlockHash?` as a second precondition mode (per-target content hash), checked atomically with apply on the MainActor (VG-11.6). This narrows the precondition; it is not rebasing.
- **Item 3 (Major), patches:** add `.reset(snapshot)` for reload/`keepMine`/conflict resolution and say whether BlockIDs survive a reset; add `editID` now; resolve "none skipped" vs "falls behind": the synchronous `EditResult` carries the editor's patch; async observers get a bounded stream with a `.gap` marker.
- **Item 7, `diskState`:**
  - **Critical (AC-WORK-006):** `keepMine` must carry the fingerprint the user saw; if the file changed again, re-raise the conflict. Otherwise it silently overwrites a second external edit.
  - **Major:** "WhileClean/WhileDirty" duplicates the dirty flag. Make `diskState` purely the relation to disk: `synced`, `externalChanged(Fingerprint)`, `deleted`, `moved(to: RelativePath?)`, `replacedByDirectory`, `permissionLost`, `unreadable(code)`, `volumeGone`; derive "conflict" = dirty and not synced; add UI states `neverSaved`, `readOnly(reason)` (incl. VG-08 unsupported encoding), `saving`, `saveFailed(code)`. Publish a transition table including "user types while `externalChanged`" (D9(b) unresolved) and "external revert to identical bytes returns to `synced`".
- **Item 8 (Major), save sequencing:** single-save-in-flight and coalescing (C2-6); on `.saved` update baseline fingerprint and `savedVersion` only if no reload happened since the snapshot; a failed save keeps the document dirty and writes a recovery snapshot to Application Support (VG-13).
- **Item 9 (Major):** byte locality alone lets an edit change how unchanged neighbours parse. Add the VG-09 post-edit re-parse invariant: unchanged blocks keep identical bytes **and** an equivalent parse.

## 2. Arbitration recommendations on open items

- **D2 undo:** supports LEAD-002 — the engine log is the only byte-exact history whichever editor wins. Under Option B the web editor's history must be disabled. Reload is a barrier in the log; file operations are not in the document log. **v1 blocker, not v0.**
- **D6 terminal state:** engine-side, headless. Aravind's "read the emulator buffer directly" is a data race unless the buffer is a lock-protected `Sendable` store with dirty-row tracking or confined to one executor. Put the rule in C9/C18. Not blocking until TD-010 (M6).
- **D10 M1 text editing:** the evidence supports Aravind. `DELIVERY_ROADMAP.md:49-57` lists "Basic visual editor for paragraphs, headings, emphasis and lists" and "Save, undo/redo" in M1 scope. The M0 exit gate (`:41`) allows documented hold points, so LEAD-001 sequences the work without changing scope — recommended. Narrowing M1 would be a **Proposed product change (human approval)**; because a hold point delays M1 exit, report it to the owner at the D-01 M0→M1 stop. The `NSTextView` scaffold must not count as AC-DOC evidence.
- **D11.1 text-level vocabulary:** agreed missing; a v1 item (TD-003). The "preserve the existing delimiter" rule is a source-preservation rule and can be frozen in v0; the default delimiter for new text belongs to the compatibility profile.
- **D11.2 `editID`:** agreed; make it v0 now as `OperationID` in C0.
- **D11.3 `ApprovalToken`:** Yazhini decides (see M0-06c). Architectural view: Swift access control prevents only accidental minting from other modules; runtime binding is also needed (action hash, nonce, expiry, single use against an engine-checked registry, not `Codable`).
- **D11.5:** Aravind and Vignesh both review C18.
- **Blockers vs recommendations:** D2, D6, D11.1 do not block the shell slice. The D10 hold point blocks only M1 editor code. **C18 blocks all production Swift.**

## 3. C18 — minimum content before any M1 production Swift

1. Swift 6 language mode, complete strict concurrency, warnings-as-errors on every target. `@preconcurrency` / `@unchecked Sendable` only as listed exceptions with justification and reviewer.
2. An isolation table for every C-contract type (MainActor, actor, `Sendable` value, locked class) — source of truth for C0–C17.
3. MainActor keystroke path synchronous with no `await` (D1a); patches delivered on the MainActor (D1c).
4. Version-checked results: off-main work captures `(snapshot, version)`, applies only on equal version, drops stale results (never merges). Versions monotonic across reload. Same rule for AI apply, with an atomic precondition check (VG-11.6).
5. File coordination: dedicated queue (never main, never the cooperative pool); presenter queues distinct from the coordination queue; the app's own presenter passed to every coordinate call; every presenter completion handler called on every path; per-volume stall policy.
6. Actor reentrancy: one save in flight per file; invariants re-checked after every `await`.
7. Cancellation: structured `Task` per request; save non-cancellable once at replace; `CancellationError` never shown to the user.
8. Streams: buffering policy, multi-subscriber fan-out, termination on close, `.rescanRequired` / `.gap` markers.
9. PTY: `DispatchSource` reads, backpressure by not reading, per-frame coalescing, emulator buffer access rule (D6), spawn and fd rules (VG-11.5).
10. Blocking-call ban: no blocking I/O or `semaphore.wait` on the cooperative pool (lint or review list).
11. Teardown order for workspace close and app termination: saves drain, streams finish, presenters removed, state store flushes.
12. Required tests: stale-result-discarded, deadlock (coordinated write with an active directory presenter), reentrancy (double save), TSan run in macOS CI.

## 4. Verdicts

| Contract | Verdict |
|---|---|
| C0 | CHANGES REQUIRED (C0-1…4, C0-6 Major) |
| C1 | CHANGES REQUIRED (Major) |
| C2 | CHANGES REQUIRED (**Critical** C2-1, C2-8) |
| C3 | CHANGES REQUIRED (Major) |
| C7 | APPROVED WITH NON-BLOCKING NOTES (ready for v0) |
| C8 | CHANGES REQUIRED (Major, small) |
| C11 | CHANGES REQUIRED (Major, small) |
| C12 | APPROVED WITH NON-BLOCKING NOTES (ready for v0) |
| §3.1 | Items 1, 4, 5, 6, 10 ready; items 2, 3, 7 (**Critical** `keepMine`), 8, 9 CHANGES REQUIRED |
| C18 | **Blocker** for the first production Swift (not yet written) |

## 5. Routing (Arul)

- Karthik revises M0-08a against every finding (ACCEPT / ACCEPT WITH CHANGE / DISAGREE) and drafts C18; Vignesh re-reviews.
- Aravind confirms the `diskState` split, the extra UI states and the `CommandRegistry` MainActor split.
- D10 hold point → owner at the M0→M1 stop (D-01).
