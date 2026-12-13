# M0-08a: Module Contract Agreement (DRAFT, Karthik's side)

**Author:** Karthik. **Counterparty:** Aravind (fills section 5 and countersigns). **Reviewer before freeze:** Vignesh (VG-10).
**Status:** AGREED-DRAFT only where marked; nothing here is an accepted ADR. No code exists. Inputs: M0-03 (Aravind, section 8 and 9), M0-04 (mine, sections 11-12), M0-05 VG-10 and VG-11.
**Fact marking:** unverified library/Apple behavior stays UNVERIFIED as in M0-04.

## 0. Corrections to my M0-04 in light of VG-10 / VG-11

1. M0-04 section 12 sketched `DocumentSession` as an `actor`. VG-11.2 (editable state is `@MainActor`, background work on immutable `Sendable` snapshots with version check) is better for TextKit/`NSUndoManager`/IME integration. I adopt it: see 2 and 3.
2. M0-04 said the engine owns undo. VG-10 lists undo ownership as part of the joint contract. I keep my position (engine-owned operation log, thin `NSUndoManager` bridge) as the proposal, but it **depends on TD-003** (see 3.3): a web editor with its own transaction history makes this harder.
3. VG-10 is right that the Editor-DocumentEngine contract cannot be frozen before TD-003/TD-004 jointly produce it. Karthik owns the contract, Aravind consumes, Vignesh reviews before freeze, neither writes production code against it until accepted.

## 1. Answers to Aravind's challenges addressed to Karthik (M0-03 section 9)

| # | Question | Answer | Status |
|---|---|---|---|
| 1 | Does `DocumentEngine` accept source-range edits with block IDs and a version check, and publish patches rather than whole-doc re-renders? What is its cost on the L fixture? | Yes. Edits arrive as typed `EditIntent`s carrying `BlockID`, optional byte range inside the block, and `expectedVersion`; the engine returns `EditResult` with a `DocumentPatch` (changed block IDs, new spans, new version) and the inverse intent. Whole-document replace is not offered; if either editor candidate needs it, that is a defect in the candidate (breaks AC-DOC-008). Cost is **not yet measured**: SPK-MD-04 measures full analysis and edit-to-new-spans on FX-MD-023 L (5 MB) with proposed gates of 150 ms full parse per 1 MB and 16 ms p95 edit-to-patch; I will publish numbers before SPK-ED-02 starts. Design intent: edit cost proportional to the edited block plus index update, not document size; re-analysis is block-local with a fallback to full re-parse when a block's kind changes in a way that can alter following blocks (fence open/close, list/quote continuation). The fallback cost is exactly what SPK-MD-04 must measure. | AGREED-DRAFT (cost UNMEASURED) |
| 2 | Does the engine own undo history? | Proposal: yes, one engine-owned operation log (user, AI change set as one group, diagram edits) with a thin `NSUndoManager` bridge. Not agreed to be final: it depends on TD-003. With TextKit 2 the bridge is natural. With a web editor that has its own history, either the web history is disabled and every transaction flows through the engine (extra round trip, latency risk) or we get two histories. SPK-ED-02 must test this; I will not defend the proposal against evidence. | OPEN until TD-003 |
| 3 | Where does emulator state live for hidden/detached sessions? PTY backpressure and chunk size? | Engine-side, headless, one emulator per session (`TerminalEngine`); views attach and detach and may request `ScreenSnapshot`. This favors a Swift emulator core; xterm.js would require a hidden WebView per session or state serialization (UNVERIFIED). PTY reads on a `DispatchSource` on a dedicated queue (never the cooperative pool, VG-11.5); bounded ring buffer; when the consumer lags, stop reading the master so the kernel buffer fills and the child blocks (no byte loss). Delivery to the UI is coalesced (proposal: at most one batch per display frame, target chunk 16-64 KB; to be tuned in SPK-TERM-01/02). If you pick xterm.js, say how AC-TERM-006/007 are met. | AGREED-DRAFT (chunk size UNMEASURED) |
| 4 | Can the engine tolerate provisional IME text without bumping the version? | Proposal: the editor keeps marked text out of the engine until commit; the engine exposes `beginComposition(block)` / `endComposition` so it (a) defers external-reload patches that would touch that block, (b) does not autosave a version containing provisional text, and (c) queues incoming patches for that block until composition ends. Provisional text never enters `SourceDocument`. If SPK-ED-03 shows that committing characters per keystroke is required for a candidate (e.g. a web editor that owns the text), the contract changes; this is a TD-003 dependency. | BLOCKED-ON-TD-003 |
| 5 | Keychain without sandbox (access group, provisioning) | I have **not** verified this against primary sources. M0-04 section 7.4 states the plan: `SecretStore` protocol, fake in-memory implementation for Cloud/GH, real Keychain probes inside SPK-SBX-01 on a signed build on the Mac. Whether an unsigned or ad-hoc-signed GH test host can use the Keychain, and whether a data-protection keychain item needs an access group entitlement, are open facts. Nothing in the contract depends on the answer: `SecretStore` hides it. | OPEN (fact UNVERIFIED) |
| 6 | Does the coordinated save leave a transient same-directory file, and for how long? | Verified on this Mac (APFS, macOS 27.2.1; M0-04 section 0.2): `Data.write(.atomic)`, also inside a coordinated write, creates a visible `<name>.sb-*` sibling during the write. `FileManager.replaceItemAt` with the replacement staged outside the workspace produced no sibling in one same-volume sample. So the planned save path (strategy B/C, staging in app support) leaves zero workspace artifacts on APFS same-volume, unproven elsewhere (SPK-WS-01). Please do not use `NSDocument` safe-save, `Data.write(.atomic)` or direct `FileManager` content writes; I will supply the banned-API lint rule proposal. Any save path you add must be demonstrated by the SPK-ISO-01 ledger. | AGREED-DRAFT (APFS only) |
| 7 | One fixture corpus including Tamil and the ED-FX files? | Yes. One manifest-driven corpus under `Tests/Fixtures/Markdown` (M0-04 2.4, FX-MD-015 already includes Tamil conjuncts and pulli). Your ED-FX-01 and others are added as entries with hash, purpose and requirement IDs; Iniya reviews the manifest. Fixtures stay byte-exact via `-text` attributes and recipe hashes. | AGREED-DRAFT |

