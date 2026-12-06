# C18 answers to Aravind (O-1, O-4) and the INV-5 label table

Author: Karthik. Date: 2026-12-06. Status: PROPOSAL for Vignesh and Aravind to review. Nothing here has run on a Mac (UNVERIFIED). Source of the objections: `implementation/audit/M0-17-XCODE-PROJECT-AND-CI-PLAN.md` section 6.
Wording shown to users belongs to Nila. I give behaviour only.

## 1. O-1: timeout numbers

All values live in one `Sendable` struct, `TimeoutPolicy`, with a default value and a test value. The clock is injected, so tests do not sleep. The numbers are PROVISIONAL until measured on the macOS runner and the reference Mac. Aravind keeps them in one file as he proposed.

| Name | Value | What happens at the limit |
|---|---|---|
| `terminationDrainBudget` | 5 s in total | See below. |
| `terminationStateFlushBudget` | 250 ms (the MainActor `flush()` from R-3, the one allowed blocking call) | Stop waiting. Recovery data is already on disk, because dirty buffers are written to the recovery store (app-owned storage) before the drain starts. |
| `readStallTimeoutLocal` | 5 s | The read returns `.unavailable(volume)`. The system call cannot be cancelled, so it keeps its thread; we count it as stalled. |
| `readStallTimeoutNonLocal` (network, removable) | 15 s | Same as above. |
| `stallBackoff` | 30 s | While a volume is marked stalled, new reads on it fail fast with `.unavailable`. One probe read is allowed after the backoff. Reads and writes use separate queues (R-9), so a stalled read does not block a save on another volume. |
| `saveCoordinationTimeout` (waiting to enter the coordinated write, before the replace) | 10 s | The save returns `.unavailable`; the buffer stays dirty; nothing is written. |
| Save at the replace step | no timeout | Once the atomic replace starts, the save is not cancellable and not timed out (C18 item 7). It is short and local to the volume. |
| `saveProgressDelay` | 1 s | The UI may show a "saving" state only after this delay, to avoid flicker. |

**Termination behaviour (R-4).** `applicationShouldTerminate` returns `.terminateLater` and starts an async drain. The drain never waits on the MainActor. Steps: stop accepting new saves, write recovery copies of every dirty buffer, wait for in-flight saves, finish streams, remove presenters, flush the state store. When `terminationDrainBudget` ends:
1. If every save landed: reply `true`.
2. If some saves have not landed: the UI shows one sheet listing those documents with two choices: wait again (one more budget), or quit now. Quit now is safe because recovery copies exist and a `RecoveryRef` is shown on next launch. Nila writes the text.
3. The app never replies `true` while a save is between "replace started" and "replace finished". That step is short.

Reason for the numbers: they are my starting estimates, not measured. 5 s keeps quit responsive; 15 s for network volumes follows the idea that a user waits longer for a network file. Please do not treat them as product promises. Test needed on the Mac: a coordinated write held by another process, and a stalled network mount (C18 item 12, "verify on macos-26").

## 2. O-4: isolation table rows for UI and system types (R-10)

Rule: every type that touches AppKit is `@MainActor`. Types the system calls on its own queues are `nonisolated`, hold no UI state, and only forward a `Sendable` message to the owner. Anything on the `@unchecked Sendable` list needs a reason and a reviewer.

