# C18 answers to Aravind (O-1, O-4) and the INV-5 label table

Author: Karthik. Date: 2026-12-06. Status: PROPOSAL for Vignesh and Aravind to review (revision 3: section 1 rewritten to the owner decisions A2 and B1 after Vignesh's SPK-MD-05 review, findings 6 and 7). Nothing here has run on a Mac (UNVERIFIED). Source of the objections: `implementation/audit/M0-17-XCODE-PROJECT-AND-CI-PLAN.md` section 6.
Wording shown to users belongs to Nila. I give behaviour only.

## 1. O-1: timeout numbers

All values live in one `Sendable` struct, `TimeoutPolicy`, with a default value and a test value. The clock is injected, so tests do not sleep. The numbers are PROVISIONAL until measured on the macOS runner and the reference Mac. Aravind keeps them in one file as he proposed.

| Name | Value | What happens at the limit |
|---|---|---|
| `terminationDrainBudget` (budget 1) | 5 s for saves on local volumes, 15 s for saves on network or removable volumes (Q2 in section 1.3) | The quit request is cancelled once and the banner flow of section 1.3 (A2) starts. There is no "wait again" sheet. |
| `quitAnywayDelay` (budget 2) | 15 s (proposed), counted from the FIRST cancel for the same stuck save; a repeated Cmd-Q does not restart it | Quit Anyway is added to the banner (section 1.3, Q5). |
| `logoutDrainCap` (B1, section 1.4) | 5 s in total, local and network together, no UI | Reply `.terminateNow`; unfinished saves are not awaited. |
| `terminationRecoveryBudget` | 2 s, its own budget, separate from the drain budget | Recovery copies of all dirty buffers are written to the recovery store (app-owned storage, local disk) FIRST, before the drain budget starts (review 2, note 4: one rule only). A buffer whose copy cannot be written leads to Q-ERR (section 1.3): Quit Anyway is never offered for that quit request. |
| `terminationStateFlushBudget` | 250 ms (the MainActor `flush()` from R-3, the one allowed blocking call) | Stop waiting and return `.timedOut`. Recovery data is already on disk (see line above). Mechanism in section 1.2. |
| `readStallTimeoutLocal` | 5 s | The read returns `.unavailable(volume)`. The system call cannot be cancelled, so it keeps its thread; we count that thread as leaked and mark the volume stalled. Isolation rules in section 1.1. |
| `readStallTimeoutNonLocal` (network, removable) | 15 s | Same as above. |
| `stallBackoff` | 30 s | While a volume is marked stalled, new reads on it fail fast with `.unavailable`. One probe read is allowed after the backoff. Queues are per volume (section 1.1), so a stalled volume cannot block any other volume. |
| `saveCoordinationTimeout` (waiting to enter the coordinated write, before the replace) | 10 s | We call `NSFileCoordinator.cancel()` on that save's coordinator. The save returns `.unavailable`; the buffer stays dirty; nothing is written. `cancel()` only stops a request that is still waiting. It cannot stop an accessor block that has already started (UNVERIFIED on the Mac; test needed). |
| Save at the replace step | no timeout, BUT see section 1.3 | Once the atomic replace starts, the save is not cancellable and not timed out (C18 item 7). On a local disk it is short. On SMB it can hang. Review 2 note 2 shows this can block quit. That is an owner decision, section 1.3. |
| `saveProgressDelay` | 1 s | The UI may show a "saving" state only after this delay, to avoid flicker. |

**Termination behaviour (R-4).** `applicationShouldTerminate` returns `.terminateLater` and starts the drain. The drain is started with `Task.detached` (or a `nonisolated` async function), never a plain `Task {}`. A plain `Task {}` started from `@MainActor` code inherits the MainActor, and the drain would then wait on the thing it must not block (review 2, note 5). Only the final `reply(toApplicationShouldTerminate:)` hops back to the MainActor. Steps, in this order:
0. Stop accepting new saves. Write recovery copies of every dirty buffer (budget `terminationRecoveryBudget`, 2 s). This is NOT part of the 5 s drain.
1. Start the 5 s `terminationDrainBudget`: wait for in-flight saves, finish streams, remove presenters, flush the state store (section 1.2).

When `terminationDrainBudget` (budget 1) ends, the DECIDED flow of section 1.3 (A2, C18-QUIT-001) applies. It replaces the earlier "one sheet, wait again or quit now" design (A1):
1. If every save landed: reply `.terminateNow`, no UI.
2. If a save is still hanging: cancel the quit once (the app stays open and usable), show the non-modal banner with Show Details (no sheet, no default button), and after budget 2 add Quit Anyway. Quit Anyway is possible only when every recovery copy is durable; it is never offered after a recovery-copy failure (Q-ERR). Nila writes the text.
3. A save between "replace started" and "replace finished" is never awaited at Quit Anyway (section 1.3). The old rule "never reply `true` during a replace" no longer applies.

### 1.1 Isolation of stalled volumes (review 2, note 1)

One serial read queue and one serial write queue cannot isolate a stalled volume. A thread stuck in a system call is never freed, so every request queued behind it waits, also on local disks. New rule:
- One executor per volume (key: volume identifier from `URLResourceKey.volumeIdentifierKey`), created on first use. Each volume has one serial write queue and a small bounded read pool (2 threads).
- A global cap on leaked threads (default 8). When a volume has used all its threads on stalled calls, it is marked stalled and every new request on it fails fast with `.unavailable` until the backoff probe. Other volumes are not touched.
- The local system volume has its own executor, which is never shared with a network or removable volume.
- Stalled threads are counted and reported in diagnostics. They end when the system call returns (or at process exit; termination does not wait for them).
- Test: a fake `FileSystem` whose reads on volume A block forever; reads and saves on volume B must still finish inside their normal time.

### 1.2 State store flush (review 2, note 6)

`StateStore.flush(timeout:)` cannot be a `queue.sync`, because `sync` has no timeout. Mechanism: enqueue a barrier block on the store queue that signals a `DispatchSemaphore`; the caller waits with `semaphore.wait(timeout: .now() + 0.250)` and returns `.flushed` or `.timedOut`. Rule: `flush` must never be called from the store's own queue. It starts with `dispatchPrecondition(condition: .notOnQueue(queue))`, so a wrong call fails in tests instead of deadlocking. Tests: slow write returns `.timedOut` in about 250 ms; call from the store's own queue traps in a debug test.

### 1.3 DECIDED (C18-QUIT-001, option A2): quit while a network save is stuck

Owner chose Nila's A2 (team had recommended A1). Source: `ux/C18-QUIT-OPTIONS.md` (`m0/ux-specs` d903edb). This replaces my earlier options A/B/C.

State machine (per quit request; drain and UI are separate, guarantee 7). Open points from Vignesh's review (findings 7a and 7b) are specified here as PROPOSALS for Nila and Vignesh to confirm:

| State | What happens | Terminate reply |
|---|---|---|
| Q0 Idle | User presses Quit. `applicationShouldTerminate` starts. | none yet |
| Q1 Recovery | Write and fsync a recovery copy of every dirty buffer, including untitled ones (guarantees 1, 8). Own budget. If any copy fails: go to Q-ERR. | none |
| Q2 Drain | Save each dirty document on its volume queue. All local saves and all network saves that finish within budget 1 (5 s local, 15 s network) end the drain. | all done: reply `.terminateNow` (no UI) |
| Q3 Cancelled | Budget 1 reached and a save is still hanging. "Cancel the quit" means: reply `false` once, through `NSApp.reply(toApplicationShouldTerminate: false)` if we had returned `.terminateLater`, or by returning `.terminateCancel` if we decide at the first call. The app stays open and usable. The hanging replace keeps running on its volume queue; we do not cancel it. | `false`, once per quit request |
| Q4 Banner | A non-modal banner in the front window: "Couldn't finish saving "Notes.md" to "TeamServer". Still trying." Buttons: Show Details. No default button, no focus steal, announced to VoiceOver. | none |
| Q5 Quit Anyway offered | Budget 2 (proposed 15 s, counted from the FIRST cancel for the same stuck save, never restarted by a repeated Cmd-Q or by a new quit request while that save is still hanging) ends and the save is still hanging: the banner adds Quit Anyway. Announce "Quit Anyway is now available". | none |
| Q6 Terminate | User picks Quit Anyway. Precondition: every recovery copy is durable (guarantee 1). We call `NSApp.terminate(nil)` with a flag `forceQuitAfterRecovery = true` for this process. `applicationShouldTerminate` sees the flag, re-checks that the copies are durable, and returns `.terminateNow` without waiting for the hanging replace. The recovery copy is kept and offered at next launch (guarantee 4). | `.terminateNow` |

Rules:
- A hanging replace is never awaited at Q6. This replaces the old rule "never reply true during a replace".
- If the save finishes during Q4 or Q5, the banner changes to "Saved" and goes away. A later Cmd-Q starts again at Q0.
- Cmd-Q again before budget 2 repeats Q1 to Q3 (cheap, copies are already durable); it does not show Quit Anyway early and does not restart budget 2.
- A second quit request while Q2 is running joins the same drain.
- The file on the server is the old version or the new version (atomic replace), or untouched. The banner details say this. The replace may also finish after we are gone.
- Q-ERR (recovery copy cannot be written): no Quit Anyway ever, for this quit request. Terminate reply: `false` (the quit is cancelled once; the app stays open) UNLESS the drain still finishes with every save landed. The drain still runs in Q-ERR: saving the document is the way to make it safe, and if every dirty document is saved there is nothing to lose, so the reply is `.terminateNow` with no banner. If any save fails or hangs, the reply stays `false`. The banner says "Your changes could not be kept safely. Please save them to another location." (guarantee 2).

Nila's 9 guarantees apply to both 1.3 and 1.4 (A1 wording in her file is now A2 here):
1. Recovery copy durable (F_FULLFSYNC where available) before drain and before any save; again after each later change. No path replies `true` or offers Quit Anyway unless the copy is durable.
2. If the copy cannot be written: A2 never offers Quit Anyway; B1 replies `false`. This is the only allowed logout cancel.
3. Copies live in OS app-owned storage, never in the workspace or on the stalled volume. They are removed only after a confirmed save, never on quit.
4. Each copy has a base fingerprint. Next launch: file equals base: offer apply; file equals recovery: delete the copy silently; otherwise compare view, never overwrite.
5. One queue per volume (see 1.1). A stalled replace does not block other work.
6. Temp files from an interrupted replace are named, found, and offered for clean-up next launch. They never show as user documents, and no permanent app-managed file is added inside the workspace.
7. The drain never waits for UI. UI runs on the MainActor. B1 creates no UI before the reply.
8. Untitled and never-saved documents have recovery copies.
9. macos-26 tests: stalled SMB mount during replace, coordinated write held by another process, logout notification path, recovery copy write failure.

Implementation note: Q6 depends on an `NSApp.terminate` second pass being allowed after `.terminateCancel`. This is normal AppKit behaviour but is UNVERIFIED here; test on macos-26 (guarantee 9).

### 1.4 DECIDED (C18-QUIT-002, option B1): logout, restart, shutdown

Owner chose B1: no sheet. Save what can be saved within about 5 s, keep durable recovery copies, allow the logout, and at next launch offer Review Changes.

Flow:
1. Detect power off or logout. Signal: `NSWorkspace.willPowerOffNotification`. UNVERIFIED: whether it fires for logout, restart and shutdown, and whether it arrives before `applicationShouldTerminate`. Needs a macos-26 test. Fallback signal to test in the same run: the Apple event reason on the quit request (`kAEQuitReason`, values for logout, restart, shutdown). Until verified, B1 must not be claimed to work; the code path stays behind a flag and the default quit path (1.3) is used.

   **GAP, NEEDS OWNER ACKNOWLEDGEMENT (not decided here; Vignesh finding 7c).** While the logout signal is unverified, a logout or shutdown takes the 1.3 path. With a hanging network save that path cancels the quit once (Q3), which cancels the logout. C18-QUIT-002 (B1) rejected exactly that. So until the macos-26 signal test passes, B1 is not in effect and this behaviour is a temporary gap. Two ways to close it, for the owner or Arul to choose: (a) the owner acknowledges the gap for the interim; (b) the macos-26 signal test (notification and Apple-event reason, guarantee 9) becomes a gate before C18-QUIT-002 is claimed as implemented.
2. Recovery copies are written and made durable first (guarantee 1). Then a drain with a hard cap of 5 s total, local and network together. No UI is created.
3. At the cap, or when all saves land, reply `.terminateNow`. Saves that did not finish are not retried and are not awaited.
4. If any recovery copy could not be written: reply `false` and log why. This is the only allowed logout cancel (guarantee 2). The old "reply true anyway, record unsaved, no copy" idea is dropped.
5. Next launch: a sheet or banner "IYAL kept your changes from before the restart. 2 documents have changes that were not saved to their files." Buttons: Review Changes (default, Return), Later (Esc). Esc discards nothing. Discard exists only inside review, per document. Compare view follows guarantee 4.

Tests: simulated power-off notification with a stalled network volume (drain ends at 5 s, reply `true`, copies present); recovery write failure replies `false`; next-launch review with file equal to base, equal to recovery, and changed. The real notification path is a macos-26 test (guarantee 9).

Reason for the numbers: they are my starting estimates, not measured. 5 s keeps quit responsive; 15 s for network volumes follows the idea that a user waits longer for a network file. Please do not treat them as product promises. Test needed on the Mac: a coordinated write held by another process, and a stalled network mount (C18 item 12, "verify on macos-26").

## 2. O-4: isolation table rows for UI and system types (R-10)

Rule: every type that touches AppKit is `@MainActor`. Types the system calls on its own queues are `nonisolated`, hold no UI state, and only forward a `Sendable` message to the owner. Anything on the `@unchecked Sendable` list needs a reason and a reviewer.

| Type | Isolation | Notes |
|---|---|---|
| `AppDelegate` (`NSApplicationDelegate`) | `@MainActor` | Owns the termination handler. Holds no document state. |
| Termination handler (`applicationShouldTerminate`) | `@MainActor` entry, returns `.terminateLater`; drain runs in `Task.detached` or a `nonisolated` async function (a plain `Task {}` would inherit the MainActor) | Calls `reply(toApplicationShouldTerminate:)` on the MainActor. Never blocks the MainActor (the only allowed blocking call is the bounded state flush). |
| `NSWindowController` subclasses, `NSViewController`, `NSDocument`-like shells, views | `@MainActor` | Subscribe to engine streams through one adapter per window; finish the subscription on window close (item 8). |
| `CommandRegistry` | `@MainActor` | Menus and key routing only. Async work goes through typed `AppCommand` handlers (C7 split). |
| `DocumentSession` facade | `@MainActor` | Keystroke path is synchronous with no `await` (D1a). Off-main work uses snapshots plus a version (item 4). |
| `NSFilePresenter` objects (one per open file, directory and root) | `nonisolated` `NSObject` subclass; on the `@unchecked Sendable` list | Presenter queue is its own `OperationQueue`, never the coordination queue and never main. Callbacks only yield a `Sendable` event into an `AsyncStream`; they touch no UI and no session. Every completion handler is called on every path. Reviewer: Vignesh. |
| File coordination executors | one per volume: a serial write queue and a bounded read pool (2) each; global leaked-thread cap (section 1.1) | Never main, never the cooperative pool. Replaces the single read queue and single write queue of R-9. |
| `WorkspaceAccess`, save pipeline | actor (one save in flight per file; invariants re-checked after each `await`, item 6) | |
| `StateStore` | `Sendable` final class with an internal serial queue (R-3) | The MainActor `flush(timeout:)` is the one allowed blocking call: semaphore wait with a 250 ms timeout, never called from the store's own queue (section 1.2). |
| Change streams | `Sendable` `AsyncStream` with buffering policy, `.gap` and `.rescanRequired` markers | |
| PTY, terminal | PTY reads on `DispatchSource`; emulator state behind one executor or lock; view reads a lock-protected `Sendable` store with dirty rows (D6, item 9) | Not blocking until M6. |
| Approval authority (AI apply) | placeholder actor | From M0-06c; AI apply checks `(snapshot, version)` atomically (VG-11.6). |
| `TimeoutPolicy`, `OperationID`, `RecoveryRef`, `DiskState` | `Sendable` values | |

Open for Aravind: confirm window and view controller rows, and whether any AppKit delegate needs `nonisolated` conformance with a hop to the MainActor (UNVERIFIED with Swift 6 strict mode on the Mac toolchain).

## 3. INV-5 label table (closes the design part of ADR7-C2)

INV-5 must compare more than block kinds, spans and hashes. It also compares the table of labels, before and after every intent, on the production parser. Labels are keyed by a normalised form.

**Label normalisation (CommonMark 4.7):** strip the outer brackets, trim, collapse every run of white space (space, tab, line ending) to one space, then Unicode case-fold. Two labels are the same if their normalised forms are equal. Two more rules (review 2, note 7):
- Matching uses the RAW label text, with no unescaping. `[a\!]` and `[a!]` are different labels.
- A label has at most 999 characters between the brackets, and at least one non-white-space character. Anything else is not a label, so it is neither a definition nor a reference.

Footnote labels: the same rules are assumed. UNVERIFIED for the production parser; they must be tested.

| Table | Entry | Compared before vs after | Reject when |
|---|---|---|---|
| Link reference definitions | normalised label -> (destination, title, owning block id). The first definition for a label wins; later ones are kept in a "shadowed" list | the set of labels, the winning entry for each label, the shadowed list | a label is added, removed, renamed or its winning entry changes, and the intent is not a definition-edit intent that declared it |
| Link and image references (full `[t][l]`, collapsed `[l][]`, shortcut `[l]`) | per use: (owning block id, ordinal in block) -> resolved or not, and winning label | the resolved or not state and the winning label of every use in blocks the intent did not own | any use outside the edited block changes state (the `[a]: /x` renamed to `[b]: /x` case from Vignesh's probe) |
| Footnote definitions `[^l]: ...` | normalised label -> owning block id | the set of labels and owner of each | a label is added, removed or renamed outside a declared footnote-edit intent |
| Footnote references `[^l]` | per use: (owning block id, ordinal) -> resolved or not | state of each use, and the order of first use (the order decides the printed numbers) | any use outside the edited block changes state, or the order of first use changes |
| Text that only looks like a definition | a block that starts with `[label]:` | n/a | Interim rule MD-R2 stays until this table exists: new text that starts a definition, and edits of a definition block, are rejected. |

Gate rule: compute the tables for the whole document before and after the intent. The allowed delta is exactly what the intent declares (its "compound effects", section 3.1 item 9). Any other difference rejects the intent with no write. A first version may fall back to reject-all-definition-edits (the MD-R2 behaviour) and add definition-edit intents later.

Exit test for ADR7-C2: `inv5_referenceLabelGap_knownIssue` passes without `withKnownIssue`, plus tests for each row above (rename, delete, add, shadow, case change, whitespace change, footnote reorder), plus two new rows: (1) escaped label: `[a\!]: /x` and `[a!]: /x` are two labels, and a use `[a!]` resolves only to the second; (2) length limit: a label of 999 characters is a label, one of 1000 characters is plain text, and an intent that makes a label cross 1000 is rejected as a lost definition. Also the doc-level check from Vignesh stays: compare the whole document, so "a definition became a paragraph continuation" is caught, and the first definition wins.
