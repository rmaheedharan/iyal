Runtime model: claude-opus-5-5

# M0-05 Independent Architecture & Correctness Review — Vignesh

**Task:** M0-05 (TEAM_BOARD.md:35) · **Reviewer:** Vignesh (architecture/correctness, read-only) · **Date:** 2026-12-06
**Scope:** the documented architecture, ADRs, implementation plan, quality gate/CI design, execution model and team operating model. There is no source code yet.
**Commit inspected:** `6a7e07a` on `main`. The working tree has uncommitted `model:` frontmatter additions in `.claude/agents/*.md`. These do not affect this review.
**Verdict:** **CHANGES REQUIRED.** The plan's direction is sound: modular monolith, a source-aware layer kept separate from the parser, ADR-004 isolation, CI treated as the enforcement authority. Several defects still need fixing before M0 implementation starts:
- The quality gate cannot work as written under the cloud-first model, and it can be bypassed.
- The source-preservation contract is too thin to prove byte preservation.
- There is no concurrency architecture.
- Several authority and ownership gaps mean some of the gate's own requirements cannot be enforced.

Severity scale: **Blocker** (stops the named phase), **P1** (must be fixed before the phase exits), **P2** (fix during the milestone), **Recommendation**.
Classification codes: **CER** = Confirmed existing requirement · **TR** = Technical recommendation · **PCH** = Proposed product change requiring human approval · **DD** = Deferred decision.

---

## 1. Summary table

| ID | Title | Severity | Blocks | Class |
|---|---|---|---|---|
| VG-01 | Commit gate content cannot run in cloud-first environment; hook will either always fail or silently degrade | Blocker | **M0 start** (M0-09 design) | PCH |
| VG-02 | Gate, hooks, CI workflow and acceptance specs can be modified in the same PR they gate; "unapproved spec change" has no approval mechanism | Blocker | M1 | TR + PCH |
| VG-03 | Branch protection / required review not achievable as specified (private repo plan; single GitHub identity; admin bypass) | Blocker | **M0 exit** | PCH |
| VG-04 | CI template fails open and does not run the canonical gate | P1 | M0 exit | CER + TR |
| VG-05 | Test naming convention is not discoverable by XCTest; no executed-vs-expected inventory, so a test can silently never run | P1 | M0 exit | TR |
| VG-06 | Gate 0 cannot be implemented: PRD has no stable requirement IDs; specification baseline version is ambiguous | Blocker | **M0 start** (M0-09) | PCH |
| VG-07 | Bootstrap paradox: the gate cannot gate its own introduction | P1 | M0 | PCH |
| VG-08 | Source-preservation contract lacks byte/encoding/offset model; String-based tests would give false passes | Blocker | **M0 TD-004 spike design** | CER + TR |
| VG-09 | Localized re-serialization can change neighbouring block semantics; no re-parse invariant | P1 | M1 | CER + TR |
| VG-10 | Editor surface (TD-003) decides document-model ownership; Aravind/Karthik contracts cannot be frozen separately | Blocker | M1 parallel work | TR |
| VG-11 | No concurrency/isolation architecture (Swift 6, MainActor, file presenters, PTY, AI streaming, save) | P1 | Before first production Swift | TR |
| VG-12 | Save/replace and file-identity correctness gaps (symlinks, metadata, case/normalization, non-coordinating writers, echo suppression) | P1 | M1 | CER + TR |
| VG-13 | No error-handling/recovery contracts; multi-file operations cannot be atomic | P1 | M1 | TR |
| VG-14 | Autosave policy and document-architecture (NSDocument vs custom) undecided | P1 | M1 | PCH + DD |
| VG-15 | Sandbox/distribution (TD-015) and bundle identifier must precede Xcode project creation; roadmap omits P0 ADRs | Blocker | **M0 Xcode project (E1-02)** | PCH |
| VG-16 | Xcode/SwiftPM layout invites pbxproj collisions and version skew; portable targets not required to build on Linux | P1 | M0 bootstrap | TR |
| VG-17 | Module-boundary gaps: change-set home, Mermaid-fence composition, renderer adapters, Git/Search/Export homes | P2 | M1 contracts | TR |
| VG-18 | Mermaid: "GitHub compatibility" not deterministically testable; no stable AST; layout metadata not portable | P2 | M3 (spike in M0) | TR + DD |
| VG-19 | Terminal dependency/PTY risks | P2 | M6 (spike in M0) | TR |
| VG-20 | Git CLI adapter writes `.git/index` and races with user's terminal Git; CLT shim | P2 | M7 | TR |
| VG-21 | Roadmap requires AC-WORK-008…015 at M1 though several cover M5/M6 features; M1 depends on a possible TD-003 hold point | P1 | M1 exit | PCH / DD |
| VG-22 | Contradictory approval checkpoints between kickoff prompt and team-start prompt | Blocker | **M0 start** | PCH |
| VG-23 | Internal inconsistencies (versions, product name, repo layout, Mac routing, "Tess") | P2 | M0 | TR |
| VG-24 | Owners and approvers not mapped to roster (gate paths, pbxproj, ADR authorship, "Architecture" approval) | P1 | M0 | TR |
| VG-25 | Independence conflicts in the M0 board (Iniya verifies her own gate; Arul implements CI) | P1 | M0 exit | CER |
| VG-26 | Tool permissions do not enforce stated duties/prohibitions; hooks not installed on fresh clones | P2 | M0 | TR + PCH |
| VG-27 | Impact analysis trusts the author; commit gate requires post-commit review evidence | P2 | M0 | TR |
| VG-28 | Cross-platform conformance fixtures must be language-neutral | Recommendation | — | TR |
| VG-29 | Concurrency/runtime sanitizer gates | Recommendation | — | TR |

**Blocks M0 start (fix before M0-09 onward is implemented):** VG-01, VG-06, VG-08 (spike design only), VG-15 (before the Xcode project is created), VG-22.
**Blocks M0 exit:** VG-03, VG-04, VG-05, VG-07, VG-24, VG-25, plus the M0-start items.
**Blocks M1:** VG-02, VG-09, VG-10, VG-11, VG-12, VG-13, VG-14, VG-16, VG-21.

