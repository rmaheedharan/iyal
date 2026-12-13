# M0-08a revision proposal (answers M0-08b, Vignesh) — Karthik, 2026-12-06

Status: PROPOSAL for re-review. `implementation/audit/M0-08a-…` is untouched; Arul applies the accepted text. All items are **Technical recommendations** unless marked. Swift sketches are shape only. Evidence for the Markdown-related items is `Spikes/SPK-MD/REPORT.md`.

## 0. Withdrawn assumption (D10) — Confirmed existing requirement
Withdraw M0-08a §4 "M1 scope assumption: WYSIWYG editing begins at M2". Per Kaviya's check of `DELIVERY_ROADMAP.md` lines 47 and 54-56, M1 includes basic text editing (paragraphs, headings, emphasis, lists) and undo/redo. Consequences accepted: text-level intents (D11.1) and C4/C5 v1 are on the M1 critical path; LEAD-001 stands (resolve TD-003 in M0; editor-only hold point is the fallback); the `NSTextView` scaffold is not AC-DOC evidence. Non-editor M1 slices (workspace, tree, save, state) proceed on C0-C3, C8, C11, C12 v0.

## 1. Findings, one by one
Legend: A = ACCEPT, AC = ACCEPT WITH CHANGE, D = DISAGREE.

### C0
| ID | | Response |
|---|---|---|
| C0-1 | A | `DocumentID` is an opaque value minted by C2 from file identity (volume UUID + file ID/inode+generation), never derived from a path. One session per identity; the registry maps identity -> session; path is an attribute updated on move. Two spellings of one file resolve to one identity. Caveat to record (Technical): file IDs are not stable across some network/FAT volumes and can be reused after delete; C2 falls back to (volume, normalised path) with `identityConfidence: .weak` and the session is flagged so rename cannot be followed. Not demonstrated on Mac yet: Deferred to SPK-FS verification. |
| C0-2 | A | `DocumentVersion = UInt64` counter only; monotonic per session, never reused, **continues across reload** (a reload is just version N+1 with a `.reset` patch). Staleness by counter only. Content hash is lazy, computed on save/snapshot, and lives in `Fingerprint`. |
| C0-3 | AC | Add `Fingerprint.compare(_:_:) -> .identical / .metadataOnly / .contentDiffers / .undeterminedNeedsHash`. Hash = SHA-256 of raw bytes, persisted in the journal, algorithm tag stored beside it. Change: `.metadataOnly` means size and mtime changed but both sides carry a hash and the hashes are equal; if one side lacks a hash the answer is `.undeterminedNeedsHash` (never guess). |
| C0-4 | A | `RelativePath` is `Hashable` on exact bytes. Constructor rejects absolute, `..`, empty components, NUL. Case/Unicode-aware comparison and symlink-escape checks are C2 operations. |
| C0-5 | A | `BlockByteRange` and `DocumentByteRange` as distinct types; conversion only through the engine. |
| C0-6 | A | Add `OperationID` (= the D11.2 `editID`; also used for AI change sets and file-operation plans). Persisted types in v0: `Fingerprint`, `RelativePath`, journal entries, `OperationID`. Their `Codable` encoding is frozen with an explicit `schemaVersion` and golden-file tests. Everything else is in-memory only. |

### C1
| ID | | Response |
|---|---|---|
| C1-1 | A | `OpenResult` becomes `.opened(handle)`, `.alreadyOpen(handle)`, `.needsRelink(candidates)`, `.ambiguousClone(candidates)`, `.denied`, `.notFound`, `.notADirectory`, `.volumeUnavailable`, `.registryUnreadable(recoveredEmpty: Bool)`. Registry failure never touches source files; the registry is rebuilt from OS bookmarks / user re-open (VG-13). |
| C1-2 | A | `close(handle) async`. Order: stop accepting new work, drain in-flight saves (or reject new ones), finish all change streams with `.closed`, remove presenters and FSEvents streams, release scope, return. Idempotent. |
| C1-3 | A | `StateStore`, `StateLocation` and registry-storage protocols live in AppDomain (contract target). AppInfrastructure implements; the app wires. WorkspaceAccess and AppInfrastructure do not import each other. Same for the ADR-006 journal protocol. |
| C1-4 | A | Fix the stale status (bundle ID `io.github.rmaheedharan.iyal`, D-07b). Bookmarks are behind `ScopeProvider` (works unsandboxed: no-op scope). |

