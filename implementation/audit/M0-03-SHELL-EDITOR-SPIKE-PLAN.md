# M0-03: Native Shell and Editor Technology Spike Plan

**Author:** Aravind (Senior Swift Developer, macOS UI)
**Task:** M0-03, audit-and-plan only. No production code, no Xcode project, no spike code was created.
**Date:** 2026-12-06
**Status:** PROPOSED. Nothing here is an accepted decision or ADR.

## 0. Conventions and evidence

Finding classes: **CE** Confirmed existing requirement, **TR** Technical recommendation, **PC** Proposed product change requiring human approval, **DD** Deferred decision.

Fact marking: anything about third-party libraries (versions, licenses, maintenance, capabilities) or Apple framework behavior that I did not verify on this machine is marked **UNVERIFIED, needs primary-source check**. Apple API behavior stated from general knowledge is also marked UNVERIFIED unless a spike step is written to prove it. The spikes in this plan exist to verify it.

Verified on this machine (read-only commands run 2026-12-06):

| Item | Value |
|---|---|
| Xcode | 27.2, build 27B52 |
| Swift | 6.4.2 (swiftlang-6.4.2.1.9), target arm64-apple-macosx27.2.0 |
| macOS SDK | 27.2 |
| OS / arch | Darwin 27.2.0, arm64 |

Specs read: CLAUDE.md, architecture overview, platform strategy, ADR-001/002/004 (ADR-003 not read in full; AI-only), blueprint, technology strategy, open decisions, spike playbook, repository structure, roadmap, UX-03/04/07/19, UX_SPECIFICATION window and layout sections, design-system headings, acceptance spec (AC-WORK, AC-DOC, AC-UX, AC-NFR, AC-TERM), GitHub runner strategy and CI template. I did not read the team charter, cadence, board, or session handoff beyond the decision log tail; Arul should confirm there is nothing there that overrides this plan.

---

## 1. Findings register

| ID | Class | Finding |
|---|---|---|
| AR-01 | TR | Use SwiftUI `App` lifecycle with an `NSApplicationDelegateAdaptor` for AppKit-only hooks. Use a custom workspace window model (`WindowGroup` keyed by a workspace identity value), not `DocumentGroup`. Rationale and test in section 2.1. |
| AR-02 | TR | Run a three-way A/B/C experiment for the main split layout (SwiftUI `NavigationSplitView` + `.inspector`, `NSSplitViewController` with hosting-controller children, hybrid). Do not decide from API familiarity. Section 2.2. |
| AR-03 | TR | Define commands as a UI-neutral `AppCommand` intent set in `AppDomain`. Route through the AppKit responder chain for text-surface commands and through SwiftUI `Commands` + `FocusedValues` for workspace commands. Section 2.3. |
| AR-04 | CE | Window restoration must reopen the prior workspace safely (UX-03). Restoration payload and bookmarks are app-owned state outside the workspace (ADR-004, AC-WORK-010). |
| AR-05 | TR | The editor surface must be a **view/controller of the DocumentEngine model**, never an owner of document text. This is the single biggest risk for both editor candidates. Section 3.1. |
| AR-06 | TR | TD-003 needs three experiments, not one: SPK-ED-01 (task script + scorecard), SPK-ED-02 (source mapping and undo integration), SPK-ED-03 (IME/accessibility/performance). Section 3. |
| AR-07 | TR | Add Tamil-script fixtures to the editor corpus (complex shaping, combining vowel signs, grapheme-cluster caret movement, Tamil99/phonetic IME). The product is named IYAL and CJK/combining are already required by TD-004; Tamil is the highest-probability real-world Unicode case for this product. Whether Tamil is a *supported UI language* is a product question (AR-22), not assumed here. |
| AR-08 | TR | Terminal view must attach to a session, not own it. A headless emulator state per session (or equivalent) is needed for AC-TERM-006/007 (hide, restore, detach, reattach). This materially affects the SwiftTerm vs xterm.js comparison. Section 4. |
| AR-09 | TR | A real PTY shell that runs with the user's privileges (UX-19, AC-TERM-009, architecture section 11) is in practice incompatible with a App Sandbox-confined Mac App Store build. Recommend Developer ID + hardened runtime + notarization as the working assumption for spikes, pending TD-015/TD-016 human approval. Section 5. |
| AR-10 | PC | If the human accepts AR-09, the Mac App Store is excluded for the full-feature product, and OS-enforced workspace scoping (AC-SEC-003) is replaced by app-enforced path validation in `WorkspaceAccess`. This is a security/distribution default change and needs explicit human approval (TD-015, TD-016). |
| AR-11 | CE | Native Mac behavior is a first-class requirement; no custom imitation of standard controls (technology strategy section 3, blueprint 5.1). |
| AR-12 | TR | Local toolchain (Xcode 27.2 / macOS 27.2) is newer than the template CI runner (`macos-26`). TD-001/TD-002/TD-019 must settle SDK, deployment target and runner Xcode together, or CI will not reproduce local builds. Runner Xcode versions: UNVERIFIED, needs primary-source check against actions/runner-images. |
| AR-13 | TR | Absolute latency thresholds cannot be reliably measured on a 3-CPU/7 GB shared hosted VM. Use the personal Mac (a Mac-runner queue entry) for authoritative absolute numbers and hosted runners for relative regression and functional checks. Section 6. |
| AR-14 | TR | Repository structure doc still says `VisualDocumentation.xcodeproj` and `VisualDocumentationApp`. Product is IYAL. Bundle identifier is required before any ADR-004 path is implemented. Needs a naming/bundle-id decision (no agent invention). |
| AR-15 | TR | `GITHUB_MACOS_RUNNER_STRATEGY.md` section 10 refers to "Aravind and Tess". There is no Tess on the roster. Likely a stale name for Iniya. Flag only; I did not edit. |
| AR-16 | TR | NSDocument/`DocumentGroup` autosave, Versions and safe-save mechanisms may create transient same-directory files and system autosave locations. Must be proven not to violate ADR-004 / AC-WORK-013 before any use. Test in SPK-SHELL-01. |
| AR-17 | TR | Adopt Swift 6 language mode with strict concurrency from the first line of shell code; UI types `@MainActor`; engine contracts `Sendable`. Cheap now, expensive to retrofit. |
| AR-18 | TR | WKWebView surfaces (Mermaid render, possible editor, possible xterm.js) share one hardening profile owned by one module: no network, no file access beyond a custom scheme handler, JS-to-native bridge via a single typed message channel. Section 3.4. |
| AR-19 | TR | Menu validation and enabling must follow first responder state, so Format menu items are correct for NSTextView, WKWebView-editor, diagram canvas and terminal alike. Each surface declares the commands it handles. |
| AR-20 | DD | Detachable terminal window and multi-window tab model: design the session-attach contract now, build in M6. |
| AR-21 | DD | Layout modes (Focus/Writing/Design/AI/Workspace) are arrangements of one workspace state, not separate screens (UX spec 4). Implementation deferred to M2; the shell state model must not preclude it. |
| AR-22 | PC | Product questions I cannot resolve: Tamil as UI/localization language; Tamil-script typography defaults. Raised to Kaviya/Nila. |