| Type | Isolation | Notes |
|---|---|---|
| `AppDelegate` (`NSApplicationDelegate`) | `@MainActor` | Owns the termination handler. Holds no document state. |
| Termination handler (`applicationShouldTerminate`) | `@MainActor` entry, returns `.terminateLater`; drain runs in a `Task` off the MainActor | Calls `reply(toApplicationShouldTerminate:)` on the MainActor. Never blocks the MainActor (the only allowed blocking call is the bounded state flush). |
| `NSWindowController` subclasses, `NSViewController`, `NSDocument`-like shells, views | `@MainActor` | Subscribe to engine streams through one adapter per window; finish the subscription on window close (item 8). |
| `CommandRegistry` | `@MainActor` | Menus and key routing only. Async work goes through typed `AppCommand` handlers (C7 split). |
| `DocumentSession` facade | `@MainActor` | Keystroke path is synchronous with no `await` (D1a). Off-main work uses snapshots plus a version (item 4). |
| `NSFilePresenter` objects (one per open file, directory and root) | `nonisolated` `NSObject` subclass; on the `@unchecked Sendable` list | Presenter queue is its own `OperationQueue`, never the coordination queue and never main. Callbacks only yield a `Sendable` event into an `AsyncStream`; they touch no UI and no session. Every completion handler is called on every path. Reviewer: Vignesh. |
| File coordination executor | dedicated serial queues, one for reads and one for writes (R-9) | Never main, never the cooperative pool. |
| `WorkspaceAccess`, save pipeline | actor (one save in flight per file; invariants re-checked after each `await`, item 6) | |
| `StateStore` | `Sendable` final class with an internal serial queue (R-3) | The MainActor `flush()` is the one allowed blocking call. |
| Change streams | `Sendable` `AsyncStream` with buffering policy, `.gap` and `.rescanRequired` markers | |
| PTY, terminal | PTY reads on `DispatchSource`; emulator state behind one executor or lock; view reads a lock-protected `Sendable` store with dirty rows (D6, item 9) | Not blocking until M6. |
| Approval authority (AI apply) | placeholder actor | From M0-06c; AI apply checks `(snapshot, version)` atomically (VG-11.6). |
| `TimeoutPolicy`, `OperationID`, `RecoveryRef`, `DiskState` | `Sendable` values | |

Open for Aravind: confirm window and view controller rows, and whether any AppKit delegate needs `nonisolated` conformance with a hop to the MainActor (UNVERIFIED with Swift 6 strict mode on the Mac toolchain).

## 3. INV-5 label table (closes the design part of ADR7-C2)

INV-5 must compare more than block kinds, spans and hashes. It also compares the table of labels, before and after every intent, on the production parser. Labels are keyed by a normalised form.

**Label normalisation (CommonMark 4.7):** strip the outer brackets, trim, collapse every run of white space (space, tab, line ending) to one space, then Unicode case-fold. Two labels are the same if their normalised forms are equal. Footnote labels: the same rule is assumed. UNVERIFIED for the production parser; it must be tested.

| Table | Entry | Compared before vs after | Reject when |
|---|---|---|---|
| Link reference definitions | normalised label -> (destination, title, owning block id). The first definition for a label wins; later ones are kept in a "shadowed" list | the set of labels, the winning entry for each label, the shadowed list | a label is added, removed, renamed or its winning entry changes, and the intent is not a definition-edit intent that declared it |
| Link and image references (full `[t][l]`, collapsed `[l][]`, shortcut `[l]`) | per use: (owning block id, ordinal in block) -> resolved or not, and winning label | the resolved or not state and the winning label of every use in blocks the intent did not own | any use outside the edited block changes state (the `[a]: /x` renamed to `[b]: /x` case from Vignesh's probe) |
| Footnote definitions `[^l]: ...` | normalised label -> owning block id | the set of labels and owner of each | a label is added, removed or renamed outside a declared footnote-edit intent |
| Footnote references `[^l]` | per use: (owning block id, ordinal) -> resolved or not | state of each use, and the order of first use (the order decides the printed numbers) | any use outside the edited block changes state, or the order of first use changes |
| Text that only looks like a definition | a block that starts with `[label]:` | n/a | Interim rule MD-R2 stays until this table exists: new text that starts a definition, and edits of a definition block, are rejected. |

Gate rule: compute the tables for the whole document before and after the intent. The allowed delta is exactly what the intent declares (its "compound effects", section 3.1 item 9). Any other difference rejects the intent with no write. A first version may fall back to reject-all-definition-edits (the MD-R2 behaviour) and add definition-edit intents later.

Exit test for ADR7-C2: `inv5_referenceLabelGap_knownIssue` passes without `withKnownIssue`, plus tests for each row above (rename, delete, add, shadow, case change, whitespace change, footnote reorder).