---

## 2. Findings

### VG-01: Commit gate cannot run under cloud-first execution (Blocker, M0 start, PCH)

**Evidence**
- The commit gate must run build, static analysis, unit tests, impacted acceptance tests and round-trip tests: QUALITY_GATE_PIPELINE.md:12-30, QUALITY_ENGINEERING_PLAN.md:54-65, ACCEPTANCE_GOVERNANCE.md:60-70.
- The hook must fail closed on a missing runner (QUALITY_GATE_PIPELINE.md:42-43).
- Most commits happen in cloud Linux sessions (CLAUDE.md:58-60). Those sessions "must not be assumed to support `xcodebuild`, AppKit, SwiftUI runtime…" (CLOUD_FIRST_EXECUTION_MODEL.md:22).
- Native build and test run only on GitHub-hosted runners, which are triggered by push, i.e. after the commit (GITHUB_MACOS_RUNNER_STRATEGY.md:111-113).

**Impact:** For any Xcode or AppKit target, a cloud `git commit` has two outcomes:
- (a) it always fails, which blocks all cloud development; or
- (b) the gate quietly skips the unavailable steps, which is the fail-open behaviour the policy forbids.

In practice agents will drift to (b) or batch huge commits. CLAUDE.md:26 ("No commit without the canonical quality gate") is unsatisfiable as written.

**Required correction:**
- Define environment-aware gate profiles in QUALITY_GATE_DESIGN.md:
  - `commit@cloud`: spec/traceability, formatting/lint, and Linux-buildable unit tests (see VG-16).
  - `commit@mac` and `pr@ci`: full build, unit, impacted and UI acceptance.
- Checks that cannot run in the current environment are reported as `DEFERRED_TO_CI`. They are never reported as PASS or SKIP.
- The CI required check is the authority, and merge is blocked until every deferred check passes on the exact head SHA.
- Because this changes what "commit gate passes" means in CLAUDE.md, the commit policy and the acceptance governance, it needs **human product-owner approval**. The team cannot interpret its way around it.

### VG-02: The gate can be neutered by the change it gates (Blocker for M1, TR + PCH)

**Evidence**
- COMMIT_POLICY.md:35-40 forbids agents from "modify[ing] the gate to make their own change pass", but nothing enforces this.
- The gate, hook and workflow live in the same repository the agents edit (REPOSITORY_STRUCTURE.md:47-55).
- `pull_request` workflows execute the PR head's version of the workflow file and scripts.
- QUALITY_GATE_PIPELINE.md:9,48 requires detecting "unapproved spec changes", but no approval artifact is defined anywhere. A file-based approval record (for example a DECISION_LOG row) can be written by the same agent that changed the spec.
- No CODEOWNERS file is proposed.

**Impact:** One PR can weaken `scripts/quality-gate`, the mapping file, `.github/workflows/*` or `acceptance/*.md` and still pass its own checks. ENG-BOOT-010 and ENG-TEAM-005 cannot be proven.

**Required correction:**
- Add `CODEOWNERS` assigning the human product owner to `acceptance/`, `product/`, `architecture/adrs/`, the traceability catalog, `scripts/quality-gate*`, `.githooks/`, `.github/` and `.claude/`.
- Add a branch rule requiring code-owner review.
- "Approval" must mean a human GitHub review on the PR, not a file in the repository.
- The gate's spec-change check then verifies that a protected path changed **and** that the required code-owner review exists (server side).
- The CODEOWNERS/ruleset configuration itself needs human approval.

### VG-03: Required branch protection and reviews are not achievable as specified (Blocker for M0 exit, PCH)

**Evidence**
- CLOUD_SESSION_START.md:5 mandates a private repository.
- GITHUB_MACOS_RUNNER_STRATEGY.md:79-89 requires protected `main`, required PR review, code-owner approval and no admin bypass.
- ENG-BOOT-005 and ENG-GHA-004 require evidence of branch protection.
- Agent "reviews" (TEAM_CHARTER.md:77) are messages, not GitHub reviews. All agents push under the user's identity or the Claude GitHub App.

**Problems**
1. To my knowledge, protected branches and rulesets on **private** repositories require a paid GitHub plan (Pro or Team and above). Verify against current GitHub documentation when deciding.
2. GitHub does not let a PR author approve their own PR. With one identity, "require PR review" can only be satisfied by the human, or it cannot be satisfied at all.
3. With "no admin bypass", the sole human owner also cannot merge without another reviewer.
4. Whoever holds the token that configures protection can also remove it. Agents must not hold an admin-scoped token.

**Required correction:** Human decision on:
- the plan, or making the repository public;
- the review model. Recommended:
  - The human is the required GitHub reviewer.
  - Vignesh, Yazhini and Iniya verdicts are posted as PR comments, or as a non-bypassable status check produced by a workflow that reads a structured review file the agents cannot edit after a protected label is applied (design TBD).
- Branch-protection configuration is performed and audited by the human.

### VG-04: The CI template fails open and is not the canonical gate (P1, M0 exit, CER + TR)

Evidence is from execution/github-actions/MACOS_CI_WORKFLOW_TEMPLATE.yml:

| Line(s) | Defect | Requirement violated |
|---|---|---|
| 76-88 | Runs only `xcodebuild test`. No `./scripts/quality-gate pr`, no spec/traceability check, no skip inventory, no workspace-cleanliness check | QUALITY_GATE_PIPELINE.md:50; TECHNOLOGY_STRATEGY.md:42 ("same canonical gate locally and in CI"); GITHUB_MACOS_RUNNER_STRATEGY.md:49 |
| 81-88 | `xcodebuild test` exits 0 when tests are skipped (`XCTSkip`, `.disabled`) or when the scheme's test plan contains zero tests | QUALITY_GATE_PIPELINE.md:45; ENG-BOOT-006 |
| 98 | `if-no-files-found: warn`: missing result bundle does not fail | ENG-GHA-003 |
| 33, 44-52 | No Xcode version pin or `xcode-select`; only prints the version | GITHUB_MACOS_RUNNER_STRATEGY.md:39; ENG-GHA-006 |
| 42, 92 | `@v4` tags, not SHA-pinned (acknowledged in header, still required) | GITHUB_MACOS_RUNNER_STRATEGY.md:75 |
| 37-38 | Project/scheme come from repo `vars`, which are unversioned and editable outside PR review. A variable change silently changes what is tested | Reproducibility |
| 26-28 | `cancel-in-progress: true` also applies to `push` on `main`. A rapid second merge cancels validation of the first `main` commit | ENG-GHA-007 intent |
| 41-42 | On `pull_request`, checkout uses the synthetic merge commit `refs/pull/N/merge`. Neither `github.sha` nor `pull_request.head.sha` is recorded | ENG-GHA-002; "exact commit" claims at GITHUB_MACOS_RUNNER_STRATEGY.md:119 |
| 87 | `CODE_SIGNING_ALLOWED=NO` is likely incompatible with XCUITest runner launch and with Keychain/entitlement-dependent tests on macOS. Needs verification on the runner; ad-hoc signing (`CODE_SIGN_IDENTITY=-`) is the usual alternative | M0 exit "app builds and launches"; AC-WORK-010, AC-AI-002 automation |
| — | No `merge_group` trigger. If a merge queue is enabled later, the required check never reports | Required-check wiring |
| — | No screenshot or quality-report upload, although the commit/PR gate requires them | QUALITY_GATE_PIPELINE.md:71-79; QUALITY_ENGINEERING_PLAN.md:65 |

**Required correction:**
- CI must invoke the canonical `./scripts/quality-gate pr`.
- Parse the xcresult (`xcrun xcresulttool`) and fail on any skipped mandatory test or zero executed tests.
- Set `if-no-files-found: error`.
- Pin Xcode and the action SHAs.
- Hard-code project/scheme in the versioned workflow.
- Set `cancel-in-progress: ${{ github.event_name == 'pull_request' }}`.
- Log both SHAs.
- Validate a signing mode that supports UI tests.
- Upload the quality report and screenshots.

### VG-05: Tests can silently never run (P1, M0 exit, TR)

**Evidence:**
- TEST_MAPPING_AND_COVERAGE.md:44-47 gives example names such as `AC_DOC_006_save_reopen_preserves_semantics`. XCTest discovers only methods prefixed `test`, so these as written would never execute.
- The mapping schema (`requirement_id -> acceptance_id -> test_id -> test_path -> gate_profile`, :49-50) has no format and no rule for matching to *executed* identifiers.

**Impact:** A mapped test that is mis-named, excluded from the test plan, or in a target not in the scheme counts as "mapped" but never runs.

**Required correction:**
- Define the mapping schema in M0-09 using runner-native identifiers: `Target/Suite/testMethod` or Swift Testing `@Test` IDs/tags.
- The gate compares the **expected** inventory (from the mapping, filtered by profile) against the **executed** inventory (from xcresult/JUnit).
- Missing, skipped or zero-executed tests fail the gate.
- Standardize the convention, e.g. `test_AC_DOC_006_…` for XCTest, or Swift Testing `@Test("AC-DOC-006 …", .tags(.ac_DOC_006))`.

### VG-06: Gate 0 has no stable requirement IDs and no baseline (Blocker, M0 start, PCH)

**Evidence:**
- ACCEPTANCE_GOVERNANCE.md:26-41 requires `FR-/NFR-/UX-/SEC-/COMP-/REL-` IDs and AC→requirement mapping.
- PRODUCT_REQUIREMENTS.md:62-70 (and the rest of the PRD) uses unnumbered "P0:" bullets.
- qa/TRACEABILITY_MATRIX.md:5-14 maps to areas ("FR workspace", "NFR integrity"), not IDs.
- QUALITY_GATE_PIPELINE.md:6-7 requires validating that "all normative requirements map to acceptance criteria".
- The specification baseline is stated as six different versions (see VG-23), so "unapproved spec change" has no reference point.

**Impact:** The traceability validator (E0-04, ENG-BOOT-003) cannot be built to spec. Adding IDs edits approved requirements.

**Required correction:**
- Raise an editorial change request: assign stable IDs without changing wording, plus map each AC to its requirement IDs.
- The human approves and pins the baseline as a Git tag or commit SHA. The gate diffs protected specification paths against that pinned reference.
- Iniya and Kaviya likely own the ID work. The architectural point is that M0-09 is blocked until this is done.

### VG-07: Bootstrap paradox (P1, M0, PCH)

The gate's own first commits, and the two existing commits (`962e57d`, `6a7e07a`), cannot pass a gate that does not exist yet. ACCEPTANCE_GOVERNANCE.md:72 permits a bypass only with human approval, a recorded reason and a remediation issue.

**Required correction:**
- Get a human-approved, recorded bootstrap exception scoped to the specific M0-09/M0-10 commits.
- Then run the gate retroactively on the resulting head and attach the report.
- Without this, the team will either violate CLAUDE.md:26 silently or deadlock.

### VG-08: Source preservation lacks a byte-level contract (Blocker for TD-004 spike design, CER + TR)

**Evidence:**
- ADR-002 (lines 9-27) and TECHNOLOGY_STRATEGY.md:72-97 say "preserve source spans/trivia" and "byte-identical no-op", with "a clearly defined encoding model" (:79).
- No such model is specified anywhere.

**Correctness hazards the spike must close:**
1. **Encoding policy.**
   - Behaviour is undefined for UTF-8 with BOM, invalid UTF-8, UTF-16/Latin-1 `.md` files, NUL bytes and a missing trailing newline.
   - `String(decoding:as:)` replaces invalid sequences with U+FFFD, which is lossy.
   - cmark also replaces NUL with U+FFFD.
   - Preservation must work on `Data`/`[UInt8]`. Unsupported encodings open read-only or require explicit conversion, which is a user-visible, human-approved policy.