---

## 2. Shell evaluation

### 2.1 App lifecycle and document model (AR-01, AR-16)

| Option | Pros | Cons / risks | Verdict |
|---|---|---|---|
| A. `DocumentGroup` with `FileDocument`/`ReferenceFileDocument` | Free open/save/revert/recents/Versions, standard file menu | One-document-per-window model, but IYAL's top-level object is a **workspace folder** with many documents (UX spec 5). A `FileDocument` holds its own text model, competing with `DocumentEngine` (violates "no competing document model"). Autosave/safe-save paths write beside the file or to system locations (AR-16). Conflict/external-change handling would be split between the framework and `WorkspaceAccess` (AC-WORK-006, TD-005). | Reject for the primary model, pending SPK-SHELL-01 evidence. |
| B. `WindowGroup(for: WorkspaceID)` + custom workspace model | Matches the workspace-as-container model. All file I/O stays behind `WorkspaceAccess`. Restoration payload is ours (app-owned storage). | We implement recents, window-per-workspace dedupe, dirty-state close prompts, and standard File menu behavior ourselves. | **Recommended working hypothesis.** |
| C. `NSDocument` subclass for the workspace folder (package/folder document) | Gets AppKit document lifecycle, close-with-unsaved prompts, recents | NSDocument folder documents are awkward; autosave behavior (AR-16) is the same risk; fighting the model for multi-file tabs. UNVERIFIED. | Test only as a negative control. |

The app is a `@main` SwiftUI `App` with `@NSApplicationDelegateAdaptor` for: `applicationShouldTerminate` (flush dirty state, terminal-session policy per AC-TERM-006), reopen/Dock behavior, Services registration, and open-URL events.

### 2.2 Split layout (AR-02)

| Option | Strength | Risk to test |
|---|---|---|
| A. `NavigationSplitView` (sidebar, content) + `.inspector` | Least code; adopts new platform behavior automatically | Control over min/max widths, hold priorities, collapse animation, autosave of widths, and toggle-sidebar responder behavior. Focus restoration between columns. UNVERIFIED on SDK 27.2. |
| B. `NSSplitViewController` with `NSSplitViewItem` (sidebar, content, inspector) hosting SwiftUI via `NSHostingController` | Precise control: `canCollapse`, `holdingPriority`, `minimumThickness`, `autosaveName`, standard `toggleSidebar(_:)` and inspector actions on the responder chain, titlebar/toolbar integration | More AppKit code; hosting boundary can cost focus/accessibility ordering and layout feedback loops. |
| C. Hybrid: SwiftUI for root + `NSViewControllerRepresentable` wrapping B | Compromise | Two state sources; double layout passes. |

Because blueprint 5.1 says "use AppKit where it provides more reliable native behavior", B is my prior, but it is a prior. SPK-SHELL-01 decides.

### 2.3 Menu and command routing (AR-03, AR-19)

Design:
1. `AppCommand` (in `AppDomain`): value-type intent enum/struct set (for example `.formatBold`, `.insertLink`, `.toggleSidebar`, `.newDocument`, `.openTerminalHere`). UI-neutral; also serves future web/Windows keyboard-intent conformance (platform strategy).
2. Text-surface commands (bold, italic, undo, copy, find) go through the **AppKit responder chain** so the system, Services, Touch Bar-like contexts, spell-check and VoiceOver actions all behave natively. Each surface implements `@objc` actions and `validateUserInterfaceItem`.
3. Workspace-level commands (new file, toggle sidebar, show terminal) go through SwiftUI `Commands` and `focusedSceneValue`/`FocusedValues` keyed to the active workspace window.
4. A single table (`CommandRegistry`) maps `AppCommand` to menu title, shortcut, enabled predicate. Nila's approved shortcut map is the only source of shortcuts (UX-19 refers to an "approved shortcut map"; I did not find it, so shortcuts are a Nila dependency).
5. Failure mode to test: Format menu enabled state when focus is in the sidebar, terminal, WKWebView, or inspector text field. AC-DOC-009, AC-UX-001, AC-UX-003.