Also from your section 4.1 (terminal seam): accepted in principle; the `TerminalSurface` adapter is yours, the session API is mine (C9). The `screenSnapshot` is engine-side per answer 3.

## 2. Reconciled contract table

Legend. Isolation: **MA** `@MainActor`; **Act** custom actor; **Val** `Sendable` value types / pure functions; **Cls** `Sendable` final class with internal serial queue. Status: **AGREED-DRAFT** names and responsibilities agreed in principle, details may still change; **OPEN** needs discussion; **BLOCKED-ON-TD-xxx**. Owner = who writes and maintains the contract and implementation; Aravind's C-numbers kept, my new ones appended. Module names follow REPOSITORY_STRUCTURE.

| ID | Contract | Module | Owner | Consumer | Isolation | Status |
|---|---|---|---|---|---|---|
| C0 | Shared value types: `WorkspaceID`, `DocumentID`, `BlockID`, `DocumentVersion`, `Fingerprint`, `RelativePath`, `ByteRange`, `StateLocation` | AppDomain | Karthik | all | Val | AGREED-DRAFT |
| C1 | `WorkspaceRegistry` (create/list/open/relink/forget, bookmark storage) | WorkspaceAccess (storage via AppInfrastructure) | Karthik | Aravind | Act | AGREED-DRAFT; bundle id undecided (AR-14) |
| C2 | `WorkspaceAccess` (enumerate, read with fingerprint, conflict-checked save, create/rename/move/trash with reference-impact report, guarantee report) | WorkspaceAccess | Karthik | Aravind, DocumentEngine, AIOrchestration | Act (blocking coordinator calls on a dedicated serial queue, never MA, never the cooperative pool) | AGREED-DRAFT; save strategy BLOCKED-ON-TD-005 |
| C3 | `WorkspaceChangeEvent` stream (created/modified/deleted/moved/replaced, with source and self-write suppression by fingerprint) | WorkspaceAccess | Karthik | Aravind, DocumentEngine | Val over AsyncStream | AGREED-DRAFT |
| C4 | `DocumentSession` (snapshot, patch stream, `apply(EditIntent, expectedVersion)`, dirty and disk state, save/reload/resolve conflict, composition markers, UTF-16 adapter) | DocumentEngine | Karthik defines; Aravind consumes | Aravind, AIOrchestration | MA facade over a Val `SourceDocument` core (per VG-11.2); background parse/serialize on `Sendable` snapshots with version check | BLOCKED-ON-TD-003/TD-004 (section 3) |
| C5 | `EditIntent` / `EditResult` (typed edits with block IDs, preconditions, inverse) | DocumentEngine (types in AppDomain) | Karthik defines; Aravind and AI both produce | Aravind, AIOrchestration, DiagramEngine | Val | BLOCKED-ON-TD-003 for text-level intents; block-level intents AGREED-DRAFT |
| C6 | `UndoCoordinator` (operation log, groups, bridge to `NSUndoManager`) | DocumentEngine core; bridge in app | Karthik core, Aravind bridge | Aravind | MA (bridge), Val log | OPEN; BLOCKED-ON-TD-003 |
| C7 | `AppCommand` / `CommandRegistry` | AppDomain | Aravind (Karthik reviews for platform neutrality) | Aravind, Karthik | Val | AGREED-DRAFT |
| C8 | `AppStateStore` (window/restoration/preferences schema owned by Aravind; storage, versioning and migration by Karthik via `StateStore`) | AppInfrastructure | Karthik storage, Aravind schema | Aravind | Cls | AGREED-DRAFT |
| C9 | `TerminalEngine` / `TerminalSession` (open, state stream, backpressured output stream, write, resize, signal, terminate, foreground command, cwd, engine-side `ScreenSnapshot`) | TerminalEngine | Karthik | Aravind | Act per session | AGREED-DRAFT; emulator core BLOCKED-ON-TD-010 |
| C9a | `TerminalSurface` (view adapter: attach, feed, input, resize, focus, search, copy, paste) | app target | Aravind | Aravind | MA | AGREED-DRAFT; implementation BLOCKED-ON-TD-010 |
| C10 | `DiagramRenderer` (Mermaid render returning `SanitizedSVG` or error with line/col; `SanitizedSVG` constructible only by the sanitizer) | DiagramEngine protocol; WKWebView host in app | Karthik contract and sanitizer; Aravind WebView host (AR-18) | Aravind, DocumentEngine | Act (host: MA for WKWebView) | AGREED-DRAFT; BLOCKED-ON-TD-006 (renderer) |
| C11 | `DomainError` taxonomy with stable codes; UI mapping is Aravind/Nila | AppDomain | Karthik codes, Nila copy, Aravind mapping | all | Val | AGREED-DRAFT |
| C12 | Fixtures and manifest (corpus layout, hashes, requirement IDs) | Tests/Fixtures | Karthik and Iniya | all | n/a | AGREED-DRAFT |
| C13 | `AIOrchestrator` / `ChangeSetService` (propose, validate, preview diff, accept selection, reject, undo) | AIOrchestration | Karthik | Aravind (review UI) | Act | AGREED-DRAFT; schema BLOCKED-ON-TD-013 |
| C14 | `AIProvider`, `ProviderRouter`, `SecretStore`, `ConsentLedger` (locality-typed requests, structural no-fallback) | AIOrchestration | Karthik | Aravind (settings, disclosure UI) | Act / Val | AGREED-DRAFT; BLOCKED-ON-TD-013/TD-014, DR-K6 |
| C15 | `ApprovalToken` (capability minted only by UI on a user gesture; required to execute AI shell proposals and remote-transmission consent) | AppDomain (type), UI mints | Karthik type, Aravind minting UI | Karthik engines | Val (unforgeable by construction) | OPEN: Yazhini to judge whether compile-time enforcement suffices |
| C16 | `SVGDocument` / `SVGEditIntent` (span-preserving, sanitizer, geometry queries) | DiagramEngine | Karthik | Aravind (canvas) | Val core, Act wrapper | BLOCKED-ON-TD-008; editing surface TD-009 |
| C17 | `FlowchartDocument` / `FlowchartEditIntent` (statement-span model; translates to C5 spans) | DiagramEngine | Karthik | Aravind (canvas, outline) | Val core | BLOCKED-ON-TD-007 |
| C18 (new) | Concurrency isolation map (VG-11): language mode, executor rules for coordination, presenter callbacks, PTY, AI streaming, save, version-checked results | cross-cutting ADR/section in E2-01 | Karthik drafts, Aravind reviews UI side | all | n/a | OPEN: needs writing before first production Swift |