### C2
| ID | | Response |
|---|---|---|
| C2-1 Critical | A | `SaveResult` gains `.savedDisplacedExternal(newFingerprint, preserved: RecoveryRef)`. UI must surface it (AC-WORK-006). `RecoveryRef` points into app-owned storage, never into the workspace. |
| C2-2 | A | `.conflict(ConflictInfo)` with `current: Fingerprint?` and `kind: modified / deleted / replacedByDirectory / typeChanged / symlinkUnsupported`. |
| C2-3 | A | `.indeterminate(DomainError)` when replace was issued but not verified. Rule: after any non-`.saved` result the session remains dirty and re-fingerprints before the next save. |
| C2-4 | A | Before staging: `.cancelled`, nothing written. From the replace step onward: not cancellable, runs to a definite result. Cancellation is never a `DomainError`. |
| C2-5 | A | `expected: Fingerprint?`; `nil` = must not exist (exclusive create), expressed as an enum `Precondition { mustMatch(Fingerprint), mustNotExist }` rather than an optional to avoid misuse. |
| C2-6 | A | Rule lives in **C2** (it owns the fingerprint): one save in flight per `DocumentID`; later requests coalesce into one follow-up save of the latest submitted bytes, whose `expected` is the fingerprint produced by the previous save. C4 only sequences versions. |
| C2-7 | A | `.saved(Fingerprint, guarantee: .atomic / .inPlaceNonAtomic)`. |
| C2-8 Critical | A | File operations become `plan(_:) -> OperationPlan` (no writes: impact list, expected fingerprints, list of open sessions affected, `OperationID`) then `execute(_ plan:) -> OperationResult`. Reference rewrites in open documents are issued as typed intents through their `DocumentSession`s (with expected versions); if any session is stale/dirty-in-conflict, the operation is refused before moving anything. Result: `.completed`, `.partiallyApplied(completed:, failed:, journalState:)`, `.refused(reason)`, `.cancelled`. Trash returns the Trash URL. Ordering with the ADR-006 journal: journal entry written before the first mutation; reference edits in unopened files go through C2 with fingerprints from the plan. |
| C2-9 | AC | Accept all rules and put them in C18 §5. Change: add "timeout surfaced as `.unavailable`" only for *enumerate/read* (read-only, safe to abandon); writes are never abandoned by timeout (they continue to a definite result per C2-4). |
| C2-10 | A | `read` returns `[UInt8]` (Sendable). `enumerate` returns `AsyncThrowingStream` of pages. Defined: symlinks listed as symlink entries, not followed; loops impossible by construction; packages treated as files unless the app asks; `.git` is listed but flagged `.vcsInternal` and excluded from tree by default. |

### C3
| ID | | Response |
|---|---|---|
| C3-1 | A | `.rescanRequired(under: RelativePath?)` on FSEvents must-scan/overflow/buffer-full. Bounded buffer; on overflow the buffer is replaced by one `.rescanRequired`. Consumers re-stat open documents. No `bufferingNewest` drops without the marker. |
| C3-2 | A | `changes()` returns a fresh subscriber stream per call, multicast from an internal fan-out; `onTermination` unsubscribes; all finish on `close`. |
| C3-3 | A | Events: `created, modified, deleted, moved(from, to: RelativePath?)` (nil = left workspace), `rootMoved, rootDeleted, permissionChanged, volumeUnmounted, rescanRequired`. The event -> `diskState` table is in §3 below. |
| C3-4 | A | Self-write tagging inside C2 using the post-replace fingerprint; no time-window filtering by consumers. |

### C7, C12 (Ready) and C8, C11
- C7: A. `CommandRegistry` is `@MainActor`; AppDomain shortcut type is a plain value, no AppKit/SwiftUI import.
- C12: A. Fixtures are copied to `$TMPDIR` before use; SHA-256 over raw bytes. The SPK-MD seed already follows "tests never open the repo tree as a workspace" for reads only; note it writes nothing.
- C8-1 A (same inversion as C1-3; open roots injected by the app as a closure). C8-2 A (unreadable or newer-schema data: never crash, never overwrite; failed migration keeps the original and starts from defaults). C8-3 A (`flush()` synchronous, bounded, no main hop; injectable root).
- C11-1 A (`CancellationError` propagates, never shown). C11-2 A (namespaced, never-reused codes; no content or absolute paths in payloads; `underlying` slot is diagnostic-only and redacted from logs by default; single `SaveResult` -> code mapping table; registry, migration, journal and recovery codes added).