### 2.4 State restoration (AR-04)

Restoration payload (open workspace identity, window frame, open documents, selected doc, scroll/selection, sidebar/inspector visibility, layout mode) is stored in **app-owned storage**. It references the workspace by registry ID plus security-scoped/regular bookmark held by `AppInfrastructure`, never by a marker file. Restoration of an unavailable workspace shows the "Workspace unavailable" state, not a crash. Selection and scroll preservation when switching documents (UX-03) requires a per-document view-state cache in the shell.

---

## 3. Editor surface (TD-003) (AR-05, AR-06, AR-07, AR-18)

### 3.1 The architectural constraint that decides the experiment design

`DocumentEngine` (Karthik) owns the source-aware model: original source, spans, opaque unsupported segments, minimal edits (technology strategy 4.2). Both editor candidates naturally want to own the text (`NSTextStorage` or the web editor's own document tree). If either does, we have a **second document model** and lose source preservation (AC-DOC-007/008).

So the experiment measures the *cost of the projection*:

- `DocumentEngine` publishes a snapshot/patch stream: blocks, inline runs, source spans, opaque segments, stable session-scoped block IDs.
- The editor renders a projection and emits `EditIntent`s (typed edits against block IDs and offsets, with an expected document version).
- The engine applies the edit to source ranges and returns a patch plus new version. The editor reconciles.

Hard cases the spikes must exercise: IME marked text (cannot commit mid-composition), fast typing racing a patch from the engine, undo coalescing, paste of rich content, drag of blocks.

### 3.2 Candidates

**Option A, TextKit 2 / AppKit.** `NSTextView` on `NSTextLayoutManager`/`NSTextContentStorage`, custom `NSTextLayoutFragment` or `NSTextAttachmentViewProvider` for tables, Mermaid/SVG embeds, code blocks. Known questions (all UNVERIFIED, needs primary-source check on SDK 27.2): whether legacy `NSTextTable` works or forces TextKit 1 fallback; how reliably attachment view providers support interaction and VoiceOver; performance of long documents with custom fragments; behavior of `NSTextContentManager` subclasses holding a non-attributed-string backing model.

**Option B, structured editor in WKWebView.** A web-based structured editor framework with its own schema and transaction model. Specific framework names are deliberately not chosen here; candidate list, versions, licenses and maintenance status must be gathered from primary sources (UNVERIFIED) before SPK-ED-01 starts, and any dependency requires the blueprint section 9 approval. Known questions: IME and dictation inside WKWebView contenteditable, system Services and Writing Tools behavior, spell-check/autocorrect parity, VoiceOver traversal of table/list structure, single undo stack with `NSUndoManager`, memory per WebContent process, JS bridge round-trip latency, cold start.

### 3.3 Experiments

**SPK-ED-01: Task script and scorecard (TD-003 required scenarios).** Execute the 8 mandatory scenarios from OPEN_TECHNICAL_DECISIONS section 4 identically on both candidates, scored with the playbook weighted scorecard. Detailed in section 6 table.

**SPK-ED-02: Source mapping, undo and external change.** Prove the projection design.
- Open `ED-FX-01`, perform a scripted set of 40 edits (paragraph, heading, list indent, table cell, code block, image insert). After each, assert the engine's serialized source differs from the original **only** within the edited block's span (byte-level diff). Pass: 100% of edits, zero bytes changed outside span (data-correctness P0 criterion; failure disqualifies).
- Undo/redo: 40 edits, undo all, redo all. Pass: byte-identical to original after undo-all; byte-identical to post-edit state after redo-all; one `NSUndoManager` stack (Edit menu title reflects action).
- External write while dirty (AC-WORK-006): change file on disk from a second process, observe conflict presentation. Pass: no silent overwrite, three paths offered (reload, keep mine, compare), editor state not lost.

**SPK-ED-03: IME, accessibility, performance.**
- IME: Japanese (Kotodama-style hiragana to kanji conversion), Chinese Pinyin, Korean Hangul, Tamil99 or Tamil phonetic keyboard (whichever macOS ships, verify), and emoji picker. For each: compose in paragraph, heading, list item, table cell. Pass: no lost/duplicated characters across 20 compositions each, marked text visible, candidate window anchored correctly, engine sees committed text only.
- VoiceOver on `ED-FX-01`: manual script on Mac. Pass: every block type announced with role and content, table navigates by row/column with headers, list level announced, caret movement reads by character/word/line, formatting state discoverable (AC-UX-002).
- Performance: sizes in section 6. Instruments Time Profiler + signposts.

### 3.4 Shared WKWebView hardening profile (AR-18)

Applies to Mermaid rendering (TD-006) and to Option B if it survives. Config under test: no remote loads (custom `WKURLSchemeHandler` serving pinned bundled assets only), `WKWebpagePreferences` JavaScript allowed only for app-supplied scripts, no `file://` access, navigation policy delegate denying everything except the app scheme, content-blocking rule list denying all external loads, Mermaid `securityLevel` strict, message handler accepting one typed JSON envelope validated on the Swift side. Karthik/Arul own the Mermaid security review; I own the WKWebView configuration code. Test: adversarial Mermaid and SVG inputs attempt network fetch and script execution; pass is zero outbound requests and zero script execution outside the pinned bundle, observed via a local request-logging server on the Mac and the content-rule list on CI.

---

## 4. Terminal UI embedding (TD-010, UI side) (AR-08)

### 4.1 Boundary

Karthik's `TerminalEngine` owns: PTY open/fork or `posix_spawn` with PTY setup, process lifecycle, signals, environment construction (no provider secrets, AC-TERM-011), shell discovery, session registry, resize ioctl, byte transport with backpressure. I own: view embedding, input capture, selection, copy/paste, search UI, scrollback UI, focus, accessibility, panel/detached window.

Proposed seam, a `TerminalSurface` the UI implements per candidate:
- `attach(session)`: begin rendering session output; must be able to show prior state on re-attach.
- `feed(bytes)`, `onInput(bytes)`, `onResize(cols, rows)`, `focus()`, `search(query)`, `copySelection()`, `paste(text)` with bracketed-paste awareness, `scrollback` controls.
- Engine side exposes per session: `output: AsyncSequence<Data>`, `write(Data)`, `resize(cols:rows:)`, `sendSignal`, `state`, and optionally a `screenSnapshot` if the emulator lives engine-side.

### 4.2 Options (all library facts UNVERIFIED, needs primary-source check)

| | SwiftTerm | xterm.js in WKWebView |
|---|---|---|
| Emulator location | Swift; the headless `Terminal` type is believed separable from `TerminalView`, which would let the session keep emulator state while the view is detached | JavaScript inside a WebContent process; state lives with the web view |
| Hide/detach/reattach (AC-TERM-006/007) | Plausibly natural: keep headless emulator per session, create/destroy views | Must keep the WKWebView alive hidden, or serialize/restore state (an addon exists in the ecosystem; UNVERIFIED), or replay output |
| Native feel, focus, IME, accessibility | AppKit view: first-responder and menu behavior native; accessibility quality UNVERIFIED | WKWebView focus and key handling indirection; xterm.js accessibility option quality UNVERIFIED |
| Throughput | Native; byte path in-process | Bridge cost: Swift to JS via `evaluateJavaScript` or message handlers; chunk size and base64/array encoding matter. Measure. |
| Conformance (vim, alternate screen, mouse, bracketed paste, Unicode width, true color) | Test with the fixture | Mature reputation, UNVERIFIED; test with the fixture |
| Note | `LocalProcessTerminalView` bundles its own process spawning; we should not use it if it bypasses `TerminalEngine` (the PTY manager and renderer must be separate, technology strategy 8) | Only needs a bundled, pinned JS asset served via scheme handler (AR-18) |

### 4.3 Experiment

SPK-TERM-UI-01 in section 6. The deterministic TUI fixture is Karthik's/Iniya's (no real Claude Code or OpenCode in CI). I will consume it. Coordination: Karthik provides a PTY harness that can be driven headless; I provide the two `TerminalSurface` adapters. A single PTY output recording (bytes captured once, replayed to both emulators) gives a fair comparison independent of the PTY.

---

## 5. Sandbox and distribution implications (TD-015, TD-016) (AR-09, AR-10)

All statements below about App Sandbox and Mac App Store review are from general knowledge and are **UNVERIFIED, needs primary-source check against current Apple documentation**; SPK-SBX-01 tests them.

| Concern | Sandboxed (Mac App Store or Developer ID + sandbox) | Developer ID, not sandboxed, hardened runtime, notarized |
|---|---|---|
| Workspace access | User-selected folder via `NSOpenPanel` plus security-scoped bookmarks (AC-WORK-003 "native permission model"); OS-enforced scope | Normal file access; scope is enforced only by our `WorkspaceAccess` path validation (AC-SEC-003 becomes app-enforced) |
| PTY shell | Child processes believed to inherit the sandbox. The shell would be confined and unable to reach many user files and tools. This contradicts "real shell with user's OS privileges" (UX-19, AC-TERM-009/003 with real CLIs) | Real shell, real privileges |
| External writers | Coordinated access to bookmarked scope only | Anything on disk |
| Keychain | App Sandbox keychain access | Data-protection keychain may need a keychain access group entitlement and signing identity; UNVERIFIED; Karthik to confirm for credential storage (AC-SEC-002) |
| Network (AI providers) | `com.apple.security.network.client` | Unrestricted by OS; consent is app policy (AC-SEC-004) |
| Updates | App Store | Needs an update mechanism (TD-016); no dependency chosen here |
| CI | Sandbox entitlements are not applied in unsigned test builds (`CODE_SIGNING_ALLOWED=NO` in the template) so sandbox behavior cannot be validated on the template CI (TD-021) | Same |

Working assumption for spikes: **unsandboxed, hardened runtime**, because that is the only configuration in which the specified terminal is real. This keeps the product-owner decision open: the architecture overview already warns terminal "must not be sandboxed cosmetically". Options for the human (TD-015/016): (1) Developer ID only, full terminal; (2) two builds, with a sandboxed MAS build lacking the full shell; (3) sandboxed main app plus unsandboxed helper (UNVERIFIED viability and review policy). Option 2 and 3 are product scope changes, not implementation details.

SPK-SBX-01 builds two throwaway signed targets and tests: sandboxed child `/bin/zsh -l` reaching `~/.zshrc`, `git`, `ssh-agent` socket, a file outside the bookmark; hardened-runtime unsandboxed same checks; bookmark creation/resolve/stale paths (sandbox only); WKWebView under hardened runtime without extra entitlements (expectation: none needed, UNVERIFIED); whether `NSDocument`-style safe-save leaves a file in the workspace (AR-16). This is Mac-only because signing identities and Keychain/bookmark behavior are involved (strategy section 9).

---

## 6. P0 decision spike table (items I own or co-own)

Ownership legend: **O** owner, **C** co-owner with named partner. Routing: **Mac** personal Mac (queue entry required), **GH** GitHub-hosted macOS runner, **Cloud** Linux/cloud session. Thresholds are *spike pass/fail gates for choosing between candidates*; they do **not** define product acceptance budgets. AC-NFR-002 says numeric budgets come from baseline benchmarks, so the human/Iniya must ratify any number that is later promoted to an acceptance threshold. Numbers below are my proposals.

### 6.1 Spike index

| Spike | Decision | My role | Depends on |
|---|---|---|---|
| SPK-TOOL-01 | TD-001, TD-002, TD-019 | C (Arul, Iniya, Karthik) | Human input on audience |
| SPK-SHELL-01 | Playbook spike 1 (no TD ID; feeds ADR-001 validation) | O | SPK-TOOL-01 minimal Xcode project |
| SPK-ED-01/02/03 | TD-003 (also exercises TD-004 interface) | O (TD-003); C with Karthik for TD-004 | Karthik fixture corpus and engine stub; SPK-WV-01 for Option B |
| SPK-WV-01 | TD-006 UI/security half | C (Karthik/Arul own Mermaid choice) | Pinned Mermaid version |
| SPK-TERM-UI-01 | TD-010 | C (Karthik owns PTY) | Karthik PTY harness and TUI fixture |
| SPK-SBX-01 | TD-015, informs TD-016, TD-021 | C (Karthik, security reviewer) | Developer ID or ad-hoc signing identity decision |

I did not find an ID for a Mermaid *editing surface* spike beyond TD-007 (Product/architecture); that canvas (UX-07) is a UI surface I will need, so I list it as a dependency in section 8.

### 6.2 SPK-TOOL-01 (TD-001, TD-002, TD-019)

- **Experiment:** Create a one-target throwaway Xcode project outside the repo (scratchpad or a disposable spike directory). Build it with `xcodebuild test` on (a) this Mac, (b) `macos-26` hosted runner on a throwaway branch, with deployment target candidates N, N-1 where N is the oldest macOS release the human accepts. Record SDK, Swift mode, warnings.
- **Fixture:** Empty app + one XCTest + one XCUITest launching the app and reading a window title.
- **Pass:** Identical result on Mac and runner; XCUITest launches and finds window on the runner; build time under 10 minutes on runner (template timeout is 45). **Fail:** Local-only build (SDK 27.2 not on runner image), UI test cannot attach on the runner. XCUITest on hosted runners is UNVERIFIED.
- **Artifact:** xcresult bundle + runner environment log (the template already records `sw_vers`, `xcodebuild -version`).
- **Routing:** Mac for local half, GH for runner half. Branch must not add the template as a required check (CLAUDE.md).
- **Human input needed:** audience/minimum OS (TD-001). I will not pick it.

### 6.3 SPK-SHELL-01 (native shell)

- **Experiment:** Disposable prototype, same window contents for each of AR-01 options A/B/C and AR-02 options A/B/C. Features: sidebar (list of 500 fake file rows), content area with `NSTextView`, inspector, toolbar with 4 items, menu commands via `AppCommand`, window restoration, full screen, Stage Manager/tiling resize, Dark/Light, Reduce Motion.
- **Fixture:** Synthetic folder tree of 500 files in a temp directory; `git init` in it for the cleanliness check.
- **Measurements and gates:**
  - Window open to interactive: p95 <= 300 ms on this Mac (warm).
  - Sidebar toggle animation without dropped frames in Instruments (hitches ratio < 5 ms/s, Apple hitch metric; UNVERIFIED threshold semantics, confirm).
  - Resize from compact (UX approved sizes; Nila to supply, AC-UX-006) to full screen: the document canvas never below the minimum width Nila specifies; no layout feedback loop (CPU < 30% during live resize for a static window).
  - Focus: Tab / Shift-Tab / Ctrl-F7 and a scripted focus walk visit sidebar, canvas, inspector, toolbar in the documented order, 100% repeatable over 20 trials; after closing the inspector, focus returns to the canvas (AC-UX-003).
  - VoiceOver: landmarks/regions announced for sidebar, content, inspector; manual script.
  - Restoration: kill -9 after setting state, relaunch; restored workspace, selection, scroll, sidebar state match in 20/20 trials; with the workspace folder renamed, the "unavailable" state shows with no crash.
  - Menu validation matrix: 4 focus targets x 10 commands, enabled/disabled correct in 40/40 cells.
  - **ADR-004 gate:** after all above on the git-initialized fixture, `git status --porcelain` is empty and no new files exist beneath the fixture (including `find` for dotfiles) for A/B/C, **including** the NSDocument negative control (AR-16). Any app-created file inside the workspace disqualifies that option.
- **Artifact:** Spike report per playbook; screenshots (Light, Dark, compact, full screen); Instruments traces; code kept disposable.
- **Routing:** Build + non-visual structural tests: GH. Hitches, VoiceOver, full-screen/tiling, IME-adjacent focus: Mac. Cleanliness script: GH and Mac.
- **Dependencies:** Nila's approved window sizes, shortcut map, minimum canvas width; SPK-TOOL-01 project.

### 6.4 SPK-ED-01 / 02 / 03 (TD-003)

- **Fixtures** (proposed names; Karthik owns shared corpus layout, so these need agreeing with TD-004 corpus; spike copies live outside the product repo until approved):
  - **ED-FX-01 "mixed-blocks":** H1-H6, 4-level nested ordered/unordered/task lists, GFM table 5 columns x 20 rows with alignment and inline code, fenced code in 3 languages, one indented code block, blockquote nested 2, `mermaid` fence, relative image link, SVG image link, raw HTML block, a footnote and a front-matter-like block (unsupported constructs), escapes/entities, hard breaks.
  - **ED-FX-02 "unicode":** emoji ZWJ sequences, CJK, combining marks, RTL run, **Tamil paragraph with conjuncts and vowel signs**, mixed CRLF/LF twin.
  - **ED-FX-03 "malformed":** unclosed fence, broken table, stray HTML.
  - **ED-FX-10 size ladder (generated, deterministic seed):** S 1,000 lines (~50 KB), M 10,000 lines (~500 KB), L 50,000 lines (~2.5 MB), XL 200,000 lines (~10 MB, informational only). Block-type mix matches ED-FX-01.
- **Scorecard:** playbook weights (25/20/20/15/10/10), 1-5 scores with evidence and confidence. Disqualifiers: any data-correctness or security P0 failure (SPK-ED-02 byte-diff failure, WKWebView network escape).
- **Gates (Option passes a dimension if all hold):**

| Dimension | Metric | Gate |
|---|---|---|
| Typing latency | keydown to next presented frame, p95, size M | <= 33 ms (2 frames at 60 Hz); target <= 16 ms |
| Typing latency, large | same, size L | <= 50 ms p95; no single main-thread stall > 100 ms (AC-NFR-001) |
| Open | file load to first interactive paint | S <= 300 ms, M <= 1.0 s, L <= 3.0 s |
| Background work isolation | typing p95 while a parse + 2 diagram validations run on M | no worse than 1.25x idle p95 (AC-NFR-001) |
| Scroll | fast scroll size L, dropped frames | < 5% |
| Memory | resident after open | M <= 150 MB over baseline; L <= 400 MB (WebContent process counted for B); no growth > 5% after 50 open/close cycles (AC-NFR-005) |
| Cold start of editor surface | first doc open after launch | <= 1.0 s extra for B vs A baseline |
| Source preservation | SPK-ED-02 edits | 100% pass, zero out-of-span bytes |
| Undo | SPK-ED-02 | single stack, byte-exact |
| IME | SPK-ED-03 | 0 lost/duplicated chars in 80 compositions |
| Keyboard-only | all 8 scenarios without pointer (AC-DOC-009, AC-UX-001) | 8/8 |
| VoiceOver | manual script | every block type correct, no unlabelled controls |
| Dirty external write | AC-WORK-006 | no silent overwrite |

- **Artifact:** side-by-side report, videos/screenshots, signpost traces, source diffs, scorecard, ADR draft.
- **Routing:** Option A and B functional scripts, source-diff checks, memory-cycle test: GH (XCUITest + unit). Typing latency, hitches, IME, VoiceOver, dictation/Services/Writing Tools behavior: Mac only. Absolute thresholds are decided on Mac (AR-13).
- **Dependencies:** `DocumentEngine` stub able to parse ED-FX-01, publish patches and apply edits (Karthik, contract in section 8); SPK-WV-01; framework list for Option B (needs primary-source gathering and dependency approval); Nila approval of block visuals (tables, code, embeds) so prototypes are compared against the same design.
- **Decision:** Human (TD-003).

### 6.5 SPK-WV-01 (WKWebView hardening, TD-006 UI half)

- **Experiment:** Section 3.4 configuration; adversarial inputs: Mermaid with `click` callbacks and HTML labels, `javascript:` links, `<img src=http://127.0.0.1:PORT>` injection; SVG with script, `<use href=http://...>`, `<foreignObject>`, external CSS `@import`.
- **Pass:** 0 requests reach a local sentinel HTTP server; 0 script executions outside pinned bundle (a canary global is never set); render of valid Mermaid flowchart (fixture of 10 GitHub-compatible diagrams, owned by Karthik) works offline (AC-WORK-004); render of 200-node diagram completes <= 2 s (budget illustrative; AC-NFR-003 requires baselining).
- **Routing:** sentinel/canary test GH if WKWebView runs in the hosted session (UNVERIFIED), else Mac. Content-rule and navigation-policy unit tests: GH.
- **Dependency:** pinned Mermaid version and licence check (Karthik/Arul).

### 6.6 SPK-TERM-UI-01 (TD-010, UI side)

- **Experiment:** Capture three PTY byte recordings (`vim`-like alternate screen session, 24-bit colour + Unicode width test, scripted resize sequence) from Karthik's harness. Replay the same bytes into SwiftTerm adapter and xterm.js adapter. Then, live against a genuine PTY, run the deterministic fake TUI and a zsh login shell.
- **Gates (each candidate):**

| Check | Gate |
|---|---|
| Fake TUI: render, key input, mouse, alternate screen enter/exit | Screen grid after fixture script equals the golden grid in 100% of cells (golden produced by Karthik from a reference emulator; fixture owner defines) |
| Resize 20 random sizes between 40x10 and 250x70 during TUI redraw | PTY gets exact (cols, rows) 20/20; no corrupted cells after settle in 20/20 |
| Unicode: CJK wide, emoji ZWJ, combining, Tamil | No cell misalignment vs golden; known width disagreements documented |
| Flood: `yes` limited to 50 MB, and a 50 MB file `cat` | App main thread stall <= 100 ms; keystroke echo p95 <= 50 ms during flood; Ctrl-C returns control within 500 ms; memory growth bounded by scrollback setting |
| Input: Ctrl-C/D/Z, arrows, Option-arrows, bracketed paste, copy/paste, Cmd shortcuts not swallowed (AC-TERM-015) | 100% correct per matrix |
| Hide/restore with running TUI (AC-TERM-006) | Session alive; screen restored identically after reattach 10/10 |
| Detach to window and reattach (AC-TERM-007) | Same, 10/10 |
| 4 concurrent sessions | No cross-talk across 5 minutes of scripted output |
| Accessibility | VoiceOver can read current line/selection, announces new output policy (not noisy); document limitation honestly |
| IME composition in terminal | Documented behavior |
| External writer to open doc (AC-TERM-013) | Handled by `WorkspaceAccess`; terminal side only verifies event delivery within 2 s |

- **Artifact:** per playbook plus grid diff images and trace.
- **Routing:** Replay and fake-TUI golden grid tests: GH (nightly for flood). VoiceOver, IME, perceived latency, detach window UX: Mac.
- **Dependency:** Karthik PTY harness, fixture, golden; library version/licence/maintenance gathering (UNVERIFIED).
- **Decision:** Human (TD-010).

### 6.7 SPK-SBX-01 (TD-015)

Described in section 5. **Gates:** an option is viable only if (a) the shell can run `git status`, read `~/.zshrc` and a user-chosen directory elsewhere in home, and be the user's login shell with tools on PATH (AC-TERM-001/003), and (b) workspace selection via native panel works (AC-WORK-003), and (c) app-only operations leave `git status --porcelain` empty (AC-WORK-009) and no file in workspace (AC-WORK-008). Record the chosen trust boundary in the ADR. Mac only. **Human + security approval** required.

---

## 7. First vertical slice for M0/M1 (shell)

**Slice name:** "Open folder, list files, edit one file in a placeholder editor, save through WorkspaceAccess, restore window."

**Scope in:** SwiftUI app + AppDelegate adaptor; one workspace window; sidebar file list (read-only first, then new/rename in M1 proper); content area hosting `NSTextView` bound to a `DocumentSession` from the engine (plain text projection first; **not** the final rich editor, so I do not pre-empt TD-003); toolbar (new document, toggle sidebar); menu with File/Edit/View driven by `CommandRegistry`; open via `NSOpenPanel`; recents from registry; save via `WorkspaceAccess` with external-change conflict sheet; window restoration; error presentation for unreadable folder, save failure, external conflict; Light/Dark.

**Scope out:** rich formatting, tables, Mermaid, SVG, AI, terminal, search, inspector content.

**Modules (initial, matching REPOSITORY_STRUCTURE; create only when real code needs them):**
- `Apps/macOS` (mine): app, windows, split layout, commands, view-state cache, surface hosting, error presentation.
- `AppDomain` (shared, Karthik + me): IDs, `AppCommand`, errors, value types.
- `WorkspaceAccess` (Karthik), `DocumentEngine` (Karthik), `AppInfrastructure` (Karthik; registry/bookmarks).
- `DesignSystem`: defer until Nila's tokens exist; start with native controls.

**Acceptance trace:** AC-WORK-001/002/003/006/008/009/010, AC-DOC-006 (plain-text subset), AC-UX-001/003/004. Tests: unit for `CommandRegistry`, XCUITest for open/edit/save/reopen/restore (GH), cleanliness check on fixture git repo (GH+Mac), VoiceOver pass (Mac).

**Contracts needed from Karthik (blocking):** C1 to C6 in section 8.

---

## 8. Proposed module contract list (to agree with Karthik before parallel work)

Names are proposals; Swift sketches intentionally omitted (no code in this task). All types `Sendable`; UI-facing stores `@MainActor`.

| # | Contract | Responsibility | Owner / consumer | Notes |
|---|---|---|---|---|
| C1 | `WorkspaceRegistry` | Create/list/forget workspaces, bookmark storage, relink flow, restoration lookup by `WorkspaceID` | Karthik implements; me consume | Stored in Application Support (ADR-004). Bundle id needed (AR-14). |
| C2 | `WorkspaceAccess` | Enumerate tree, read file with fingerprint, coordinated save with expected fingerprint/version, create/rename/move/delete with reference impact report, change events stream | Karthik; me | Result type distinguishes: saved, conflict(external changed), permission, diskFull, unavailable. UI never touches filesystem directly for content. |
| C3 | `WorkspaceChangeEvent` stream | External create/modify/delete/rename, with source (best-effort), debounced | Karthik; me | Needed for AC-WORK-006 and AC-TERM-013. |
| C4 | `DocumentSession` | Open document by path, expose `snapshot` (blocks, runs, spans, opaque segments, version) and patch stream; `apply(EditIntent, expectedVersion)`; dirty state; serialize | Karthik; me | The central contract. Must support IME provisional text policy (ask: engine accepts a "composition in progress" signal or editor defers). |
| C5 | `EditIntent` / `EditResult` | Typed edits (insert text, replace range, format, change block type, list indent, table ops, insert asset) with block IDs; result carries patch, new version, or rejection reason | Karthik defines, I and AI both produce | Same type later used by AI typed operations (blueprint 11.3) to avoid two edit vocabularies. Needs agreement with whoever owns AI contracts. |
| C6 | `UndoCoordinator` | Who owns undo history: proposal is engine-owned operation log exposed to a single `NSUndoManager` bridge in UI so Edit menu, AI changes and diagram edits share a stack (AC-DOC-005) | Joint | Decide before SPK-ED-02. |
| C7 | `AppCommand` + `CommandRegistry` | Intent enum, metadata, enabled predicates | Me define, Karthik review (platform-neutral) | In `AppDomain`. |
| C8 | `AppStateStore` | Window/restoration/layout preferences persisted outside workspaces | Karthik storage, me schema | Versioned and migratable (ADR-004). |
| C9 | `TerminalSession` / `TerminalEngine` seam | See 4.1 | Karthik; me | Output stream with backpressure; screen snapshot ownership question (section 9, Q3). |
| C10 | `DiagramRenderer` adapter | Render Mermaid source to image/DOM, error mapping with source ranges | Karthik/Arul; me host WKWebView | Hardening profile (3.4). |
| C11 | `ErrorPresentation` mapping | Domain errors to user-facing state taxonomy (UX states) | Nila copy, me implement, Karthik error types | Stable error codes so UI strings do not depend on messages. |
| C12 | Fixtures and goldens | Shared corpus layout and ownership | Karthik/Iniya | One corpus for TD-004 and TD-003. |

---

## 9. Cross-team challenges

**Karthik**
1. C4/C5: Will `DocumentEngine` accept edits as source-range operations with block IDs and a version check, and publish patches (not whole-doc re-renders)? If it only does parse-and-serialize-whole-doc, Option A and B both fail AC-DOC-008 and large-doc latency. Please state the engine's incremental contract and its cost on the L fixture before SPK-ED-02.
2. C6: Do you want the engine to own undo history? I lean yes (single history across user, AI and diagram edits) with a thin `NSUndoManager` bridge. Disagree early if not.
3. C9: Where does emulator state live for a detached/hidden session, in `TerminalEngine` (headless emulator) or in the view? This decides how SwiftTerm vs xterm.js is judged for AC-TERM-006/007. Also PTY output backpressure and chunk size.
4. IME: can the engine tolerate "provisional" text during composition without bumping the version, or must the editor withhold it?
5. TD-015: Keychain without sandbox (access group, provisioning requirements) for provider credentials. Please verify against primary sources.
6. Save path: does your coordinated save leave any transient same-directory file, and for how long (AC-WORK-013)? I need to prove the shell adds none (AR-16).
7. Fixture corpus layout: can the TD-004 corpus include Tamil and the ED-FX files so there is one corpus?

**Nila**
1. Approved window sizes (compact, standard, large) and minimum canvas width for AC-UX-006 and SPK-SHELL-01 gates. Not found in what I read.
2. The "approved shortcut map" referenced in UX-19: where is it? Menu structure depends on it.
3. Visual and interaction design for tables, code blocks, Mermaid/SVG embeds and unsupported-source fallback so both editor candidates are built to one design.
4. Formatting UI: toolbar vs contextual vs menu-only; is the slash menu mandatory for M1/M2? It affects whether Option B's usual slash-menu frameworks are an advantage.
5. Terminal accessibility expectation (what VoiceOver should announce), and the policy for terminal panel sizing/min height.
6. Tamil typography and localization (AR-22): ask Kaviya for scope.

**Arul**
1. TD-001: need the audience/minimum OS from the human before SPK-TOOL-01; AR-12 shows local SDK is ahead of `macos-26`.
2. Routing: please open Mac runner queue entries for SPK-SHELL-01 (hitches, VoiceOver), SPK-ED-03, SPK-TERM-UI-01, SPK-SBX-01 when they start; I will write the exact steps then (not now, per "do not ask pre-emptively").
3. Human approval items to schedule: TD-003, TD-010, TD-015/TD-016 (AR-10), any Option B framework dependency.

**Vignesh / Yazhini**
1. Please review AR-09/AR-10 and section 5 for security gaps, especially the unsandboxed assumption and the WKWebView profile.

**Iniya**
1. Can hosted macOS runners host XCUITest for this app (needs a GUI session)? SPK-TOOL-01 will test; please define how screenshot/accessibility evidence from the Mac is attached to acceptance records.
2. Ratification path for any spike threshold that becomes an acceptance budget (AC-NFR-002 says budgets come from baselines).

**Kaviya**
1. AR-22 Tamil scope; AR-14 naming/bundle id; AR-15 stale "Tess" reference.

---

## 10. Open questions summary (decision requests, not answered here)

Q1 Minimum macOS version and audience (TD-001, human). Q2 Mac App Store vs Developer ID, sandbox vs real shell (TD-015/016, human). Q3 Emulator-state ownership (Karthik/me). Q4 Undo ownership (Karthik/me). Q5 Option B framework shortlist and dependency approval. Q6 Bundle identifier and repo/project naming. Q7 Tamil scope.

## 11. Suggested sequence

1. SPK-TOOL-01 (unblocks everything).
2. SPK-SHELL-01 and agree C1-C8 with Karthik in parallel.
3. SPK-WV-01 (small, gates Option B and Mermaid).
4. SPK-ED-01/02/03 once the engine stub exists.
5. SPK-TERM-UI-01 once PTY harness exists.
6. SPK-SBX-01 before any signing/distribution commitments; earlier if the human wants to decide TD-015 sooner, since it can invalidate the terminal plan.

No files other than this report were created or modified. No commits made.
