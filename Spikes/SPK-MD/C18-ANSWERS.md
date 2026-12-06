# C18 answers to Aravind (O-1, O-4) and the INV-5 label table

Author: Karthik. Date: 2026-12-06. Status: PROPOSAL for Vignesh and Aravind to review (revision 2, after Vignesh review 2 of 75c81fe; two items are owner + Nila decisions). Nothing here has run on a Mac (UNVERIFIED). Source of the objections: `implementation/audit/M0-17-XCODE-PROJECT-AND-CI-PLAN.md` section 6.
Wording shown to users belongs to Nila. I give behaviour only.

## 1. O-1: timeout numbers

All values live in one `Sendable` struct, `TimeoutPolicy`, with a default value and a test value. The clock is injected, so tests do not sleep. The numbers are PROVISIONAL until measured on the macOS runner and the reference Mac. Aravind keeps them in one file as he proposed.

| Name | Value | What happens at the limit |
|---|---|---|
| `terminationDrainBudget` | 5 s in total | See below. |
| `terminationRecoveryBudget` | 2 s, its own budget, separate from the drain budget | Recovery copies of all dirty buffers are written to the recovery store (app-owned storage, local disk) FIRST, before the drain budget starts (review 2, note 4: one rule only). A buffer whose copy did not finish in time is reported to the sheet as "no recovery copy", and "quit now" is not offered as safe for it. |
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

When `terminationDrainBudget` ends:
1. If every save landed: reply `true`.
2. If some saves have not landed: the UI shows one sheet listing those documents with two choices: wait again (one more budget), or quit now. Quit now is safe for a document only if its recovery copy exists; a `RecoveryRef` is shown on next launch. Nila writes the text.
3. A save that is between "replace started" and "replace finished": see section 1.3. The old rule "never reply `true` during a replace" is NOT final. It can hang quit on SMB, so it needs the owner decision below.

### 1.1 Isolation of stalled volumes (review 2, note 1)

One serial read queue and one serial write queue cannot isolate a stalled volume. A thread stuck in a system call is never freed, so every request queued behind it waits, also on local disks. New rule:
- One executor per volume (key: volume identifier from `URLResourceKey.volumeIdentifierKey`), created on first use. Each volume has one serial write queue and a small bounded read pool (2 threads).
- A global cap on leaked threads (default 8). When a volume has used all its threads on stalled calls, it is marked stalled and every new request on it fails fast with `.unavailable` until the backoff probe. Other volumes are not touched.
- The local system volume has its own executor, which is never shared with a network or removable volume.
- Stalled threads are counted and reported in diagnostics. They end when the system call returns (or at process exit; termination does not wait for them).
- Test: a fake `FileSystem` whose reads on volume A block forever; reads and saves on volume B must still finish inside their normal time.

### 1.2 State store flush (review 2, note 6)

`StateStore.flush(timeout:)` cannot be a `queue.sync`, because `sync` has no timeout. Mechanism: enqueue a barrier block on the store queue that signals a `DispatchSemaphore`; the caller waits with `semaphore.wait(timeout: .now() + 0.250)` and returns `.flushed` or `.timedOut`. Rule: `flush` must never be called from the store's own queue. It starts with `dispatchPrecondition(condition: .notOnQueue(queue))`, so a wrong call fails in tests instead of deadlocking. Tests: slow write returns `.timedOut` in about 250 ms; call from the store's own queue traps in a debug test.

### 1.3 OWNER + NILA DECISION NEEDED: quit while a replace hangs (review 2, note 2)

Problem: on SMB, `replaceItemAt` can hang with no timeout. If we also never reply `true` during a replace, the app can never quit. The data effect: the file on the server is either the old version or the new version (atomic replace), and a recovery copy of the new text exists locally. This changes data-loss behaviour, so it is not mine to decide.

| Option | Behaviour | Data risk | UX cost |
|---|---|---|---|
| A (recommended) | After a second budget (`replaceHangBudget`, proposed 15 s, counted from the quit request), the sheet offers "Quit now" for the hanging document, shown with a clear warning. "Quit now" replies `true`. The recovery copy is kept and offered on next launch. | The replace may finish late on the server after we are gone, or never. The user is told the file on the server might be the old or the new version. Recovery copy is the safety net. | One more sheet state; Nila writes the warning. |
| B | Never reply `true` during a replace; show "Force Quit" instructions only. | None from us. The app can stay un-quittable until the OS or the user kills it. Force-quit has the same data effect as option A but with no warning and no recovery message. | Worst for the user; the app looks frozen. |
| C | Reply `true` automatically after `replaceHangBudget` with no extra sheet, and show the recovery message at next launch. | Same as A but the user has no say at quit time. | Fewer clicks; less control. Not good if the user wants to wait. |

My recommendation: A. It keeps the user in control, it is honest about the risk, and the recovery copy is already on disk. B can trap the user and does not protect data any better than A. Marked: OWNER + NILA DECISION NEEDED. Nila's side: `/home/user/iyal-nila-ux/ux/C18-QUIT-OPTIONS.md` (branch `m0/ux-specs`). That file was not present when I wrote this, so these options were written independently and must be matched to hers.

### 1.4 OWNER + NILA DECISION NEEDED: logout, restart, shutdown with a pending sheet (review 2, note 3)

Problem: a sheet that waits for user input during `.terminateLater` can cancel a logout or restart when nobody is at the Mac. (An app that does not answer, or replies `false`, stops the OS from logging out.) We can detect it with `NSWorkspace.willPowerOffNotification`. Whether this also fires for logout and for restart is UNVERIFIED and must be tested on the Mac. The remaining question is what to do.

| Option | Behaviour | Data risk | UX cost |
|---|---|---|---|
| A (recommended) | When the OS is powering off or logging out, show no sheet. Choose "quit now" automatically for documents that have a recovery copy and reply `true` at the end of the drain budget. A document without a recovery copy gets one more short attempt (`terminationRecoveryBudget`); if that fails, reply `true` anyway and record it as "unsaved, no copy" in the next-launch message. | Same as quit now with recovery copies. A small risk remains for a document whose recovery write failed; the user is told at next launch. | No sheet; next launch shows what was recovered. Nila writes that message. |
| B | Show the sheet and wait. | None from us, but a logout or restart can be cancelled by an unattended Mac. macOS may also force the app to stop after its own timeout, so the sheet may not protect anything. | A user who left the Mac finds it not shut down. |
| C | Reply `false` (cancel logout) only if a document has no recovery copy; otherwise as option A. | Never loses a document without a copy. | Rare cancelled logouts, with a notification explaining why. |

My recommendation: A, with C as the fallback for the rare no-copy case if the owner prefers zero data loss over unattended shutdown. Marked: OWNER + NILA DECISION NEEDED. Same Nila file as above; same caveat.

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