### §3.1 items
- Item 2 (staleness) AC: keep `expectedVersion` (counter) for editor intents. Add a second precondition mode `Precondition.blockHash(BlockID, hash)` for AI and diagram intents, checked atomically with apply on the MainActor (VG-11.6). Change: hash is computed over the block's byte span (FNV/SHA choice is internal), not the document; it narrows the precondition and never rebases.
- Item 3 (patches) A: add `.reset(snapshot, cause: reload / conflictReload / recovery)` (**`keepMine` and `saveAsCopy` emit NO reset**: the buffer is unchanged; round-2 consistency fix, Aravind); **BlockIDs do not survive a reset** (new IDs, because bytes under them may differ; selection restored by the editor from (heading path, offset) heuristics, not guaranteed). `editID`/`OperationID` is in v0 (D11.2 notes). Delivery: the synchronous `EditResult` carries the originating editor's patch; the async observer stream is bounded and emits `.gap(fromVersion, toVersion)` when it overflows, after which the consumer requests a snapshot. "None skipped" applies to the sync result path only.
- Item 7 `keepMine` Critical A: `keepMine(seen: Fingerprint)`; the engine saves with `Precondition.mustMatch(seen)`; if disk changed again it returns a new `.conflict` and nothing is written. Same for `saveAsCopy` (no precondition needed, new target) and `reload` (`reload` reads whatever is current and the UI shows the new state afterwards; it needs no precondition).
- Item 7 `diskState` split A (Aravind confirms): `DiskRelation = synced | externalChanged(Fingerprint) | deleted | moved(to: RelativePath?) | replacedByDirectory | permissionLost | unreadable(code) | volumeGone`; `isDirty` separate; conflict derived (`dirty && relation != synced`). UI states added: `neverSaved`, `readOnly(reason)` (including unsupported encoding, VG-08/DR-K4), `saving`, `saveFailed(code)`. Transition table in §3.
- Item 8 A: single save in flight and coalescing (C2-6). On `.saved`, `savedVersion` and baseline fingerprint update only if no reload (`.reset`) happened since the snapshot was taken. A failed save keeps the document dirty and writes a recovery snapshot under Application Support.
- Item 9 A, **now with evidence**: add the VG-09 invariant as a runtime gate. After every intent the engine re-parses (spike: whole document; M1: region bounded by stable block boundaries) and requires unchanged blocks to keep identical bytes and kind. Else reject or re-escape and retry. SPK-MD-02 found a real case: deleting one `x` from `` ```x``` `` creates a fence that swallows the rest of the file; 6/6 designed hazards are detected. The gate must also compare the reference-definition and footnote-label tables (Vignesh probe: renaming `[a]: /x` to `[b]: /x` changes another paragraph's meaning while kinds, spans and hashes stay equal; recorded as a known-issue test) and must run on the production parser.

## 2. Undo history after external reload (decision proposed with Aravind) — Technical recommendation
The engine log is the only byte-exact history (LEAD-002 direction). Reload makes recorded inverse operations meaningless, because they refer to bytes that no longer exist. Proposal:
1. **Reload (accept disk version) is a barrier.** The undo and redo stacks are cleared at the barrier; Undo cannot cross it. The version counter keeps increasing; a `.reset` patch is delivered.
2. If the document was dirty at reload time, the pre-reload bytes are written as a recovery snapshot (RecoveryRef, app-owned storage) and the UI says so; they are not on the undo stack. This keeps "undo" local and honest.
3. **`keepMine`, `saveAsCopy`, `compare` are not barriers**: the buffer is unchanged, history stays.
4. A clean document whose file changed and is silently reloaded (D9(b), a product decision, still open) is also a barrier and has nothing to preserve; the UI must show that it reloaded.
5. Own saves are not barriers (undo after save works; dirty state is `currentVersion > savedVersion`).
6. File operations (rename/move/trash) are not in the document log (agreed with Vignesh); a rename leaves history intact because identity is not path-based (C0-1). Reference rewrites that change an open document are intents in that document's log and are undoable there.
Aravind to confirm the NSUndoManager bridge behaviour at a barrier (`removeAllActions`) and the Option B requirement that web history is disabled.

## 3. `diskState` transition table (draft, for item 7)
| Current relation | Event | New relation | Notes |
|---|---|---|---|
| synced | modified externally (fingerprint differs) | externalChanged(fp) | clean: UI notified; auto-reload policy is D9(b), product decision |
| externalChanged(fp) | external revert to bytes equal to baseline (`compare == .identical` or `.metadataOnly` with equal hash) | synced | no conflict raised |
| externalChanged(fp) | user types | externalChanged(fp) | dirty; conflict derived; save is refused until resolved |
| any | deleted | deleted | keep buffer; Save recreates with `mustNotExist` after user confirmation |
| any | moved(to: p) | moved(to: p) (or synced with new path if identity followed) | identity stays; path attribute updates |
| any | `.rescanRequired` | re-stat then recompute | |
| externalChanged | `keepMine(seen == fp)` and disk unchanged | synced after save | otherwise new `.conflict` |
| any | `reload` | synced + `.reset` + barrier | §2 |
| any | permission lost / unmounted | permissionLost / volumeGone | buffer retained; recovery snapshot offered |

## 4. C18 draft against Vignesh's 12-point checklist (cross-cutting; for Aravind and Vignesh review)
1. **Language mode:** Swift 6 language mode, complete strict concurrency, warnings-as-errors on every target. `@preconcurrency` and `@unchecked Sendable` only from an exception list (type, reason, reviewer, linked test).
2. **Isolation table** (source of truth): `DocumentSession` = `@MainActor` facade over a value `SourceDocument` core; `SourceDocument`, `DocumentSnapshot`, `DocumentPatch`, `Fingerprint`, intents, `SaveResult` = `Sendable` values; `WorkspaceAccess` (C2) = actor with a private serial coordination queue; `WorkspaceRegistry`, `StateStore` = actors; `CommandRegistry` = `@MainActor`; change fan-out = locked class (internal); PTY session = actor owning fds, emulator buffer per §9; AI orchestration = actors, apply step `@MainActor`.
3. **Keystroke path:** synchronous `@MainActor` call into `DocumentSession`, no `await`; the patch for the originating editor is the synchronous return value; observer patches are delivered on the MainActor.
4. **Version-checked results:** off-main work (parse, save serialization, index, AI preparation) captures `(snapshot, version)`; the result applies only if `currentVersion == captured` (or blockHash precondition holds), otherwise is dropped, never merged. Versions are monotonic across reload. The same check is used for AI apply, atomically on the MainActor.
5. **File coordination:** `NSFileCoordinator` calls run on a dedicated serial `DispatchQueue` (never main, never the cooperative pool). Presenter `operationQueue`s are separate queues and never the coordination queue. The app's own presenter is passed to every coordinate call. Every presenter completion handler is called on every path (including cancel and close). Per-volume stall policy: reads/enumerates time out to `.unavailable`; writes run to a definite result. (Mac-only to verify; UNVERIFIED on Linux.)
6. **Reentrancy:** one save in flight per `DocumentID` (C2-6); every `await` site re-checks version and disk-relation invariants; actors keep invariants in synchronous sections.
7. **Cancellation:** structured `Task` per request; save is non-cancellable from the replace step; `CancellationError` never reaches the user or the error taxonomy.
8. **Streams:** every stream declares its buffer policy; fan-out gives each subscriber its own stream; termination unsubscribes; `.closed` finishes; overflow produces `.rescanRequired` (workspace) or `.gap` (patches), never silent drops.
9. **PTY:** `DispatchSource` read sources per fd, backpressure by not reading when the consumer lags, per-frame coalescing; emulator state is confined to one executor, or a lock-protected `Sendable` store with dirty-row tracking; a view renders from a read of that store, never from an unsynchronised shared buffer (D6 resolved as engine-side headless plus this rule); spawn/fd inheritance rules per VG-11.5 (secrets not in the environment by default). Not blocking before TD-010 (M6).
10. **Blocking-call ban:** no blocking I/O, `DispatchSemaphore.wait`, `Thread.sleep` or synchronous `NSFileCoordinator` use on the cooperative pool or MainActor. Enforced by a review list and a CI grep rule (to be added to the gate by Arul; Linux-checkable).
11. **Teardown order** (workspace close and app termination): stop accepting intents -> drain/finish saves -> finish streams -> remove presenters and FSEvents -> flush `StateStore` (sync, bounded) -> release scopes.
12. **Required tests:** stale-result-discarded; deadlock (coordinated write while a directory presenter is active and slow); reentrancy (double save, own write not reported as conflict); cancellation boundary on save; stream overflow emits marker; TSan run in macOS CI. Items 5 and 12 (deadlock/TSan) are Mac-runner checks (GitHub-hosted `macos-26`); nothing here is claimed as passed.

## 5. Open points for Aravind / Arul
- Aravind: confirm `diskState` split and UI states; `.reset` and BlockID non-survival; undo barrier (§2); `CommandRegistry` `@MainActor`.
- Arul: D9(b) auto-reload of a clean document remains a **product decision**; DR-K4 non-UTF-8 read-only policy and the decision on a parser dependency (REPORT.md) remain with the owner.
- File-identity stability across volume types (C0-1 caveat) is **not demonstrated**; per charter, I raise it as a decision request if SPK-FS cannot show it on APFS and the common network volumes.


# Round 2 (answers to M0-08c, Vignesh; Aravind's confirmations)

| ID | | Response |
|---|---|---|
| R-1 (Major, C2-6) | A | Every `save` request carries an `OperationID`. `SaveResult` cases echo the `OperationID` whose bytes landed (`.saved(opID, fp, guarantee)`, `.savedDisplacedExternal(opID, ...)`). A coalesced request that is replaced by a later one completes with `.superseded(by: OperationID)`. The follow-up save is started only after the previous one returned `.saved`. After `.conflict`, `.indeterminate` or `.savedDisplacedExternal` the queued follow-up is cancelled (completes `.superseded`/cancelled), the session stays dirty and re-evaluates (re-fingerprint, new decision) before any further save. |
| R-2 (Major, C2-8) | A | `OperationPlan` has an explicit field `openDocumentPolicy: .saveAsPartOfOperation | .leaveDirtyAndWarn | .refuse` per affected open session, shown in the confirmation. Default for rename/move that rewrites references: `.saveAsPartOfOperation`. The ADR-006 journal records, per open-document rewrite, intent-applied (buffer) -> save-started -> save-confirmed. The operation is marked `complete` only after all those saves are confirmed. On crash with a journal entry in an earlier state, recovery either completes the saves from recovery snapshots (the buffers are in app-owned recovery storage) or reports the operation as `partiallyApplied` with the list; it never reports complete. A session that cannot be saved (conflict) turns the whole operation into `.partiallyApplied`. |
| R-3 (Major) | A | `StateStore` is a `final class: Sendable` with an internal serial queue, not an actor. Its synchronous bounded `flush()` is the single permitted blocking call on the MainActor (the C18 §10 exception, with a timeout of at most 500 ms, proposed; to confirm on the Mac runner). |
| R-4 (Major) | A | Termination: `applicationShouldTerminate` returns `.terminateLater`; an async drain runs (stop intents -> finish saves -> finish streams -> remove presenters -> StateStore flush) with an overall timeout; on timeout unsaved documents get recovery snapshots, then `reply(toApplicationShouldTerminate: true)`. The MainActor never blocks waiting for the drain. C18 §12 gets a termination test (drain completes; drain times out and snapshots are written; the reply is always sent). Mac-only to verify. |
| R-5 (Minor) | A | `DocumentVersion` = `(SessionID, counter)` where `SessionID` is minted per open (UUID). Staleness compares both. This also covers close/reopen. |
| R-6 (Minor) | A | The `blockHash` precondition uses SHA-256 of the block bytes (consistent with the C15 design); alternatively a direct byte comparison on the MainActor. FNV-1a appears only in the spike. |
| R-7 (Minor) | A | Persisted types: add `WorkspaceID`. `DocumentID` is never persisted (session-scoped; persistence uses `WorkspaceID` + `RelativePath` + optional `Fingerprint`). `.registryUnreadable` moves the unreadable file to a quarantine name in app-owned storage (never deleted, never overwritten) and starts from defaults. |
| R-8 (Minor) | A | Added to the transition table (below). |
| R-9 (Minor) | A | C18 §5: separate read and write coordination queues, so a slow write cannot stall `enumerate`/`read`. |
| R-10 (Minor) | A | C18 §2 adds `NSFilePresenter` objects: `nonisolated` `NSObject` subclasses on the `@unchecked Sendable` exception list (reason: Foundation callbacks; they only forward to the fan-out). Adds a placeholder `ApprovalAuthority` actor (Yazhini's C15 design owns its content). |
| R-11 | Noted | Undo clear at reload is user-visible. Routed to Nila by Arul. Engine-side behaviour in §2 stays; UI copy is Nila's. |

Aravind's confirmations adopted: `DiskRelation` split; `.reset` without BlockID survival; undo barrier executed as `removeAllActions` on the main actor after closing any open undo group, with undo registration disabled while the reset is applied; `CommandRegistry` `@MainActor`.

**Consistency fix:** the `.reset` causes are now `reload`, `conflictReload`, `recovery` only. `keepMine` emits no reset and keeps history (consistent with §2 item 3). `saveAsCopy` likewise.

**Codes:** `readOnly(reason)` and `saveFailed(code)` use stable, namespaced C11 codes (for example `doc.readOnly.unsupportedEncoding`, `doc.readOnly.noPermission`, `doc.saveFailed.<SaveResult mapping>`), never free text. `moved(to: RelativePath?, identityFollowed: Bool)` says whether the session followed the file by identity (false when identity confidence is weak).

## Added `diskState` transition rows (R-8)
| Current | Event | New | Notes |
|---|---|---|---|
| any | save result `.savedDisplacedExternal` | synced | user notice plus `RecoveryRef` for the displaced external version |
| any | save result `.indeterminate` | relation unknown -> re-stat | session stays dirty; next save requires fresh fingerprint |
| volumeGone / permissionLost | volume remounted / permission restored | re-stat, then synced or externalChanged | buffer was retained; no automatic overwrite |
| moved (weak identity) | identity cannot be followed | deleted | UI offers Save As; `identityFollowed == false` |
| any | external change arrives while a save is in flight | resolved by the save result | if the save finds a different fingerprint: `.conflict` (or `.savedDisplacedExternal` if a replace already happened); the event is not applied to `diskState` twice |

## C18 amendments (summary of edits to §4 above)
- §2: `StateStore` = `Sendable` final class with an internal serial queue (R-3); NSFilePresenter objects and `ApprovalAuthority` placeholder (R-10).
- §5: separate read and write coordination queues (R-9).
- §10: single permitted blocking exception = `StateStore.flush()` on MainActor, bounded (R-3).
- §11: termination via `.terminateLater` (R-4).
- §12: termination test added (R-4); version-collision-after-reopen test (R-5); reference-label gate test on the production parser (SPK-MD finding).

## Contract clarification N-2 (from M0-09R re-review): where the blocking flush is allowed

Clarifies R-3 and C8-3. This does not add a new exception.

- `StateStore.flush()` is synchronous and bounded (at most 500 ms, proposed). It may block the MainActor **only on the termination path**: inside the final step of the R-4 drain, after the async drain has finished or timed out, just before `reply(toApplicationShouldTerminate: true)`. At that point no more UI work is needed.
- Every other flush (workspace close, window close, periodic checkpoints, "save state now") must be asynchronous: `await store.flushAsync()` or a hop to the store's own serial queue. They must never block the MainActor.
- So the C18 §10 exception reads: "one blocking call, `StateStore.flush()`, allowed only from the termination step of the R-4 drain." Reviewers should flag any other call site of the blocking `flush()` on the MainActor.
- Test to add (Mac runner): a call-site check that the blocking `flush()` is reachable from the termination handler only, plus a termination test where the flush hits its timeout and the reply is still sent.
- Status: proposal text for Arul and Aravind to confirm. Not yet an accepted decision.