2. **False-positive tests.** Swift `String ==` uses canonical equivalence: `"é" == "e\u{301}"` is `true`. A round-trip test that compares Strings would pass even if NFC/NFD normalization changed the bytes. Every preservation assertion must compare bytes, and the corpus must include NFC and NFD variants.
3. **Three coordinate systems.**
   - swift-markdown/cmark source locations are line/column with columns in UTF-8 bytes. Verify against the pinned version.
   - Swift uses `String.Index`.
   - TextKit/`NSString` uses UTF-16 offsets.
   - With CRLF, line/column to byte-offset mapping is easy to get wrong. One module (DocumentEngine) must own a single canonical byte-offset span type and the conversions to the other systems, with property tests.
4. **What the AST omits.**
   - cmark does not represent link reference definitions as nodes. They are consumed during parsing.
   - Inter-block whitespace, and some extension (table/inline) positions, are absent or imprecise.
   - The representation must therefore be a gap-free partition of the original bytes into spans (parsed blocks plus opaque "trivia/gap" segments). It must not be a tree serialized back from the AST.
   - Add an invariant test: concatenating all segments reproduces the original bytes exactly, for every fixture.

**Required correction:** Add items 1-4 to the TD-004 spike's success criteria and ADR-002's requirements before the spike starts.

### VG-09: Localized edits can change neighbour semantics (P1, M1, CER AC-DOC-007/008 + TR)