Rules shared by all contracts: Swift 6 language mode, complete strict concurrency, warnings as errors from project creation (VG-11.1; AR-17); results from background work apply only if `version` still matches, stale results are discarded, never merged; no raw filesystem URLs for content cross the boundary; errors are `DomainError` codes, not strings.

## 3. Editor <-> DocumentEngine contract (VG-10)

Owner: Karthik. Consumer: Aravind. Reviewer before freeze: Vignesh. Produced jointly by SPK-MD-01..04 and SPK-ED-01..03; I recommend one combined report and one ADR draft instead of two.

### 3.1 Experiment-independent part (can be drafted now, frozen after Vignesh review of the draft, regardless of TD-003)

1. **Single owner of the document model.** `DocumentEngine` owns bytes, spans, opaque segments and version. Editors render a projection; they never hold the authoritative text. (A web editor's internal JS model is a *cache* of the projection; section 3.2 covers what that costs.)
2. **Identity and version.** `BlockID` is session-scoped and stable across edits that do not delete the block; `DocumentVersion = (counter, contentHash)`. Every intent carries `expectedVersion`; mismatch returns `.rejected(.stale(currentVersion))`; no silent rebasing in P0.
3. **Snapshot and patch.** `DocumentSnapshot`: ordered block tree with `BlockID`, kind, byte span, opaque flag, inline runs (kind, span), disk state, dirty flag, version. `DocumentPatch`: replaced/inserted/deleted block IDs, new spans for affected blocks, new version, optional selection hint. Patches are delivered in version order, none skipped; a consumer that falls behind requests a snapshot.
4. **Coordinates.** Engine coordinates are UTF-8 byte offsets relative to the block (or to the document where stated). The engine supplies `utf16Offset(forByte:)` / `byteOffset(forUTF16:)` per block for AppKit/TextKit and JS bridges, tested on FX-MD-015 (emoji ZWJ, combining marks, Tamil, RTL). Selection is expressed as (BlockID, offset) pairs, never as global offsets that shift under patches (resolves VG-08 range-mapping direction; Aravind to confirm against his selection model).
5. **Intent vocabulary, block level:** insert block (kind, position), delete block, move block, replace block content from a typed `BlockSpec`, change block kind (paragraph, heading level, list type), list indent/outdent, table structure ops (insert/delete row/column), insert asset reference (relative path validated by `WorkspaceAccess`). Same type is used by AI (C13) and diagram edits (C16/C17 translate to spans). Each intent returns its inverse.
6. **Opaque blocks:** never edited through text intents; only delete/move/replace-as-source (explicit "edit source" intent carrying raw bytes, UTF-8 validity checked). UI treatment is Nila's.
7. **Disk state and external change:** `diskState` enum is part of the snapshot (`cleanSynced`, `externalChangedWhileClean`, `externalChangedWhileDirty`, `deletedExternally`, `movedExternally`, `replacedByDirectory`, `permissionLost`, `unreadable`, `volumeGone`). Reload and conflict resolution are engine commands (`reload`, `keepMine`, `saveAsCopy`, `compare` returning a diff model). Autosave policy (DR-K2) is app-level but always routed through the conflict-checked save.
8. **Save semantics (VG-11.3):** save serializes version N off the main thread, writes via C2, records `savedVersion = N`; the document stays dirty while `currentVersion > N`.
9. **Locality guarantee:** an applied intent changes no bytes outside the target block span (INV-3), except where an intent explicitly declares a compound effect (e.g. list renumbering) which is listed in the intent's contract and fixture-tested.
10. **Performance interface:** engine reports per-intent apply time and patch size in debug signposts so SPK-ED-02 can measure the projection cost without instrumenting the editors.

### 3.2 Part that waits on TD-003 (and must not be frozen early)

| Topic | TextKit 2 (Option A) implication | Web editor (Option B) implication | Resolved by |
|---|---|---|---|
| Text-level intents and granularity | Map `NSTextStorage` mutations (via `shouldChangeText`/delegate) to character-range intents per keystroke, or batch per run | Editor emits transactions (possibly multi-step); engine must accept a *transaction* intent (atomic list of steps) and a versioned two-way sync protocol over the bridge | SPK-ED-02 |
| Who holds provisional text | Marked text lives in `NSTextView`; engine sees committed text only | Marked text lives in the web editor; same rule, but bridge timing of commit events may differ (UNVERIFIED) | SPK-ED-03 |
| Keystroke path | Synchronous `MA` call into `SourceDocument` (fast path, no await) | Async bridge round trip per transaction; may need optimistic local apply with reconcile | SPK-ED-02 latency |
| Patch application cost | Update attributed string for changed blocks only; layout cost depends on custom fragments | Send patch to JS or send node-level ops; JS schema must be able to express opaque blocks and spans | SPK-ED-01/02 |
| Selection mapping | (BlockID, UTF-16 offset) to NSRange via adapter | (BlockID, offset) to DOM selection and back; JS model positions are not byte offsets | SPK-ED-02 |
| Undo ownership | Engine log + `NSUndoManager` bridge (my proposal) | Either web history disabled and all transactions routed through engine, or two histories (unacceptable per AC-DOC-005) | SPK-ED-02; decision owner TD-003 approver |
| Rich paste and drag | Paste produces `BlockSpec`s via the engine parser (never raw splice) | Same; web clipboard HTML must be sanitized before conversion | SPK-ED-01 |
| Second-model risk | Low if `NSTextContentManager` is a thin projection | High: JS document tree duplicates structure; fidelity depends on schema covering opaque blocks and spans | scorecard data-correctness criterion (disqualifying on failure) |

**Freeze rule:** items in 3.1 can be frozen as "Contract v0" after Vignesh's review. Items in 3.2 are frozen only after TD-003 selects a surface and SPK-ED-02 shows 100% locality on the 40-edit script, undo round trip byte-identical, and external-change conflict handling. The contract is then "Contract v1" and any later change needs both owners plus Vignesh.

## 4. Freeze order for parallel M1 work

**Must be frozen (Contract v0 or v1) before Aravind and Karthik work in parallel:**

| Contract | Why | Frozen when |
|---|---|---|
| C0 shared value types, C11 error taxonomy | Every module compiles against them | v0 before any production Swift; cheap |
| C18 isolation map and Swift 6 mode | Retrofitting is expensive (VG-11) | Before first production Swift |
| C2/C3 WorkspaceAccess and change events (shape, `SaveResult`, `Fingerprint`, `diskState`) | Shell opens/saves from day one | Shape v0 now; implementation of strategy details may evolve; BLOCKED-ON-TD-005 for guarantee text only |
| C1 registry and C8 state store (API) | Window restoration and workspace open | v0; storage layout detail may evolve behind it |
| C4/C5/C6 editor contract (section 3) | Central; wrong guess is the VG-10 collision | v0 after Vignesh review; text-level parts v1 after TD-003; **no M1 editor code against text-level parts before v1** |
| C12 fixture manifest format | Shared acceptance evidence | v0 now |
| C7 AppCommand | Menus, palette, tests | v0 (Aravind) |

**May evolve behind stable seams (not required for parallel M1 start):** C9/C9a (terminal arrives in M6; freeze the session state enum and byte-stream protocol only when SPK-TERM-01/02 complete), C10/C16/C17 (diagram work M3-M4), C13/C14/C15 (AI M5), emulator choice, save strategy per filesystem, index schema, intent vocabulary for tables/images beyond M1 needs, patch granularity within the agreed shape, performance tuning, `ScreenSnapshot` format.

**M1 scope assumption to confirm with Aravind:** M1 needs only C0, C1, C2, C3, C8, C11, C12, C7, C18 and read-only or block-level document operations (open, display, basic save); WYSIWYG editing begins at M2 and therefore after v1. If M1 contains text editing, the TD-003 dependency moves earlier.

## 5. Open disagreements (Aravind to fill in)

Each row: topic, Karthik's position, Aravind's position, what evidence would settle it, owner of decision.

| # | Topic | Karthik's position | Aravind's position | Evidence to settle | Decision owner |
|---|---|---|---|---|---|
| D1 | `DocumentSession` isolation: `@MainActor` facade over value core (VG-11.2) vs custom actor | MainActor facade, off-main work on snapshots | AGREE. Conditions: (a) the keystroke path is a synchronous MA call with no await; (b) snapshot creation for off-main work is cheap (copy-on-write or persistent structure, not a deep copy of the L document); (c) the patch stream is delivered on MA. | SPK-MD-04 must report snapshot-creation cost on L. | Karthik; Vignesh reviews |
| D2 | Undo ownership | Engine-owned log with `NSUndoManager` bridge | AGREE PROVISIONALLY, conditional on TD-003 as Karthik states. UI-side requirements: NSTextView built-in undo is disabled or routed so there is exactly one stack; typing coalescing rule is defined in the log (proposal: per word or 1 s pause, never across a block-kind change); Edit menu titles come from the log; one AI change set is one group. | SPK-ED-02 (40-edit undo and redo byte-exact, single stack). | TD-003 approver (human); arbitration needed only if Option B wins |
| D3 | IME / provisional text | Editor withholds until commit; engine has composition markers | AGREE for Option A. Additions: dictation and Writing Tools-style replacements also use marked or ranged provisional text (UNVERIFIED), so the marker API must be generic ("provisional input active in block X"), not IME-specific. Queued patches for the composing block must be applied after commit with selection preserved. Option B behavior is unknown and could invalidate this. | SPK-ED-03 (80 compositions, 0 lost or duplicated characters), including Tamil. | Karthik contract; Aravind verifies |
| D4 | Coordinates | Byte offsets per block; UTF-16 adapter on demand | AGREE, with requirements: the adapter is O(1) or O(log n) per call with a per-block cache; it is total and never returns an offset inside a surrogate pair or grapheme cluster (Tamil vowel signs, ZWJ emoji, combining marks); the engine rejects intents whose offsets split a cluster. Caret and deletion semantics by grapheme cluster belong to the editor, not the engine, but the engine must expose cluster boundaries or accept the editor's. | FX-MD-015 plus Tamil fixtures; property test: UTF-16 to byte to UTF-16 round trip on all boundaries. | Karthik |
| D5 | Selection representation | (BlockID, offset) pairs | AGREE for in-session state. Two additions. (1) A selection spanning blocks is a (start, end) pair and needs a defined fallback when a patch deletes the anchor block (proposal: nearest surviving neighbor, start of that block). (2) UX-03 requires selection and scroll preserved across restoration and document switching; BlockID is session-scoped, so persisted view state uses (block ordinal, offset, source-hash hint) and is best-effort on restore. The AppStateStore schema (C8) is mine. | SPK-ED-02 selection mapping on patches; SPK-SHELL-01 restoration test. | Aravind (UI state), Karthik (patch hints) |
| D6 | Terminal emulator state location | Engine-side, headless | AGREE in principle and it favors a Swift emulator core. Conditions: while a view is attached it renders by reading the emulator buffer directly, not by copying a `ScreenSnapshot` per frame (snapshot is for attach and detach only); the threading rule for reads must be in C9/C18. If TD-010 picks xterm.js, the hidden WebView per session or serialization story must be shown before acceptance. | SPK-TERM-UI-01 hide, restore, detach 10/10; flood test. | TD-010 (human); detail deferred to M6 |
| D7 | Banned-API lint for content I/O (`Data.write(.atomic)`, direct `FileManager`, `NSDocument` safe-save) | Required | AGREE. UI-side notes: the lint must cover the app target and UI tests; `NSSavePanel` and export flows route the write through C2 (save-as-copy and export are workspace writes); disposable spike code outside the product repo is exempt (SPK-SHELL-01 deliberately includes an NSDocument negative control); the lint should allow reads and writes to app-owned state locations via `StateStore` only. | SPK-ISO-01 ledger; lint rule review by Yazhini. | Karthik proposes; Vignesh and Yazhini review |
| D8 | Who owns the WebView hardening profile vs Mermaid security semantics | Aravind owns configuration code; I define data/security semantics | AGREE. One module owns all `WKWebViewConfiguration` creation (single factory, no ad hoc web views anywhere else); Karthik owns what is allowed to flow in and out (`SanitizedSVG`, message envelope schema, Mermaid config); adversarial tests are written by Yazhini or Iniya, not by the implementer. | SPK-WV-01 sentinel and canary results. | TD-006 (Architecture plus human) |
| D9 | `diskState` enum and conflict UX states | As in 3.1 item 7 | AGREE with the enum. Requests: (a) each case carries what the UI needs to offer actions (for example whether compare is possible, whether the new path is known for `movedExternally`); (b) **decision request**: when the document is clean and the file changes externally, is silent auto-reload allowed or must the user be told? AC-WORK-006 forbids silent overwrite, not silent reload, so this is product behavior I will not invent. | Nila and Kaviya decision; XCUITest on the external-write script. | Product (Kaviya, Nila); human if it changes defaults |
| D10 | M1 scope: does M1 include text editing? | Assumed no (section 4) | **OBJECT.** DELIVERY_ROADMAP M1 scope explicitly lists "Basic visual editor for paragraphs, headings, emphasis and lists", undo/redo and dirty-state; M1 exit gates include the round-trip corpus, VoiceOver and keyboard navigation. M1 therefore needs text-level contract parts. See "Aravind review" section 3. I will not resolve this by narrowing M1; that is a human decision. | Human decision, or TD-003 closed (or hold point declared) in M0. | Human product owner via Arul |
| D11 | Anything not listed above | | Additions: (1) Block-level intent vocabulary in 3.1 item 5 omits what M1 text editing needs: split block (Return), merge with previous (Backspace at block start), insert and delete text within a block, and inline format toggles over a range (strong, emphasis, code, strikethrough, link). Emphasis delimiter policy (preserve existing delimiter, default for new) must be specified for minimal diffs. (2) `EditResult` and patches should carry the originating `editID` so the editor does not re-apply a mutation it already made locally (cursor jumps, double edits). (3) C15 `ApprovalToken`: UI can mint on a user gesture, but "unforgeable by construction" in Swift is weak; Yazhini to judge. (4) C1 must be agnostic to sandbox status (security-scoped bookmarks only exist if sandboxed; TD-015). (5) C18 needs my review before first production Swift. (6) Autosave policy DR-K2 is a product decision. | Contract v0 review by Vignesh; Yazhini on (3). | Karthik, Vignesh, Yazhini |

Countersignature: Aravind CONDITIONAL (2026-12-06): signs sections 1, 2 and 3.1 as Contract v0 inputs, subject to D1 to D11 above and the "Aravind review" section; does NOT sign the section 4 M1 scope assumption (D10) or any 3.2 item.  Reviewer (Vignesh) ______  Date ______

## Aravind review

Author: Aravind. Added 2026-12-06 under M0-08a part 2. Karthik's text above is unchanged.

### 1. Check of Karthik's answers to my seven challenges (section 1)

| # | My assessment |
|---|---|
| 1 | Accepted as a design. The risk is the worst case: typing something that opens or closes a fence, or changes list or quote continuation, forces the full re-parse fallback on following blocks in a large document. That case is common enough (Markdown shortcuts in a WYSIWYG editor) that SPK-MD-04 must report it separately from the block-local case, on L. Karthik's 16 ms p95 edit-to-patch is compatible with my 33 ms p95 end-to-end typing gate (M0-03 6.4); the full-reparse path will not be. |
| 2 | Accepted as OPEN. Same position as D2. |
| 3 | Accepted with the rendering-read condition in D6. Chunk size stays unmeasured until SPK-TERM-UI-01. |
| 4 | Accepted for Option A (D3). Makes provisional input generic. |
| 5 | Accepted as OPEN; `SecretStore` correctly hides the fact. TD-015 may change how credentials are stored; UI only calls the protocol. |
| 6 | Accepted. I have not independently reproduced the `.sb-*` observation; SPK-SHELL-01 will include an independent check on the shell path. Shell will not use NSDocument, `Data.write(.atomic)` or direct content writes. Export and save-as-copy go through C2. |
| 7 | Accepted. One manifest-driven corpus including Tamil and the ED-FX entries. |

### 2. Positions summary

Agreed (with conditions stated in the table): D1, D3 (Option A), D4, D5, D6 (conditional on TD-010), D7, D8, D9 enum.
Agreed provisionally: D2 (TD-003).
Objection: D10.
Additions: D11 items 1 to 6.
New product decision request: D9(b) clean-document external change behavior.

### 3. M1 text editing versus the freeze assumption (D10)

Karthik's assumption that M1 has no text editing conflicts with `implementation/DELIVERY_ROADMAP.md`. M1 scope there includes the basic visual editor for paragraphs, headings, emphasis and lists, save, undo and redo, dirty-state indicators, and file watching; exit gates include the round-trip corpus, "save errors and external edits do not cause silent data loss", and VoiceOver and keyboard navigation. Rich formatting such as tables, images, formatting toolbar and recovery are M2.

My M0-03 section 7 slice binds a plain-text `NSTextView` to a `DocumentSession`. That slice is a **scaffold to prove the shell and the C1 to C3 and C8 path**, not an M1 editor and not evidence for AC-DOC-001 (which requires that normal editing never expose Markdown syntax). To keep the scaffold inside contract v0, it must edit only through block-level intents (replace block content from a `BlockSpec`, on commit or pause), never through keystroke-level intents. I should have stated this in M0-03; I clarify it here.

**What M1 editing needs from the contract, and therefore must be frozen (v1) before any M1 editor code:**

1. C4: snapshot, patch stream, version and `editID` semantics; composition markers (generic provisional input); UTF-16 adapter with cluster-safety (D4).
2. C5 text-level vocabulary: insert and delete text in a block, split and merge blocks, inline format toggles (strong, emphasis, code, strikethrough, link) with delimiter policy, list indent and outdent, change block kind (paragraph, heading level, list type), and the transaction granularity (per keystroke, per run, or atomic transaction list). These are currently missing or TD-003-dependent.
3. C6: undo grouping and typing coalescing rules, Edit menu titles, interaction with `NSUndoManager` (single stack), and AI change set as one group.
4. `diskState` and conflict commands (reload, keepMine, saveAsCopy, compare), with D9(b) answered.
5. Selection and patch-hint rules (D5).
6. Fixture manifest including the 40-edit script, so the contract is tested rather than argued.

**Already enough to freeze at v0 now (M1 non-editor slices can proceed in parallel):** C0, C1, C2, C3, C7, C8, C11, C12, and the 3.1 items that are experiment-independent. These cover workspace open and restore, file tree, create, rename, move, trash, save with conflict detection, change events, error states, commands and menus.

**Two ways to proceed without narrowing M1** (the choice is not mine; Arul to route to the human):
- **Resolve:** complete SPK-MD-01 to 04 and SPK-ED-01 to 03 and obtain a TD-003 decision in M0. Contract v1 freezes after. M1 editor work starts after.
- **Declare a hold point:** DELIVERY_ROADMAP M0 exit gates allow "explicit hold points are documented" for the rich editor ADR. Hold the M1 editor surface (paragraphs, headings, emphasis, lists) until TD-003 closes. Non-editor M1 slices proceed in parallel against v0. M1 as a whole cannot exit until the hold clears and the editor gates pass. This does not change M1 scope; it sequences it.

Narrowing M1 so that it contains no editing would be a scope change and is not proposed here.

### 4. Contracts needing a joint call for Arul to arbitrate

| Item | Why a joint call | Who to include |
|---|---|---|
| TD-003 resolve versus hold point, and the M1 editing sequence (D10) | Gates all editor work; human decision on scope sequencing | Arul, human, Karthik, Aravind, Kaviya |
| C6 undo ownership (D2) | Contract shape differs by editor option; neither of us should decide alone | Karthik, Aravind, Vignesh |
| Text-level intent vocabulary and transaction granularity (D11.1, section 3.2 of Karthik's draft) | Currently owned by Karthik but driven by editor needs | Karthik, Aravind |
| D9(b) clean-document auto-reload behavior | Product behavior; no agent should invent it | Nila, Kaviya, Iniya |
| C15 `ApprovalToken` | Security judgment on whether compile-time enforcement suffices | Yazhini, Karthik, Aravind |
| C18 isolation map | Cross-cutting; both modules and the UI must agree before first production Swift | Karthik, Aravind, Vignesh |
| Autosave policy DR-K2 | Product decision touching AC-DOC-010 (M2) and the shell | Kaviya, Nila, human |

### 5. Unresolved after this review

D2 (OPEN on TD-003), D3 (Option B unknown), D6 (TD-010), D10 (OBJECTION, human), D9(b), and D11 items 1 to 3, 5.