Re-serializing one block in isolation can change how adjacent unchanged bytes parse. Examples:
- lazy paragraph continuation;
- list tightness (loose/tight depends on blank lines between items);
- setext heading underlines (`===`/`---`) created by an edit;
- HTML block extents that swallow following lines;
- reference definitions used elsewhere;
- user-typed `*`, `#`, `1.`, `|` or `` ` `` at line start becoming syntax.

**Required correction:**
- DocumentEngine enforces a post-edit invariant: re-parse, at minimum, the region bounded by stable block boundaries, and in the spike the whole document. Every unchanged block must keep identical bytes **and** an equivalent parse.
- If not, the edit is rejected, or re-escaped and retried.
- Add a context-sensitive escaping serializer for typed text.
- Add property-based tests (random edits over the fixture corpus) that assert the invariant.

### VG-10: TD-003 decides who owns the document model (Blocker for M1 parallel work, TR)

**Evidence:**
- TD-003 compares TextKit 2 with a structured WKWebView editor (TECHNOLOGY_STRATEGY.md:99-109).
- Aravind's definition forbids "a competing document model inside UI code".
- AGENT_OPERATING_MODEL.md:20 makes Karthik the sole owner of serialization contracts.
- A structured web editor (ProseMirror-class) necessarily keeps its own document model in JS. That requires a bidirectional, versioned sync protocol across the bridge.
- The TextKit path instead requires mapping `NSTextStorage` mutations to typed operations.
- These lead to materially different `DocumentEngine` operation, selection and undo contracts (E2-01, E3-05, E3-07).

**Impact:** If Aravind runs TD-003 and Karthik runs TD-004 independently (TEAM_BOARD M0-03/M0-04/M0-11), the contracts collide after both have built on incompatible assumptions. This is exactly the "unsafe parallel" case at AGENT_OPERATING_MODEL.md:44-48.

**Required correction:**
- Make TD-003 and TD-004 a joint spike that produces one artifact: an Editor↔DocumentEngine contract covering operation types, selection/range mapping (see VG-08), document version numbers, undo ownership and external-reload semantics.
- Karthik owns the contract and Aravind consumes it. Vignesh reviews it before it is frozen.
- Neither side writes production code against the boundary until the contract is accepted.

### VG-11: No concurrency architecture (P1, before first production Swift, TR)

**Evidence:** No spec mentions Swift 6, strict concurrency, actors, `Sendable` or isolation. Grep finds only the general "never block the main UI thread" at ARCHITECTURE_OVERVIEW.md:147. TD-002 says only "concurrency checks" (TECHNOLOGY_STRATEGY.md:24).

**Required isolation decisions, as an ADR or part of the E2-01 contract:**
1. **Language mode.** Swift 6 language mode with complete strict concurrency and warnings-as-errors for all targets from project creation. Retrofitting later is expensive.
2. **Document session.**
   - Editable state is `@MainActor`, because TextKit, `NSUndoManager` and the UI are main-bound.
   - Background parse, serialize and index work operates on immutable `Sendable` snapshots tagged with a monotonically increasing document version.
   - Results apply only if the version still matches. Stale results are discarded, never merged.
3. **Save.**
   - Snapshot version N, serialize off-main, write, then record `savedVersion = N`.
   - The document stays dirty if `currentVersion > N`.
   - Never mark the document "clean" based on save completion alone.
4. **File coordination.**
   - `NSFileCoordinator` coordinate calls block. They must not run on the MainActor or on the Swift cooperative pool; use a dedicated serial queue or thread.
   - Pass the app's own presenter to the coordinator so it does not receive its own callbacks.
   - Known deadlock: a coordinated write issued from main blocks main while a presenter callback synchronously hops to main.
   - `NSFilePresenter` callbacks arrive on `presentedItemOperationQueue`. Treat them as `nonisolated`, hop explicitly, and always call completion handlers (`savePresentedItemChanges`, `relinquishPresentedItem(toWriter:)`) on every path, including errors and cancellation.
5. **PTY.**
   - Blocking `read()` on the master fd must not run on the cooperative pool, where it starves the pool. Use a `DispatchSource` or a dedicated thread.
   - Coalesce or throttle output delivery to the MainActor to handle high-volume output (AC-TERM-003/015).
   - Spawn in a multithreaded process using `posix_spawn` or `forkpty` with only async-signal-safe calls between fork and exec.
   - Mark all app fds close-on-exec.
   - Reap children deterministically.
6. **AI streaming.**
   - One structured `Task` per request, with cancellation propagated to `URLSession`.
   - Partial streams are never applied.
   - Re-check the precondition (expected source version/hash, TECHNOLOGY_STRATEGY.md:190) **atomically with apply** on the document's owning actor, to avoid a time-of-check/time-of-use (TOCTOU) gap between validation and apply.
   - Cancellation surfaces as `CancellationError`, not as a user-visible failure.

### VG-12: Save, replace and file-identity correctness gaps (P1, M1, CER AC-WORK-006/013, AC-TERM-013 + TR)

**Evidence:** ADR-004:58-65 and TECHNOLOGY_STRATEGY.md:154-158 cover atomicity and external-change detection. The following are not addressed:
- **Symlinks.** Atomic rename-replace over a symlinked document replaces the link with a regular file, which corrupts a repository that tracks symlinks. ADR-004:106 requires "a defined policy", but none exists.
- **Metadata.** Rename-replace can drop or change POSIX mode (Git will report mode changes), ACLs, xattrs/Finder tags, ownership and hard links. It also changes the inode, which breaks other tools' watchers.
- **Identity.** Path-string identity is wrong on case-insensitive, normalization-insensitive APFS (`Readme.md` / `README.md`; NFC/NFD names). Two in-memory document sessions can then exist for one file. Use file resource identifiers plus canonical URLs, and allow a single session per file identity.
- **Non-coordinating writers.** Terminal tools (`vim`, `git`, `mv`, AI CLIs) do not participate in `NSFileCoordinator`. "Detect before replace" therefore always has a TOCTOU window. The contract must state the actual guarantee: minimized window, post-write verification, and conflict surfacing. Do not claim prevention.
- **Echo suppression.** The app's own writes trigger its own watchers. Suppress by fingerprint/version, not by time window.
- **Renames by non-coordinating processes** arrive as delete+create. Track by file ID.

**Required correction:** E2-01 (WorkspaceAccess contract) must specify each of these policies with tests. The symlink policy is a user-visible behaviour and needs human sign-off.

### VG-13: Error-handling and recovery contracts are missing (P1, M1, TR)

Only "clear error mapping" is mentioned (TECHNOLOGY_STRATEGY.md:156). Missing:
- a typed error taxonomy per boundary, in AppDomain;
- the cancellation-vs-failure distinction;
- the rule that **a save failure keeps the document dirty, retains in-memory content and writes a recovery snapshot to Application Support**;
- registry or index corruption behaviour (rebuild; never delete source);
- migration-failure behaviour.

**Multi-file atomicity:**
- AC-WORK-007 (rename/move with reference updates) and AI multi-file change sets (AC-AI-009/010) touch multiple files. These operations cannot be atomic on POSIX filesystems.
- They need an operation journal in Application Support (not the workspace, per ADR-004), compensating rollback, launch-time recovery and partial-failure UX.

**Required correction:** Add an error and recovery section to the E2-01 contract and ADR-002, and add multi-file journal recovery to the TD-005 spike scenarios.

### VG-14: Autosave policy and document architecture are undecided (P1, M1, PCH + DD)

**Evidence:**
- PRODUCT_REQUIREMENTS.md:66 makes "Autosave with visible save state and crash recovery" P0.
- AC-DOC-010 refers to "the documented autosave policy", which does not exist.
- Autosave-in-place (writes to the user's file every few seconds) and autosave-elsewhere (recovery snapshot in Application Support; explicit save writes the file) differ materially in:
  - Git noise;
  - conflicts with terminal writers;
  - the recovery design.
- Separately, the choice of `NSDocument`/`DocumentGroup` versus a custom workspace-document controller is not in the TD register. `NSDocument` provides coordination, autosave and versions, but fits a folder-workspace-with-tabs model poorly.

**Required correction:**
- Human decision on the autosave behaviour.
- Add a TD entry for the document architecture, decided in the TD-003/TD-005 spikes.

### VG-15: Sandbox/distribution and bundle ID must come first; the roadmap omits P0 ADRs (Blocker for Xcode project creation, PCH)

**Evidence:**
- **TD-015 (sandbox).** TD-015 is P0 (OPEN_TECHNICAL_DECISIONS.md:34, :64-67). A general-purpose PTY terminal running the user's shell and tools is essentially incompatible with App Sandbox, because child processes inherit the sandbox. This decision determines:
  - the Application Support path (container vs `~/Library`; ADR-004:22);
  - whether security-scoped bookmarks are needed;
  - Keychain access configuration;
  - entitlements.
  These are inputs to E1-02 (Xcode project), E1-06 and E2-01.
- **Bundle ID.** ADR-004:30 requires the real bundle identifier before implementation. It is not in the TD register. Changing it later means migrating Application Support, Caches, Keychain items and TCC grants.
- **Roadmap omissions.** DELIVERY_ROADMAP.md:41 lists the M0-exit ADRs as OS/toolchain, editor, Markdown, terminal, Mermaid and SVG. It omits P0 items TD-005 (save), TD-013 (AI), TD-015 (sandbox) and TD-019 (runner/Xcode), even though they are P0 in OPEN_TECHNICAL_DECISIONS.md:18-37 and :77.

**Required correction:**
- Add TD-022 (bundle identifier and Developer Team).
- Decide TD-001, TD-002, TD-015 and TD-022 (all human) before E1-02.
- Align the roadmap's M0 exit list with every P0 TD, or record explicit hold points for each.

### VG-16: Build layout and portable-test gaps (P1, M0 bootstrap, TR)

**Evidence:** REPOSITORY_STRUCTURE.md:26-40 proposes one `.xcodeproj` plus eight independent local packages.

**Risks:**
- multiple `Package.resolved` files and version skew between packages;
- `project.pbxproj` as a merge-conflict hotspot with no owner in TEAM_CHARTER.md:110-118, since both Aravind (app target) and Karthik (packages) will edit it;
- dependency direction enforced only by convention.

**Cloud-first gap:** Under cloud-first, agents can run real tests only if the portable targets compile on Linux. No document requires this. Linux Foundation lacks `NSFileCoordinator` and AppKit, so those must sit in macOS-only targets.

**Required correction:**
- Use one local SwiftPM package with multiple targets. The target dependency graph enforces REPOSITORY_STRUCTURE.md:96-113.
- Keep the app target thin.
- Use Xcode synchronized folder groups to minimise pbxproj churn.
- Commit `Package.resolved`.
- Make Aravind the single owner of the pbxproj.
- Make "AppDomain, DocumentEngine core, Mermaid model, AI schemas build and test with `swift test` on Linux" an explicit engineering criterion (new ENG-BOOT-011, owned by Iniya/Kaviya).

### VG-17: Module-boundary gaps (P2, M1 contracts, TR)

- **Change-set model.** It has no module. Logical component 7 (ARCHITECTURE_OVERVIEW.md:48) is not in REPOSITORY_STRUCTURE. AIOrchestration "owns change sets" (:83), but change sets must be expressed as DocumentEngine/DiagramEngine operations so that review, apply and undo share one path. Place the Operation/ChangeSet contract in DocumentEngine (or a contract target), owned by Karthik. AIOrchestration depends on it. AGENT_OPERATING_MODEL.md:47 already flags this risk.
- **Mermaid fences.** DocumentEngine treats a fence as an opaque block with a `replaceFenceContent` operation. DiagramEngine parses and serializes fence content. Neither imports the other; the app composes them.
- **Renderer adapters.** WKWebView-based renderers (Mermaid, possibly terminal or editor) are implemented in the app target. DiagramEngine and TerminalEngine expose only adapter protocols, so their tests stay WebKit-free.
- **Git, Search and Export.** These have no module home in REPOSITORY_STRUCTURE.md:33-40.
- **Security-scoped bookmarks.** They are stored by AppInfrastructure and consumed by WorkspaceAccess. State the direction: WorkspaceAccess declares a `BookmarkStore` protocol and AppInfrastructure implements it.
- **AI undo.** Accepted AI changes must enter the same `NSUndoManager` stack as user edits (AC-AI-010). Specify the owner of that stack.

### VG-18: Mermaid dependency and compatibility (P2, M3, spike in M0, TR + DD)

- GitHub's Mermaid version is neither pinned nor observable. "GitHub compatibility fixtures" (ARCHITECTURE_OVERVIEW.md:97; DELIVERY_ROADMAP.md:88) therefore cannot be a deterministic CI gate. Define the compatibility profile against the bundled, pinned Mermaid version. GitHub rendering becomes a periodic, recorded manual or scheduled check.
- As far as I know, the flowchart grammar has no stable public AST. Verify against current upstream. Plan for a first-party subset parser that preserves the following byte-exact as opaque segments:
  - `%%` comments;
  - YAML frontmatter and `%%{init}%%` directives;
  - `classDef`, `style`, `linkStyle` and `click` lines;
  - subgraphs.
- Rendering requires WKWebView, so it is macOS-only in tests. Handle web content process termination and recovery.
- Manual node positions cannot be stored in standard Mermaid. Storing them in app metadata keyed to a fence is unreliable across external edits and clones (ARCHITECTURE_OVERVIEW.md:87, :98). Recommend that the human decide **v1 uses auto-layout only** (DD/PCH).

### VG-19: Terminal dependency and PTY risks (P2, M6, spike in M0, TR)

- SwiftTerm has bus-factor and maintenance risk.
- xterm.js in WKWebView has IME, VoiceOver, focus-routing and latency risk.
- Keep the TerminalEngine PTY API emulator-agnostic: byte streams in and out, resize, signal, exit status, all `Sendable`.
- Shell environment discovery for a GUI-launched app (login and interactive shell `env` capture, with a timeout) belongs in TD-010. GUI apps do not inherit the shell PATH.

### VG-20: Git CLI side effects (P2, M7, TR)

- `git status` run by the app may refresh `.git/index` and take `index.lock`. This races with the user's terminal Git ("index.lock exists").
- Use `git --no-optional-locks` (or `GIT_OPTIONAL_LOCKS=0`) for all read-only queries.
- `/usr/bin/git` without Command Line Tools is a shim that opens an install dialog. Discovery must detect this and not trigger it.
- FSEvents watchers should exclude `.git/` churn.

### VG-21: Roadmap and acceptance scope mismatch (P1, M1 exit, PCH/DD)

- DELIVERY_ROADMAP.md:62 requires AC-WORK-008…015 to pass at M1.
- AC-WORK-009 explicitly covers "uses the built-in AI assistant… opens/closes terminal sessions" (ACCEPTANCE_SPECIFICATION.md:288-289). Those features arrive in M5/M6.
- AC-WORK-015 requires upgrade and reinstall scenarios.
- M1 also needs a WYSIWYG editor, but the M0 exit allows TD-003 to remain an "explicit hold point" (DELIVERY_ROADMAP.md:41).

**Required correction:** Record a milestone-scoped execution rule: each AC-WORK criterion runs over the features that exist and is re-run as features land. The criterion wording does not change. Kaviya proposes it and the human approves if it is judged to be an interpretation change. State that a TD-003 hold point blocks M1 start.

### VG-22: Contradictory approval checkpoints (Blocker, M0 start, PCH)

- CLAUDE_CODE_KICKOFF_PROMPT.md:152: "Stop at this checkpoint and request approval… Minimal M0 scaffolding may start only after the user approves M0 scope and toolchain/distribution assumptions."
- START_TEAM_PROMPT.md:77: "After the readiness report, proceed autonomously with the approved M0 foundation… Do not wait for approval."
- IMPLEMENTATION_BLUEPRINT.md:169 requests approval only before M1 feature work.

**Required correction:** The human states one rule. My recommendation:
- Stop after M0-08 for approval of M0 scope plus TD-001, TD-002, TD-015 and TD-022 (VG-15).
- Then work autonomously through M0.
- Stop again at the M0→M1 boundary.

### VG-23: Internal inconsistencies (P2, M0, TR)

- **Specification baseline** is stated as:
  - v0.4: IMPLEMENTATION_BLUEPRINT.md:5, IMPLEMENTATION_BACKLOG.md:9
  - v0.5: HANDOFF_INDEX.md:17, TEAM_BOARD.md:31
  - v0.7: TEAM_BOARD.md:5, SESSION_HANDOFF.md:9
  - v0.8: CLOUD_SESSION_START.md:6
  - v0.9: README.md:49
  - v1.0: CHANGELOG_v1.0.md
- **Product name** still appears as "Visual Documentation" in TEAM_CHARTER.md:3, all agent definitions, REPOSITORY_STRUCTURE.md:9 and :26-29 (`VisualDocumentation.xcodeproj`), and MACOS_CI_WORKFLOW_TEMPLATE.yml:80. The brand is IYAL (DECISION_LOG BRAND-001). This matters for the bundle ID and storage paths (VG-15).
- **Spec location.** REPOSITORY_STRUCTURE.md:14-25 places specs under `product-spec/`. The repository has them at the root, and every path in CLAUDE.md and the agent definitions assumes the root. TD-017 is effectively decided; record "specs stay at repo root" to avoid a path-breaking move.
- **Mac routing.** CLOUD_FIRST_EXECUTION_MODEL.md:26-36 and TEAM_CHARTER.md:157 still route `xcodebuild` and PTY checks to the personal Mac. GITHUB_MACOS_RUNNER_STRATEGY.md:12 and CLOUD_FIRST:142-146 supersede this. Remove the stale text.
- **Unknown person.** GITHUB_MACOS_RUNNER_STRATEGY.md:138: "Aravind and **Tess**". Tess is not on the roster.

### VG-24: Owners and approvers not mapped to roster (P1, M0, TR)

- **Generic owners.** IMPLEMENTATION_BACKLOG.md lists owners as "Orchestrator", "QA", "Build/QA", "Architecture", "Workspace". AGENT_OPERATING_MODEL.md:5-35 defines roles (Product & architecture, Diagram/SVG, AI, Terminal, QA, Design critic) that do not map onto the seven named people.
- **Unowned paths.** TEAM_CHARTER.md:110-118 does not assign `scripts/`, `.githooks/`, `.github/workflows/`, the `.xcodeproj`, the traceability catalog or `architecture/adrs/`.
- **ADR authority.** It is undefined who authors ADRs and who holds "Architecture" approval (TD-011, TD-012 and TD-014 need "Architecture" approval only, OPEN_TECHNICAL_DECISIONS.md:30-33). Reviewers cannot author, and developers cannot self-approve.

**Required correction:**
- Arul publishes a role→person mapping and path ownership.
- Recommended ADR model: authors Karthik/Aravind; approver Arul after a mandatory Vignesh review (plus Yazhini for security-relevant ADRs); human approval where the register says so.

### VG-25: Independence conflicts in the M0 board (P1, M0 exit, CER per TEAM_CHARTER.md:99-106)

- **M0-09.** Iniya and Arul implement the gate. **M0-13:** Iniya verifies the M0 exit criteria, which include that gate (ENG-BOOT-002…007). This is self-verification.
- **M0-10.** Arul implements CI, but Arul is the gate enforcer, and OPERATING_CADENCE.md:22 says the lead should not do teammates' implementation.

**Required correction:**
- Gate and CI implementation: Karthik (validator/scripts) and Aravind (Xcode/CI).
- Iniya owns the test content, mapping and the independent verification of ENG-BOOT/ENG-GHA.
- Vignesh and Yazhini review the gate code.

### VG-26: Tool permissions do not enforce stated rules; hooks not installed on clones (P2, M0, TR + PCH)

- **No technical enforcement.**
  - `.claude/settings.json` sets only the agent-teams flag. There are no permission deny rules or PreToolUse hooks.
  - The `--no-verify` prohibition is prompt-only. Equivalent bypasses (`git commit -n`, `git -c core.hooksPath=…`, `git commit-tree`, `git push --force`) are not blocked.
  - Reviewer "read-only" is also prompt-only, because Bash can write.
  - Recommend human-approved deny rules or hooks (a settings change, so human approval is needed).
- **Hooks not installed.** `core.hooksPath` is unset in this checkout, and fresh cloud clones do not install hooks. Make `scripts/install-hooks` part of session start, and have the gate verify that the hook is active.
- **No web access for reviewers.** Reviewers have no WebFetch/WebSearch, so they cannot verify dependency licences, advisories or current upstream APIs. That verification is required by TECHNOLOGY_STRATEGY.md:224 and CLAUDE_CODE_KICKOFF_PROMPT.md:102. Either grant read-only web tools or require authors to attach dated evidence.
- **Messaging channel.** The reviewer definitions say "send findings to the developer and Arul". This tasking says reviewers cannot message. In this runtime I do have SendMessage available. Arul should settle the channel; I have followed the instruction to return the report.
- **UX review evidence.** Nila is cloud-only. The UX review of "the actual running application" depends on CI producing screenshots, and the template does not (VG-04).

### VG-27: Impact analysis and commit-gate evidence ordering (P2, M0, TR)

- **Author-declared impact.** QUALITY_GATE_PIPELINE.md:65 trusts the author's declared IDs, which is self-serving.
  - Compute impact from changed paths through the mapping, and union it with the declared IDs.
  - Unknown paths or shared-contract changes trigger the full suite (consistent with :67).
- **Circular evidence.** QUALITY_ENGINEERING_PLAN.md:65 requires "UI changes have required screenshot/interactive review evidence" at **commit** time. That evidence can only exist after a build and a review. Move it to the PR gate.

### VG-28: Language-neutral conformance fixtures (Recommendation, TR)

PLATFORM_STRATEGY.md:23-33 and ADR-001 require shared conformance across future web and Windows clients. Swift tests cannot be reused there. Store fixtures and expected results as language-neutral files (Markdown/Mermaid/SVG inputs plus JSON expected operations and outputs) under `Tests/Fixtures` from M0.

### VG-29: Concurrency sanitizer gates (Recommendation, TR)

- Add a nightly Thread Sanitizer job.
- Enable Main Thread Checker in UI tests.
- Use `-strict-concurrency=complete` with warnings-as-errors.
- Include concurrency stress tests in the TD-005 spike: watcher, save and an external writer running simultaneously.

---

## 3. What is sound (do not regress)

- ADR-004 storage taxonomy and its validation list (ADR-004:98-106).
- Explicit refusal to treat an AST parse/build cycle as lossless (TECHNOLOGY_STRATEGY.md:74, ARCHITECTURE_OVERVIEW.md:89).
- PTY manager separated from emulator (TECHNOLOGY_STRATEGY.md:150).
- Typed AI operations with expected-version preconditions and draft→validate→review→apply (TECHNOLOGY_STRATEGY.md:186-203).
- CI treated as authoritative over hooks (COMMIT_POLICY.md:27).
- Least-privilege workflow permissions and no secrets in PR jobs.
- Single `WorkspaceAccess` write boundary (TECHNOLOGY_STRATEGY.md:154).

---

## Cross-team challenges

- **Arul:**
  - Before M0-09 starts, obtain human decisions on VG-01 (gate profiles / `DEFERRED_TO_CI`), VG-03 (GitHub plan and review model), VG-06 (requirement IDs and pinned baseline), VG-07 (bootstrap exception), VG-15 (TD-001, TD-002, TD-015, bundle ID) and VG-22 (single approval checkpoint rule).
  - Reassign M0-09, M0-10 and M0-13 to remove self-verification (VG-25).
  - Publish path ownership for gate, CI, pbxproj and ADRs (VG-24).
  - Do not activate any required check until VG-04 is resolved.
- **Karthik:**
  - Your TD-004 spike plan must include the byte/encoding/offset model and a gap-free segment-partition invariant (VG-08).
  - Add the post-edit re-parse invariant with property tests (VG-09).
  - The E2-01 WorkspaceAccess contract must state the symlink, metadata, identity, echo-suppression and non-coordinating-writer guarantees honestly (VG-12).
  - Add the error/recovery taxonomy and a multi-file journal (VG-13).
  - Add the concurrency isolation map, especially the `NSFileCoordinator` / `NSFilePresenter` deadlock rules and PTY threading (VG-11).
  - Please show me how the change-set contract will live in DocumentEngine rather than AIOrchestration (VG-17).
- **Aravind:**
  - Do not freeze editor-surface assumptions independently. TD-003 and TD-004 must produce one jointly owned Editor↔DocumentEngine contract (VG-10).
  - Own the pbxproj and adopt the single-package, thin-app layout (VG-16).
  - In the CI adaptation, prove XCUITest runs under the chosen signing mode on `macos-26` with a pinned Xcode (VG-04).
- **Iniya:**
  - Define the mapping schema around runner-executed identifiers.
  - Implement expected-vs-executed inventory diffing, so that zero-run and skipped tests fail (VG-05).
  - Fix the non-discoverable naming examples.
  - Resist owning both the gate implementation and its verification (VG-25).
  - Raise AC-WORK-009 and AC-WORK-015 milestone applicability as an explicit question (VG-21).
- **Kaviya:**
  - Align the roadmap's M0 exit ADR list with all P0 TDs (VG-15).
  - Raise the editorial requirement-ID change request (VG-06).
  - Reconcile the six baseline versions and stale product names (VG-23).
  - Raise the autosave policy (VG-14) and the Mermaid manual-layout scope (VG-18) as human decisions.
- **Nila:**
  - Autosave behaviour (VG-14) is user-visible. Please specify the save-state and recovery UX options for the human decision.
  - Confirm which UX reviews depend on CI-produced screenshots, so the workflow captures them (VG-04, VG-26).
- **Yazhini:** please challenge my classification of these items where they cross into your remit:
  - CODEOWNERS / gate-neutering (VG-02): I rate it a Blocker for M1.
  - The PTY fd-inheritance and spawn rules (VG-11.5).
  - The symlink replacement policy (VG-12).

## Questions for Yazhini (comparison)

1. Do you agree VG-02 (a PR can weaken its own gate, workflow or acceptance spec) is a **Blocker for M1**, or do you rate it higher, as an M0-exit blocker?
2. On TD-015, does your threat model also conclude that a non-sandboxed Developer ID distribution is effectively forced by the PTY requirement? If so, what compensating controls do you require before E1-02?
3. For VG-12, do you see the rename-replace-over-symlink case as a data-integrity defect (my view) or also a path-escape/security issue (a symlink pointing outside the workspace)? Who should own the symlink policy decision?
4. For VG-01's `DEFERRED_TO_CI` proposal, are there security checks (secret scanning, workflow policy lint, ENG-GHA-005) you insist must run **locally at commit time** in cloud, not deferred?
5. VG-20: do you consider the app executing user Git hooks when it runs `git commit` on the user's behalf a security finding in your scope? It affects whether the Git adapter should support commit at all in M7 without explicit consent.
6. Did you find any of my P1 concurrency items (VG-11) to have security impact, e.g. TOCTOU between AI change-set validation and apply, that should be raised to Blocker?

---

Paths referenced:
- `execution/github-actions/MACOS_CI_WORKFLOW_TEMPLATE.yml`
- `automation/QUALITY_GATE_PIPELINE.md`
- `implementation/QUALITY_ENGINEERING_PLAN.md`
- `acceptance/TEST_MAPPING_AND_COVERAGE.md`
- `architecture/adrs/ADR-002-DOCUMENT-PERSISTENCE.md`
- `architecture/adrs/ADR-004-WORKSPACE-STATE-ISOLATION.md`
- `implementation/TECHNOLOGY_STRATEGY.md`
- `implementation/REPOSITORY_STRUCTURE.md`
- `implementation/DELIVERY_ROADMAP.md`
- `implementation/OPEN_TECHNICAL_DECISIONS.md`
- `implementation/CLAUDE_CODE_KICKOFF_PROMPT.md`
- `team/START_TEAM_PROMPT.md`
- `team/TEAM_CHARTER.md`
- `project/TEAM_BOARD.md`
- `execution/GITHUB_MACOS_RUNNER_STRATEGY.md`
- `product/PRODUCT_REQUIREMENTS.md`
- `.claude/settings.json`
