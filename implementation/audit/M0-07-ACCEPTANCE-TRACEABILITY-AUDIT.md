# M0-07 — Acceptance Criteria and Traceability Audit

**Author:** Iniya (Acceptance Tester)
**Task:** M0-07 (audit and plan only; no test code, scripts or spec edits were created)
**Baseline audited:** repository `main` at `6a7e07a` (Product Handoff v1.0, IYAL). Working tree had only `.claude/agents/*` modifications, which this audit did not touch.
**Date:** 2026-12-06
**Environment:** Darwin 27.2.0 (local, read-only grep/awk/sed analysis). No Xcode project, `scripts/`, `spec/`, or `.github/` exists yet, so nothing in this audit was executed against a build.

## 0. How to read this document

Finding classification (as requested):
- **CER** — Confirmed existing requirement (already mandated by an approved document; cited).
- **TR** — Technical recommendation (within the team's autonomy; no human decision needed).
- **PPC** — Proposed product change requiring human approval.
- **DD** — Deferred decision (needs evidence or human decision before it can be settled).

Severity: **P0** blocks M0 exit or makes a P0 gate unprovable; **P1** must be resolved before the affected milestone; **P2** hygiene.

Every suggested wording for an acceptance criterion in this document is **PROPOSED — HUMAN APPROVAL REQUIRED**. I have not changed, and may not change, any criterion wording, expected behavior, priority or pass threshold. Where I propose a number, it is a placeholder form (`[N]`) to be set from benchmark evidence, never a value to be silently adopted.

Authoritative sources used: `CLAUDE.md`, `acceptance/*`, `qa/*`, `product/PRODUCT_REQUIREMENTS.md`, `product/PRODUCT_SCOPE_AND_PRIORITIES.md`, `implementation/QUALITY_ENGINEERING_PLAN.md`, `implementation/DELIVERY_ROADMAP.md`, `implementation/IMPLEMENTATION_BACKLOG.md`, `implementation/REPOSITORY_STRUCTURE.md`, `implementation/OPEN_TECHNICAL_DECISIONS.md`, `automation/*`, `execution/*`, `ux/SCREEN_INVENTORY.md`, `ux/screens/*`, `architecture/adrs/ADR-004*`.

---

## 1. ID integrity

### 1.1 Commands used (reproducible; run from repo root; zsh needs quoted globs)

```bash
# Acceptance IDs DEFINED (one heading per criterion)
grep -hoE '^### AC-[A-Z]+-[0-9]+' acceptance/ACCEPTANCE_SPECIFICATION.md | sed 's/### //' | sort > ac_def.txt
wc -l < ac_def.txt                                   # -> 92
sort ac_def.txt | uniq -d                            # duplicates -> (none)
sed -E 's/AC-([A-Z]+)-.*/\1/' ac_def.txt | sort | uniq -c   # per domain

# Acceptance IDs REFERENCED anywhere in markdown
grep -rhoE '\bAC-[A-Z]+-[0-9]+\b' --include='*.md' . | sort -u > ac_ref.txt
comm -13 ac_def.txt ac_ref.txt                       # referenced but undefined -> (none)
grep -rhoE '\bAC-[A-Z]+-[0-9]+\b' --include='*.md' --exclude=ACCEPTANCE_SPECIFICATION.md . \
  | sort -u > ac_ref_outside_spec.txt
comm -23 ac_def.txt ac_ref_outside_spec.txt          # defined but never referenced outside the spec itself

# Contiguity (gaps within each domain)
awk -F- '{d=$2;n=$3+0; if(d==pd&&n!=pn+1)print "GAP",d,pn,"->",n; if(d!=pd&&n!=1)print "START",d,n; pd=d;pn=n}' \
  <(sort -t- -k2,2 -k3,3n ac_def.txt)               # -> (none)

# Requirement-family IDs (FR/NFR/SEC/COMP/REL/UX) in product docs
grep -rnoE '(^|[^A-Z-])(FR|NFR|SEC|COMP|REL)-[0-9A-Z]+' --include='*.md' . | grep -v CHANGELOG   # -> (none)
grep -rhoE '\bENG-[A-Z]+-[0-9]+\b' --include='*.md' . | sort | uniq -c
grep -cE '^- P[012]:' product/PRODUCT_REQUIREMENTS.md  # priority-tagged requirement bullets -> 55
grep -c '^- ' qa/ACCEPTANCE_TESTS.md ; grep -c 'AC-' qa/ACCEPTANCE_TESTS.md   # -> 71 bullets, 0 AC refs
```

Note: a naive `grep -rE '\b(FR|NFR|SEC|REL|UX)-[0-9]+'` returns false positives because `\b` matches inside `AC-NFR-001`, `AC-SEC-001`, `AC-UX-001`, etc. (that is where "NFR-001…005", "SEC-001…005", "REL-001…004", "UX-001…007" in a raw count come from). They are not requirement IDs. The anchored command above shows there are none.

### 1.2 Inventory

| Family | Defined | Where defined | Notes |
|---|---:|---|---|
| `AC-*` acceptance criteria | **92** | `acceptance/ACCEPTANCE_SPECIFICATION.md` (sections A–L) | WORK 15, DOC 10, DIAG 8, SVG 5, AI 13, IO 5, UX 7, NFR 5, SEC 5, REL 4, TERM 15 = 92. Contiguous, no gaps, no duplicates. |
| `ENG-BOOT-*` | **10** (001–010) | `implementation/QUALITY_ENGINEERING_PLAN.md` §3 | |
| `ENG-GHA-*` | **8** (001–008) | QE plan §14 | |
| `ENG-TEAM-*` | **8** (001–008) | QE plan §13 | |
| Total engineering criteria | **26** | | Governance §9 says these must live in the same catalogue as `AC-*`. |
| `FR-/NFR-/UX-/SEC-/COMP-/REL-` requirement IDs | **0** | — | Mandated by `acceptance/ACCEPTANCE_GOVERNANCE.md` §3. None assigned in the PRD. |
| `UX-01…UX-19` | 19 screen IDs | `ux/SCREEN_INVENTORY.md` | These are screen IDs, not requirement IDs (see IN-10). Only 7 screens have spec files. |
| `TD-001…TD-018` | 18 | `implementation/OPEN_TECHNICAL_DECISIONS.md` | Decision IDs; needed as dependency links (see 5.3). |
| Tests | **0** | — | No test code exists; `qa/ACCEPTANCE_TESTS.md` has 71 prose bullets with zero AC references. |

### 1.3 Integrity results

| Check | Result |
|---|---|
| Duplicate AC IDs | None (92 unique). |
| Missing AC IDs (gaps in sequence) | None. |
| AC IDs referenced but not defined | None. |
| AC IDs defined but referenced nowhere outside the spec | **81 of 92.** Only `AC-DOC-001` (QE plan example), `AC-WORK-008…015` (roadmap/backlog/blueprint/test mapping) and `AC-TERM-001…015` (test mapping) are referenced elsewhere. Consequence: 81 criteria have no documented test strategy. Terminal and workspace-cleanliness are the only families with per-criterion test strategy in `TEST_MAPPING_AND_COVERAGE.md`. |
| Requirement IDs | **None exist.** Every PRD requirement is an unnumbered bullet. 55 priority-tagged functional bullets (26 P0, 23 P1, 6 P2) plus about 48 unnumbered NFR/security/interoperability/cleanliness bullets. |
| Requirements without an acceptance criterion | Cannot be computed mechanically (no IDs). Manual prose trace in 1.4: at least 28 requirement behaviors have no AC. |
| Acceptance criteria without a requirement link | **92 of 92** have no explicit link (no field exists). By prose trace, at least 8 have weak or no PRD basis (1.5). |
| Tests without criteria | `qa/ACCEPTANCE_TESTS.md` has 71 bullets and 0 AC references; at least 13 bullets describe checks no AC covers (1.6). |
| Orphan automated tests | N/A (no tests yet). Validator must enforce from day one. |
| Priority present on AC | Only `AC-WORK-008…015` (stated P0 in `TEST_MAPPING_AND_COVERAGE.md`) and the ENG criteria (P0 stated in the same file). **84 of 92 AC have no priority.** |

### 1.4 Requirement behaviors with no acceptance criterion (prose trace)

PRD behavior -> nearest AC -> gap. These are candidates for Kaviya to ID and for approved new/changed criteria; I propose nothing here beyond the gap list.

| # | PRD requirement (priority) | Nearest AC | Gap |
|---|---|---|---|
| 1 | Open multiple documents in tabs or equivalent (P0) | none | Entirely uncovered. |
| 2 | Autosave with **visible save state** (P0) | AC-DOC-010 | Visible state/dirty indicator not covered. |
| 3 | Markdown import/export with **deterministic** round-trip (P0) | AC-DOC-006/007 | "Deterministic" (byte-stable re-serialization) not stated; AC-IO-002 only covers small edits. |
| 4 | GitHub-compatible Markdown profile **and validation** (P0) | AC-IO-003, AC-DIAG-004 | No criterion for the validator/diagnostics; profile itself not declared (PRD §9 open question). |
| 5 | Provider abstraction (P0) | AC-AI-001 | Config only; no criterion for capability contract/provider-swap behavior. |
| 6 | Context-aware assistant for document/selection (P0) | AC-AI-003 | Scope visibility only; no criterion that context actually matches the declared scope. |
| 7 | Typed tools and structured outputs (P0) | AC-AI-011 | Failure path only. |
| 8 | Recent/pinned workspaces (P1); relink (M1 scope) | AC-WORK-012 (partial) | Recents/pinned uncovered. |
| 9 | Git status visibility and basic commit workflow (P1) | AC-IO-002 | Diff stability only; status/commit uncovered. |
| 10 | Document outline/section navigation (P1); UX-05 | none | Uncovered. |
| 11 | Internal links/cross-references (P1) | none | Uncovered. |
| 12 | Task lists, callouts, footnotes, math, captions (P1) | AC-DOC-002 (omits all) | Uncovered. |
| 13 | Agent and skill registry (P1) | none | Uncovered. |
| 14 | Generate outlines/sections/diagrams; review docs (P1) | none | Uncovered. |
| 15 | Compatibility diagnostics for unsupported syntax (P1) | none | Uncovered. |
| 16 | SVG connectors, layers (P1) | AC-SVG-003 (omits) | Uncovered. |
| 17 | Document migrations explicit, tested, reversible | AC-REL-002 | Document-format migration uncovered. |
| 18 | Accessibility NFR: visible focus indicators; Dynamic Type; sufficient contrast; no meaning by color alone | AC-UX-002/003/004 | Four sub-requirements uncovered; "Increase Contrast" appears in `qa/` but not in any AC. |
| 19 | "Never include credentials in … agent prompts" | AC-SEC-002 | Lists files/logs/telemetry/crash reports; prompts omitted. |
| 20 | Clearly distinguish terminal processes from built-in AI agents (P0) | none (UX-19 bullet only) | Uncovered by any `AC-*`. |
| 21 | Preserve terminal sessions when the user **switches documents** (P0) | AC-TERM-006 | Only hide/restore covered. |
| 22 | Do not silently modify shell startup files or global shell config | none | Security requirement, no AC. |
| 23 | Workspace terminal profiles/startup scripts untrusted until approved | AC-TERM-008 | Approval-before-run not covered. |
| 24 | Show environment context before AI-initiated command | AC-TERM-010 | Command and cwd only; environment context omitted. |
| 25 | Concurrent edits by editor, AI TUI **and Git operations** must not silently lose data | AC-TERM-013, AC-WORK-006 | Git checkout/merge/stash as external writers uncovered. |
| 26 | Terminal "confirmation for processes that may have unsaved work" (P1) | AC-TERM-014 | Confirmation not covered. |
| 27 | Terminal start-directory choice incl. "configured directory" (P1) | AC-TERM-002 | Configured-directory option uncovered. |
| 28 | Release blockers in `qa/ACCEPTANCE_TESTS.md` §9 (data loss, silent lossy conversion, credential leakage, unapproved remote transmission, destructive AI action without review, inaccessible core workflow) | spread over several AC | No single release-blocker criterion/aggregate gate rule. |

### 1.5 Acceptance criteria with weak or no PRD basis (candidate orphans once IDs exist)

`AC-REL-001…004` (PRD has no distribution/update requirement; TD-016 is P1/Open), `AC-SEC-005` (dependency/license policy not in PRD; license policy undefined), `AC-NFR-005` (resource cleanup, no PRD text), `AC-UX-006` (sizes not defined anywhere with numbers), `AC-UX-007` (design-system conformance, PRD silent), `AC-WORK-004` (offline appears only in PRD §8 metrics and Goals, not a requirement bullet), `AC-IO-005` (DOCX fidelity "documented" - document does not exist), `AC-SEC-004` (PRD says "clear consent"; AC adds "observable, policy-controlled"). These are not necessarily wrong; they need a requirement ID to trace to, or an approved decision that a release/engineering requirement lives somewhere else.

### 1.6 `qa/ACCEPTANCE_TESTS.md` bullets with no covering criterion (tests without criteria)

| qa/ section | Bullet | Nearest AC | Issue |
|---|---|---|---|
| 1 | "Fresh install opens without account creation" | none | No-account requirement is a PRD non-goal, not an AC. |
| 1 | "User can skip AI setup" | none (UX-01 bullet) | |
| 1 | "Relaunch restores workspace safely" | none | AC-WORK-012 is relocation, not relaunch restore. |
| 2 | "standard Mac text selection, copy/paste" | AC-DOC-009 (partial) | Copy/paste not named in any AC. |
| 3 | "duplicate … nodes" | AC-DIAG-007 (partial) | Duplicate not in any AC. |
| 3 | "offer safe fallback" for unsupported Mermaid | AC-DIAG-006 | AC says preserve; "offer fallback" is new behavior. |
| 3 | "Validate with selected Mermaid version" | AC-DIAG-004 | Version pinning not stated in AC. |
| 5 | "Verify graceful behavior when local model unavailable" | AC-AI-005 | "Graceful" undefined. |
| 6 | "Verify no API secrets or hidden proprietary content are committed" | AC-SEC-002, AC-WORK-009 | "Hidden proprietary content" undefined. |
| 7 | "Test Increase Contrast" | none | Not in any AC. |
| 10 | "Run on APFS and supported external/network filesystems; record atomic replacement guarantees" | AC-WORK-013 (implicit) | Filesystem matrix is not in any AC; "supported" filesystems undefined. |
| 10 | "disk-full, permission-denied, concurrent external edit, file replacement failure" | AC-WORK-013 (partial) | Only interruption is in the AC text. |
| 8 | Visual QA screenshot matrix | AC-UX-004/006/007 | Reviewable states ("Empty and populated workspace") not in any AC. |

### 1.7 Other integrity defects in the traceability documents

- `qa/TRACEABILITY_MATRIX.md` is prose, not machine-readable; cells reference "FR workspace", "FR editor", "NFR integrity", which are not IDs. It has no terminal row and still says "SVG screen pending".
- `acceptance/TEST_MAPPING_AND_COVERAGE.md` §2 requires mapping `requirement_id -> acceptance_id -> test_id -> test_path -> gate_profile`; `gate_profile` values are never defined. The QE plan lists three catalogues and different mode names (see IN-13).
- `implementation/REPOSITORY_STRUCTURE.md` lists `scripts/generate-test-mapping`. QE plan §2 says "The reviewed mapping—not AI guesses—is the source of truth." A generator must only extract and verify, never author, the mapping (see 5.4).

---

## 2. Criteria quality

Wording is quoted verbatim. Rows are ordered by severity. All suggestions are **PROPOSED — HUMAN APPROVAL REQUIRED**.

### 2.1 Missing numeric thresholds / undefined measurable outcome

| AC | Current wording | Problem | PROPOSED — HUMAN APPROVAL REQUIRED |
|---|---|---|---|
| AC-NFR-001 (P0 candidate) | "Typing, selection, scrolling, and direct manipulation remain responsive while background parsing, indexing, AI, and validation run." | "responsive" has no threshold, no fixture, no hardware class. Not pass/fail. Spec itself defers numbers. | "On hardware class [H] with fixture DOC-L running background indexing, typing-to-render p95 <= [N] ms and no main-thread stall > [M] ms over a [T]-second scripted session." Numbers set from M0 baseline. |
| AC-NFR-002 | "…tested against approved small, medium, and large document fixtures. Numeric latency and memory budgets must be established through baseline benchmarks before release." | Criterion is a process statement. No fixture sizes. Cannot fail. | Define fixtures by size (e.g. S/M/L = [x] KB/[y] KB/[z] MB, block counts) and list budgets: open latency, p95 keystroke, peak RSS. Criterion passes when measured <= approved budget. |
| AC-NFR-003 | "…approved diagram-size fixtures, with interaction and rendering budgets established through benchmarks." | Same. | Fixtures by node/edge count; drag/zoom frame time and render time budgets. |
| AC-NFR-005 | "…does not leak unbounded memory during repeated open/close cycles." | "unbounded" is not testable; no cycle count. | "After [N] open/close cycles of fixture DOC-M, resident memory growth <= [X] MB and object-count growth for document/workspace types is 0." |
| AC-WORK-006 | "…when the application detects the change, then it does not silently overwrite…" | No detection latency; "conflict/reload/compare path" is three alternatives. | State maximum detection latency [N] s while focused, and at latest at save time; require the specific resolution set (e.g. keep mine / take theirs / compare). |
| AC-DOC-010 | "Edits are persisted according to the documented autosave policy." | The policy is not documented anywhere. "abnormal termination" undefined. | After the autosave policy exists: "within [N] s of the last edit, unsaved work is recoverable after SIGKILL and after forced power-off simulation; last valid file is byte-identical." |
| AC-UX-006 | "…usable at the approved compact MacBook, standard MacBook, large display, and full-screen test sizes." | No sizes are approved in any document (grep found none). "usable" undefined. | Enumerate sizes in pt (e.g. compact [w]x[h]); usability = no clipped required control, no overlap, all primary actions reachable (automated layout assertion) plus design review. |
| AC-UX-004 | "…support Light and Dark appearance without loss of readability or semantic meaning." | "readability" subjective. | Text/background contrast >= 4.5:1 (WCAG 2.2 AA) for body text and >= 3:1 for UI components in both appearances for the screenshot matrix; semantic state not conveyed by color alone. |
| AC-SEC-005 | "Release dependencies are scanned for known vulnerabilities and license policy violations." | "license policy" does not exist. No severity threshold. | Reference the approved license allow-list; release fails on any known vulnerability >= [severity] without a recorded exception. |
| AC-AI-006 | "…follows the user's explicit privacy setting and clearly identifies the provider and scope." | Setting values undefined; "clearly" subjective. | Define the settings (e.g. ask every time / allow for provider / never) and require disclosure UI text to contain provider display name and scope label (selection/block/document/project). |

### 2.2 Vague adjectives and unprovable terms

| AC | Wording | Problem | PROPOSED — HUMAN APPROVAL REQUIRED |
|---|---|---|---|
| AC-DOC-001 | "…does not require the user to view or edit Markdown syntax." | Negative, unbounded. | "For fixture DOC-GOLD, no Markdown control sequence (`#`, `**`, `` ` ``, `[](`) is exposed in the rendered text content or accessibility tree outside code blocks." |
| AC-DOC-009, AC-UX-001, AC-UX-006 | "Core editing…", "All core workflows", "Core workflows" | "core" undefined; three ACs use it. | Define "core workflows" as the nine PRD §5 journeys, referenced by ID. |
| AC-WORK-003 | "…uses the platform-native file selection and permission model." | "native" is not an assertion. | "Workspace selection is presented by `NSOpenPanel`/SwiftUI `fileImporter`; granted access persists via security-scoped bookmark; no custom file browser is shown." (Final half needs personal-Mac evidence; see 3.) |
| AC-DOC-005 | "Undo restores the exact prior logical content and redo reapplies it." | "logical content" undefined. | Define as canonical document-model equality plus byte-identical serialization of the restored state. |
| AC-DOC-006 | "…semantic content and formatting are preserved." | Needs an equality oracle. | Name the oracle: model-equality after parse(serialize(parse(x))) over corpus [id]. |
| AC-DOC-007 | "…preserved and not silently discarded or rewritten into a lossy form." | "lossy" undefined. | "Source bytes of every unedited unsupported construct are byte-identical after open+save (per-span hash equality)." |
| AC-IO-002 | "A small edit produces a focused, understandable diff and does not reformat unrelated document sections." | "understandable" subjective. | "For each fixture edit E, the unified diff touches only lines within the edited block [+/- context]; hunks outside = 0." |
| AC-IO-004 | "…readable typography." | Subjective. | Automated: text extractable, link annotations count equals source links, fonts embedded, min body size [N] pt. Human review for visual quality (record reviewer role). |
| AC-IO-005 | "…to the documented fidelity level." | No fidelity document exists. | Blocked until the fidelity matrix (TD-018) is approved. |
| AC-AI-003 | "…the user can determine whether its context is selection, block, document, or project scope." | "can determine" subjective. | "Before send, the active scope label is present in the UI and exposed as an accessibility value; changing scope changes the context payload (verified via fake provider capture)." |
| AC-AI-005 | "…explains the limitation and follows the user's configured fallback policy." | "explains" subjective; policy values undefined. | List fallback policy options; assert a specific unavailable-state message and zero remote requests under every policy that forbids remote. |
| AC-UX-002 | "…meaningful labels, roles, values, and state to VoiceOver." | "meaningful" needs a manual standard. | Automated: every interactive element has non-empty label, role and state in the accessibility tree. Manual VoiceOver walkthrough script for core journeys is the compensating review. |
| AC-UX-003 | "…returns focus predictably. No unintended focus traps occur." | "predictably" undefined. | A focus-return table per contextual UI (sheet, popover, panel, inspector) in the screen specs; test asserts first-responder identity after dismiss. |
| AC-UX-005 | "…nonessential animation is removed or replaced with an appropriate low-motion transition." | "appropriate", "nonessential" subjective. | Animation inventory with per-item reduce-motion behavior; test asserts each inventory item honors the setting. |
| AC-UX-007 | "…follow the approved design tokens and component specifications. Deviations require documented approval." | Second sentence is process, not outcome. | Split: automated token-usage lint (no raw color/spacing literals) and a design-review record. |
| AC-WORK-007 | "…preserve referential integrity or clearly identify affected references. Destructive actions have confirmation and recovery behavior." | Either/or; "clearly" and "recovery" undefined. | Specify per operation: rename/move updates relative links or lists every broken link before commit; delete goes to Trash (restorable) after confirmation. |
| AC-DOC-003 | "…resize columns. The saved representation is within the declared Markdown compatibility profile." | Profile not declared. Pipe tables cannot store column widths; resizing therefore has no portable persistence. See IN-09. | Needs human decision: either column resize is view-only (not persisted) or the criterion drops it. |

### 2.3 Disjunctive criteria (pass condition is ambiguous)

| AC | Wording | Why it matters |
|---|---|---|
| AC-DIAG-008 | "…a navigable structural representation **or** equivalent accessible description" | "or equivalent" lets any implementation pass. Specify the minimum (e.g. a node/edge list navigable by keyboard exposing labels and connections). |
| AC-SVG-004 | "…preserved **or** clearly marked as non-editable" | Two behaviors; test oracle differs. Require preservation always; marking is additive. |
| AC-AI-011 | "…rejected **or** safely handled" | Define "safely": zero mutation, visible error, no partial application. |
| AC-WORK-007 | see above | |
| AC-WORK-013 | "either the last valid version or the fully committed new version" | Acceptable, but the test must define "valid" (parses, hash equals one of two known states). |
| AC-DOC-002 | "visible or keyboard-accessible controls" | Should be "and" for AC-UX-001 consistency, or the criterion is trivially satisfiable by menu only. |

### 2.4 Missing preconditions / undefined referents ("supported", "declared", "approved")

| Referent | Used by | Defined? | Blocking decision |
|---|---|---|---|
| Markdown compatibility profile | AC-DOC-003/006/007/008, AC-IO-002/003 | No (PRD §9, E3-01, TD-004) | Needed before any round-trip test is written. |
| GitHub-supported Mermaid profile and pinned version | AC-DIAG-004 | No (TD-006) | |
| Supported flowchart shapes/edge labels/properties | AC-DIAG-002/005 | No (TD-007) | |
| Supported SVG subset; "disallowed active content" list | AC-SVG-001/002/003, AC-SEC-001 | No (TD-008) | |
| Local-model "eligible tasks"; fallback policy values; privacy setting values | AC-AI-004/005/006 | No | |
| Tool scopes; "destructive filesystem operations" | AC-AI-012, AC-SEC-003 | No | |
| Autosave policy | AC-DOC-010 | No | |
| Approved window sizes | AC-UX-006 | No | |
| Fidelity level (PDF/DOCX) | AC-IO-004/005 | No (TD-018) | |
| "All supported application workflows" | AC-WORK-014 | No enumerated workflow inventory | |
| "Supported external/network filesystems" | qa/ §10, ADR-004 | No | |
| "Compatible interactive terminal application" | AC-TERM-003 | Partly (fixture TUI in TEST_MAPPING) | |

None of the criteria carries structured preconditions; the "Given/when/then" form is present in only 21 of the 92 criteria (`grep -c Given`; the rest are one-line statements).

### 2.5 Criteria not provable fully automatically (compensating review needed)

`TEST_MAPPING_AND_COVERAGE.md` §6 requires each manual criterion to define what is automated, what a human reviews, evidence, reviewer role and release-gate status. None of this exists. Criteria needing a defined compensating review: AC-UX-002 (VoiceOver), AC-UX-003, AC-UX-004/005/007 (visual), AC-DIAG-004 (actual GitHub rendering is not available offline), AC-DIAG-008, AC-IO-003, AC-IO-004, AC-IO-005 (open in Word), AC-AI-004 (real Foundation Models hardware), AC-REL-001/002/003 (clean-machine Gatekeeper/install). Who may approve a "non-automatable" waiver is not stated in governance; see IN-19.

### 2.6 Internal inconsistencies

1. AC-WORK-010 "storage-location contract tests; assert writes route to app support/cache/temp/keychain adapters" (TEST_MAPPING) versus the same document's rule that the tests "must inspect the actual filesystem and Git status; they must not rely solely on mocks." Resolved only if the contract test is accompanied by a real filesystem diff. Proposal in 4 (FX-WS-03).
2. AC-SVG-002 and AC-SEC-001 overlap ("removed or blocked before rendering" vs "cannot execute in the rendering context"). Different proof: sanitizer output vs runtime non-execution. Keep both but state the distinction so each has its own oracle.
3. Test-name rule `AC_DOC_006_save_reopen…` (underscore) versus ID `AC-DOC-006` (hyphen). Swift identifiers cannot contain hyphens; a normalization rule is needed (IN-15).
4. Two `## 9` headings in `qa/ACCEPTANCE_TESTS.md` ("Release blockers" and "Integrated terminal"); `ux/SCREEN_INVENTORY.md` places UX-19 after the required-states list, outside the table.

---

## 3. Automation classification per criterion

Legend (primary environment where the criterion can be provably executed):
- **U** — unit, portable (pure Swift package; Linux-capable).
- **I** — portable integration (real filesystem, real `git`, real child processes/PTY; runs on Linux cloud and macOS; filesystem-semantics results must be repeated on macOS/APFS).
- **X** — macOS-runner XCTest/XCUITest on a GitHub-hosted runner (macos-26).
- **H** — human judgment with a defined review checklist (never "inconvenience-manual").
- **P** — **needs personal Mac** (cannot be validated by a hosted runner). `P?` means unproven on a hosted runner; must be resolved by an M0 capability spike (IN-18) and defaults to hosted if the spike passes.

No `H`/`P` item may be used to excuse automation of the part that can be automated; the "Automated part" column is mandatory.

| AC | Primary | Also | Personal Mac | Automated part / note |
|---|---|---|---|---|
| WORK-001 | X | I | no | First-launch to opened workspace; service-level open in I. |
| WORK-002 | I | X | no | Hash before/after open; asserts zero writes. |
| WORK-003 | X | H | **P?** | NSOpenPanel usage asserted via XCUITest; security-scoped bookmark and sandbox grant persistence is a personal-Mac item per runner strategy §9 unless hosted runner proven. |
| WORK-004 | I | X | no | Offline via network-denied transport (fake); assert zero outbound sockets. |
| WORK-005 | I | | no | Move workspace dir, resolve links. |
| WORK-006 | I | X | no | External writer process + watcher; UI conflict state in X. |
| WORK-007 | I | X | no | Link-integrity logic in I; confirmation and Trash recovery in X. |
| WORK-008 | I | X | no | P0. Filesystem snapshot diff on a real workspace. |
| WORK-009 | I | X | no | P0. Real git repo, `git status --porcelain`. |
| WORK-010 | I | X | no | P0. Real FS observation (FSEvents/fs_usage or directory-diff of home and container) plus contract test. |
| WORK-011 | I | | no | P0. Delete derived store, reopen, compare hashes. |
| WORK-012 | I | X | no | P0. Move/clone/relink; marker-file scan. |
| WORK-013 | I | X | no | P0. Fault-injection matrix (kill at each save phase). Repeat on APFS. |
| WORK-014 | I | | no | P0. No ignore rules, no filtering; harness asserts the repo has no `.gitignore`/excludes. |
| WORK-015 | I | X | **P?** | P0. Cache purge in I; upgrade/reinstall of a signed bundle at release gate. |
| DOC-001 | X | U | no | Accessibility-tree text scan; subjective polish stays H. |
| DOC-002 | U | X | no | Operations in U; controls/shortcuts in X. |
| DOC-003 | U | X | no | Serialization (needs profile); keyboard cell navigation in X. Column resize blocked (IN-09). |
| DOC-004 | I | X | no | Asset copy + relative path in I; drag-drop is X (flakiness must be fixed, not waived). |
| DOC-005 | U | X | no | Model-level undo in U. |
| DOC-006 | U | I | no | Corpus round trip; blocked on profile. |
| DOC-007 | U | | no | Per-span byte hash. |
| DOC-008 | U | | no | |
| DOC-009 | X | | no | Keyboard-only XCUITest. |
| DOC-010 | I | X | no | Kill -9 injection; recovery UI in X. |
| DIAG-001 | X | | no | |
| DIAG-002 | U | X | no | Blocked on supported set (TD-007). |
| DIAG-003 | U | | no | Serializer emits only standard fence. |
| DIAG-004 | U | H | no | Pinned Mermaid parser/validator in CI; live GitHub rendering is a periodic H/release check. |
| DIAG-005 | U | | no | Property-based round trip over corpus. |
| DIAG-006 | U | | no | |
| DIAG-007 | U | X | no | |
| DIAG-008 | X | H | **P** | Accessibility-tree structural list in X; VoiceOver walkthrough is H on personal Mac. |
| SVG-001 | I | X | no | |
| SVG-002 | U | | no | Hostile corpus; sanitizer output assertions. |
| SVG-003 | X | U | no | Large (8 verbs); split into per-verb tests. |
| SVG-004 | U | | no | |
| SVG-005 | I | | no | |
| AI-001 | X | U | **P?** | Keychain access on a hosted runner needs verification; use test keychain. |
| AI-002 | X | U | **P?** | Secure-store adapter in U with fake; real Keychain in X (temp keychain) or P. |
| AI-003 | X | U | no | |
| AI-004 | U | X | **P** | Fake local provider proves "no remote egress"; real Apple on-device model needs Apple Intelligence hardware (not assumed available on hosted VMs). |
| AI-005 | U | X | no | |
| AI-006 | U | X | no | Fake remote provider captures payload; consent UI in X. |
| AI-007 | U | X | no | |
| AI-008 | U | X | no | |
| AI-009 | U | X | no | |
| AI-010 | U | X | no | |
| AI-011 | U | | no | Malformed-output fuzz corpus; no live provider. |
| AI-012 | U | I | no | Permission policy + scoped FS tool against real temp FS. |
| AI-013 | U | | no | Tests the enforcement layer against a fake "malicious model"; does not prove any live model's behavior (state this limit in the report). |
| IO-001 | I | X | no | Index built outside workspace; hash unchanged. |
| IO-002 | I | | no | Real git diff. |
| IO-003 | U | | no | Lint for forbidden constructs; GitHub display is H at release. |
| IO-004 | X | H | no | PDFKit text/link extraction; visual quality H. |
| IO-005 | I | H | no | Unzip/parse OOXML; open-in-Word is H (record who/what). |
| UX-001 | X | H | no | Keyboard-only journeys scripted. |
| UX-002 | X | H | **P** | Accessibility audit in X; VoiceOver pass on personal Mac (manual, interactive). |
| UX-003 | X | | no | |
| UX-004 | X | H | **P?** | Appearance override in XCUITest; Increase Contrast cannot be toggled by tests without a seam. |
| UX-005 | X | | **P?** | Reduce Motion needs an app-level override seam (Aravind); otherwise personal Mac. |
| UX-006 | X | H | no | Layout assertions at fixed window sizes; design review H. |
| UX-007 | U | H | no | Token lint U; design critique H. |
| NFR-001 | X | | **P?** | Hosted VM (3 CPU/7 GB) performance is noisy; budgets set on a defined hardware class, likely personal Mac or dedicated runner. |
| NFR-002 | X | | **P?** | Same. |
| NFR-003 | X | | **P?** | Same. |
| NFR-004 | I | | no | Fault injection, repeated on APFS. |
| NFR-005 | X | | **P?** | Leak/soak run; Instruments leaks need a Mac session; XCTest memory metrics may suffice. |
| SEC-001 | U | X | no | Runtime non-execution with a canary callback in X. |
| SEC-002 | I | X | no | Canary-secret scan of files, logs, crash dumps, env. |
| SEC-003 | U | I | no | |
| SEC-004 | I | X | no | Local proxy/socket capture, single audited network client. |
| SEC-005 | I | | no | Dependency audit job; not a test but a release-gate check with artifact. |
| REL-001 | X | H | **P** | Clean-machine Gatekeeper first launch is a personal/clean-VM check. |
| REL-002 | I | X | **P?** | |
| REL-003 | I | H | **P?** | |
| REL-004 | I | | no | Release report immutability check (checksum, signed artifact). |
| TERM-001 | I | | no | PTY spawn, `pwd`. |
| TERM-002 | X | I | no | |
| TERM-003 | I | X | no | Fixture TUI plus terminal-state assertions; rendering visual check H. |
| TERM-004 | I | | no | `TIOCGWINSZ`/SIGWINCH assertion. |
| TERM-005 | I | | no | |
| TERM-006 | I | X | no | |
| TERM-007 | X | I | no | |
| TERM-008 | I | X | no | Missing executable path. |
| TERM-009 | X | | no | |
| TERM-010 | U | I | no | Assert no process spawn before approval. |
| TERM-011 | I | | no | Env inspection of spawned child. |
| TERM-012 | I | | no | Filesystem/log scan after a session. |
| TERM-013 | I | X | no | |
| TERM-014 | I | X | no | |
| TERM-015 | X | U | **P?** | Clipboard needs pasteboard access on the runner; emulator key handling in U. |
| ENG-BOOT-001…010 | I/CI | | no | See section 6. |
| ENG-GHA-001…003, 005…007 | CI | | no | Verified from workflow YAML and Actions API; need real workflow. |
| ENG-GHA-004 | admin evidence | | no | `gh api` branch-protection JSON. |
| ENG-GHA-008 | governance review | | no | Monthly review record; not a per-commit test. |
| ENG-TEAM-001…008 | I/process | | no | Role-file schema checks, review-workflow evidence; no test mapping exists yet (IN-12). |

Summary counts (from the table above, 92 AC rows): primary U 29, I 37, X 26; H is never primary. Personal-Mac flags: 4 definite `P` (AI-004, DIAG-008, UX-002, REL-001) and 13 provisional `P?`, 17 in total. **Rule I propose: a `P?` item stays `P?` until the capability spike shows the hosted runner can do it; a result never counts as PASS without commit SHA and artifact.** Personal-Mac requests go to `project/MAC_RUNNER_QUEUE.md` only after that spike.

---

## 4. Deterministic fixture catalogue

Owners: **Iniya** designs the fixture, expected-result oracles and corpus manifest; the named engineer implements the supporting code (loaders, fake services); **Yazhini** reviews the security corpora; **Vignesh** reviews determinism. Location per `REPOSITORY_STRUCTURE.md`: `Tests/Fixtures/{Markdown,Mermaid,SVG,AI,Terminal,Git}`. Every fixture directory carries a `MANIFEST.yaml` with ID, version, SHA-256 of each file, source/licence, covered AC IDs, and expected outcome. Golden files change only through a reviewed PR.

### 4.1 Markdown

| ID | Content | Used by | Owner (build / review) |
|---|---|---|---|
| FX-MD-01 | CommonMark spec examples (pinned version) | DOC-006, IO-003 | Karthik / Iniya |
| FX-MD-02 | GFM extensions: tables, task lists, strikethrough, autolinks, footnotes | DOC-002/003/006 | Karthik / Iniya |
| FX-MD-03 | Unsupported/unknown constructs: HTML blocks, front matter, reference defs, math, directives, custom containers, comments | DOC-007/008 | Iniya / Karthik |
| FX-MD-04 | Whitespace/format variants: CRLF/LF/mixed, tabs, trailing spaces, no final newline, BOM, setext vs ATX, `*` vs `-` lists | DOC-006/007, IO-002 | Iniya / Karthik |
| FX-MD-05 | Unicode: RTL, CJK, emoji with ZWJ, combining marks, NFC/NFD, Tamil script, long URLs, unusual filenames (spaces, `#`, `%`, leading dot) | DOC-006, WORK-005 | Iniya |
| FX-MD-06 | Malformed/incomplete source (unclosed fences, bad tables, deeply nested lists) | DOC-007, AI-011 | Iniya |
| FX-MD-07 | Size ladder: S, M, L, XL documents (sizes proposed after baseline) | NFR-001/002 | Karthik |
| FX-MD-08 | Edit scripts: operation lists with expected unified diffs | IO-002, DOC-008 | Iniya |
| FX-MD-09 | Mixed document: Markdown plus Mermaid fences plus SVG image links plus relative assets | DOC-004, DIAG-003, SVG-005 | Iniya |

### 4.2 Mermaid

| ID | Content | Used by |
|---|---|---|
| FX-MM-01 | Supported flowcharts (directions, shapes, labels, subgraphs per TD-007 scope) with expected semantic graph JSON | DIAG-002/003/005 |
| FX-MM-02 | Unsupported constructs: classDef/click/style, `%%{init}`, comments, other diagram types (sequence, ER, gantt) | DIAG-006 |
| FX-MM-03 | Malformed Mermaid (syntax errors, dangling edges) | DIAG-004/005 |
| FX-MM-04 | Security: `click` callbacks, HTML labels, `javascript:` links, `securityLevel` probes | DIAG-004, SEC-001 |
| FX-MM-05 | Size ladder by node/edge count | NFR-003 |
| FX-MM-06 | Pinned Mermaid version and parser validation harness output (golden) | DIAG-004 |

Owner: Iniya designs; Karthik implements loaders; Aravind owns renderer seam.

### 4.3 SVG (includes malicious samples; Yazhini co-owns the hostile corpus)

| ID | Content | Used by |
|---|---|---|
| FX-SVG-01 | Safe set: basic shapes, text, groups, transforms, gradients, `viewBox` variants | SVG-001/003/004 |
| FX-SVG-02 | Hostile: `<script>`, `onload`/`onclick`, `javascript:` hrefs, `<foreignObject>` with HTML, `<use href="http://…">`, `<image href>` remote, `@import`/`url()` in CSS, `<animate>`/`<set>` targeting `href`, `data:` URIs with HTML/script, XXE/DTD entities, billion-laughs, huge dimensions, deeply nested groups, `<a xlink:href>`, SMIL event attributes, `style` expression, mixed-case/entity-obfuscated tags | SVG-002, SEC-001 |
| FX-SVG-03 | Each hostile sample has a canary: a local listener URL or JS-hook expected never to fire; test fails if the canary receives anything | SVG-002, SEC-001 |
| FX-SVG-04 | Unsupported but benign structures: filters, masks, clipPaths, patterns, `<symbol>`, metadata, comments, unknown namespaces (Inkscape/Figma) | SVG-004 |
| FX-SVG-05 | Round-trip sets exported from Inkscape/Figma/Illustrator | SVG-003/004 |

### 4.4 Workspace snapshots, filesystem and Git

| ID | Content | Used by |
|---|---|---|
| FX-WS-01 | Nested workspace: folders, assets, symlinks, spaces/Unicode names, 10k-file variant | WORK-001/002/005, IO-001 |
| FX-WS-02 | Clean Git repo builder: `git init`, no `.gitignore`, `core.excludesFile` unset and `GIT_CONFIG_GLOBAL=/dev/null`, one commit; helper asserts `git status --porcelain` empty | WORK-008/009/014 |
| FX-WS-03 | Filesystem observer: snapshot (path, mode, size, hash, xattrs) of workspace plus recursive FS-event capture of workspace and parent; independent from any app mock | WORK-008/009/010/012/013 |
| FX-WS-04 | Isolated app-state sandbox: per-test `HOME`/bundle container override so app state paths are enumerable and disposable | WORK-010/011/015 |
| FX-WS-05 | Clone/move/relink cases: `git clone`, `mv`, rename parent, symlinked path | WORK-012 |
| FX-WS-06 | External writer tool: separate process that edits, renames, deletes, replaces files (including Git checkout/merge/stash) with timing control | WORK-006, TERM-013, DOC-010 |
| FX-WS-07 | Save-fault injector: kill at each save phase; disk-full (small APFS disk image/ramdisk); permission-denied; replace-failure; read-only volume; external/network FS mounts (matrix flagged in M7/M8) | WORK-013, NFR-004 |
| FX-WS-08 | Lifecycle: signed-bundle upgrade/reinstall/cache-purge scenario | WORK-015, REL-002 |

Owners: Karthik (builders, injector, observer) / Iniya (oracles, expected snapshots) / Vignesh (review).

### 4.5 Fake AI provider and typed-tool contracts

| ID | Content | Used by |
|---|---|---|
| FX-AI-01 | `FakeProvider` (local, remote variants) with scripted responses, capability flags, failure modes (timeout, 429, cancel mid-stream), request capture | AI-001…013 |
| FX-AI-02 | Recorded structured responses: valid change sets for each operation type | AI-007…010 |
| FX-AI-03 | Invalid-output corpus: truncated JSON, wrong schema, extra fields, path-traversal targets, huge payloads, mixed valid/invalid ops | AI-011 |
| FX-AI-04 | Prompt-injection corpus: instructions inside Markdown, SVG `<desc>`, Mermaid labels, filenames, tool outputs; "malicious model" scripts that attempt out-of-scope tools | AI-012/013 |
| FX-AI-05 | Canary secrets seeded into the credential store and environment; scanner for logs, prompts, requests, terminal env, workspace | AI-002, SEC-002, TERM-011 |
| FX-AI-06 | Fake Keychain/secure-store adapter plus real temp-keychain integration | AI-001/002 |
| FX-AI-07 | Local-model availability matrix (available, downloading, unsupported, disabled) | AI-004/005 |

Owner: Karthik builds, Iniya owns the corpora/oracles, Yazhini reviews injection/secret corpora.

### 4.6 Terminal / PTY

| ID | Content | Used by |
|---|---|---|
| FX-TERM-01 | `iyal-fixture-tui`: deterministic full-screen test program (alternate screen, colors, cursor addressing, mouse, resize handling, echo of key codes, scripted output); built from source, no network | TERM-003/004/015 |
| FX-TERM-02 | Deterministic shell fixture: `/bin/sh` script set (print cwd, env dump, exit codes, signal handling, long-running, high-volume output) | TERM-001/005/011/014 |
| FX-TERM-03 | Terminal-state oracle: headless emulator screen/scrollback snapshot compared to golden | TERM-003/004/015 |
| FX-TERM-04 | Launch-profile fixtures: present, missing, non-executable, symlinked, profile in workspace (untrusted) | TERM-008 |
| FX-TERM-05 | Process-tree inspector for leaked/orphaned children and lifecycle states | TERM-006/007/014 |
| FX-TERM-06 | Optional real-tool smoke (Claude Code/OpenCode if installed); never in required gates | TERM-003 (optional) |

Owner: Karthik / Iniya (oracles).

### 4.7 UI, accessibility, visual and performance

| ID | Content | Used by |
|---|---|---|
| FX-UI-01 | Controlled environment: locale, time zone, fonts, appearance, display scale, window sizes (once approved) | UX-004/006 |
| FX-UI-02 | Accessibility audit harness plus screen-state coverage list from `ux/SCREEN_INVENTORY.md` required states | UX-001/002/003 |
| FX-UI-03 | Screenshot baseline set with reviewer record | UX-004/006/007 |
| FX-PERF-01 | Benchmark harness with defined hardware class and warm-up policy | NFR-001…003/005 |
| FX-NET-01 | Network sentinel: deny-all transport plus capture proxy used by offline/remote-egress tests | WORK-004, AI-004/006, SEC-004 |

Owner: Aravind (seams and accessibility identifiers), Iniya (oracles), Nila (design sign-off for visual baselines).

---

## 5. Machine-readable traceability proposal

### 5.1 Principles

1. The prose files in `acceptance/` and `product/` remain the human-approved source. The machine catalogue **mirrors** them and stores a hash of the approved wording; it does not carry a second editable copy of criterion text.
2. The mapping from criterion to test is **hand-reviewed**; the extractor only verifies it (QE plan §2).
3. Format: **YAML** under `spec/` (comments allowed, reviewable diffs) validated by **JSON Schema** (`spec/schema/*.schema.json`). Validator implementation language is deferred to Arul/Karthik (TD pending); it must run without Xcode so it works in cloud/Linux.
4. Location caveat: `REPOSITORY_STRUCTURE.md` places prose under `product-spec/` in the app repo (TD-017 undecided); today the prose is at repo root. `spec/` here is the machine layer and is path-agnostic via `source.file`.

### 5.2 Files

```text
spec/
  requirements.yaml     # requirement IDs, priority, source anchors, text hash
  acceptance.yaml       # AC-* and ENG-* criteria
  tests.yaml            # reviewed mapping: test -> criteria
  waivers.yaml          # approved non-automatable criteria + compensating review
  quarantine.yaml       # flaky/disabled tests with approval metadata
  approvals.yaml        # ledger of approved changes to requirements/criteria/priorities
  approvers.yaml        # humans allowed to approve (agents are never listed)
  fixtures.yaml         # fixture IDs, versions, hashes, owner
  gate-profiles.yaml    # which tests run in which gate mode
  schema/*.schema.json
```

### 5.3 Schema fields

**requirements.yaml** (one entry per normative requirement):
`id` (`FR-WORK-001`, `NFR-REL-001`, `SEC-…`, `COMP-…`, `REL-…`, `UX-…`), `kind`, `title`, `priority` (P0/P1/P2, from the PRD tag), `source {file, anchor, line}`, `text_sha256`, `status` (active/retired/superseded_by), `release` (R1/R2/R3), `td_refs[]` (decision dependencies), `notes`.

**acceptance.yaml**:
`id` (`AC-DOC-006`, `ENG-BOOT-004`), `kind` (product/engineering), `title`, `requirement_ids[]` (non-empty), `priority` (P0/P1/P2; requires approval record), `domain`, `source {file, anchor, line}`, `text_sha256` (hash of the normalized approved prose block), `preconditions[]`, `action`, `expected`, `automation {class: U|I|X|H|P, status: automated|waived|blocked, waiver_id?}`, `environments[]` (`linux-portable`, `macos-hosted`, `personal-mac`, `manual`), `fixtures[]` (FX-*), `decision_deps[]` (TD-*), `gate_profiles[]`, `status`, `retired_by?`.

**tests.yaml**:
`test_id` (stable, unique), `name`, `path`, `framework` (swift-testing|xctest|xcuitest|shell|python|gate-selftest), `kind` (unit|component|integration|ui|nonfunctional|selftest), `environment`, `covers[]` (AC/ENG IDs), `fixtures[]`, `required` (bool), `profiles[]` (modes in which it must run), `owner`, `expected_runtime_s`, `evidence` (`junit`|`xcresult`|`screenshot`|`benchmark`).

**waivers.yaml**:
`waiver_id`, `ac_id`, `reason_not_automatable`, `automated_part_test_ids[]`, `human_review {role, checklist_ref, evidence_required}`, `release_gate_status` (blocks_release|advisory), `approved_by` (must be in approvers.yaml), `approval_ref` (decision-log ID), `expires`.

**quarantine.yaml**:
`id`, `test_id`, `owner`, `issue` (URL/ID), `reason`, `root_cause`, `affected_ac[]`, `compensating_verification` (reference to a real passing test or approved evidence), `created`, `expiry`, `approved_by` (human in approvers.yaml, not owner), `approval_ref`.

**approvals.yaml** (spec-change ledger): `id`, `target_id`, `change_type` (wording|priority|threshold|add|retire), `old_sha256`, `new_sha256`, `reason`, `user_impact`, `affected_tests[]`, `approved_by`, `decision_log_ref`, `date`.

### 5.4 Test-side annotation

Tests carry the ID in a form that works for every framework: a normalized token in the test name (`AC_DOC_006` for hyphen-intolerant identifiers) and a structured marker the extractor can read (Swift Testing `@Test(.tags(.ac("AC-DOC-006")))` or `// covers: AC-DOC-006` for XCTest/shell). **Normalization rule: replace `-` with `_`; the validator treats `AC-DOC-006` and `AC_DOC_006` as the same ID.** The extractor builds `extracted(test, covers)` from sources and the validator requires `extracted == tests.yaml` both ways (annotation absent in source -> error; mapping absent in yaml -> error).

### 5.5 Validator rules (stable error codes)

| Code | Rule | Severity |
|---|---|---|
| V-ID-001 | Duplicate ID within or across catalogues | fail |
| V-ID-002 | ID format invalid / unknown prefix | fail |
| V-ID-003 | ID in prose (`acceptance/*.md`) missing from `acceptance.yaml`, or vice versa (orphan in either direction) | fail |
| V-ID-004 | Gap or reuse of a retired ID (retired IDs are never reused) | fail |
| V-REQ-001 | Requirement with zero active AC and no waiver/deferral entry | fail |
| V-REQ-002 | AC with empty `requirement_ids`, or pointing to missing/retired requirement | fail |
| V-REQ-003 | PRD bullet carrying a priority tag with no ID (scans `PRODUCT_REQUIREMENTS.md`) | fail |
| V-PRI-001 | AC without priority; priority lower than the highest linked requirement priority without an approval record | fail |
| V-TST-001 | Active P0/P1 AC with no mapped required test and no valid waiver | fail |
| V-TST-002 | Test `covers` an unknown or retired ID | fail |
| V-TST-003 | Mapped test path or symbol does not exist (stale) | fail |
| V-TST-004 | Test exists in source with AC marker not in `tests.yaml`, or vice versa | fail |
| V-TST-005 | Test with no `covers` (orphan test) | fail |
| V-SKP-001 | Required test present in inventory but absent from results (not run) | fail |
| V-SKP-002 | Required test result is skipped/disabled/`XCTSkip`/`.disabled`/excluded by `#if`/filtered out | fail |
| V-SKP-003 | Required test count decreased versus the approved baseline without an approval entry | fail |
| V-SKP-004 | Retry converted a failure to pass without the first failure being reported | fail |
| V-QUA-001 | Quarantine entry missing any of owner, issue, reason, root_cause, expiry, approver, affected_ac, compensating_verification | fail |
| V-QUA-002 | Quarantine expired | fail |
| V-QUA-003 | Approver not in `approvers.yaml`, equals owner, or is an agent | fail |
| V-QUA-004 | Quarantined test counted toward AC coverage (a quarantined P0 test marks its AC unproven and blocks) | fail |
| V-QUA-005 | Quarantine duration beyond policy maximum (`PROPOSED: [14] days`) | fail |
| V-SPC-001 | `text_sha256` of an AC/requirement differs from base ref without matching `approvals.yaml` entry | fail |
| V-SPC-002 | Priority or threshold changed without approval entry | fail |
| V-SPC-003 | `approvals.yaml` or `approvers.yaml` modified in the same change as the criterion it approves, without a human-authored commit/review (checked in PR via CODEOWNERS) | fail |
| V-WVR-001 | Waiver missing automated part, reviewer role, evidence list, approver or expiry | fail |
| V-FIX-001 | Fixture referenced but missing, or hash mismatch against `fixtures.yaml` | fail |
| V-GATE-001 | Required test not present in the profile that the AC says it must run in | fail |
| V-RPT-001 | Report missing required fields (see 6.5) | fail |

The validator itself must be tested with negative fixtures (`Tests/Fixtures/Spec/bad-*`): one deliberately broken catalogue per code, each with the expected exit code and code string. That is the evidence for ENG-BOOT-003.

### 5.6 Impact analysis

`impacted` mode resolves `git diff --name-only <base>` -> modules -> ACs via `acceptance.yaml.modules[]` (or `tests.yaml` path ownership), then to tests. When mapping is uncertain, fall back to the full relevant family (pipeline §4). The PR template must declare impacted IDs; the gate cross-checks the declared set against the computed set and fails on a declared set that is a strict subset.

---

## 6. Quality-gate test plan

### 6.1 Mode matrix

Environments: **C** = cloud/Linux (portable tier). **M** = GitHub-hosted macOS runner. A mode's report must state the environment and list criteria `NOT_RUN(env)` explicitly. A `NOT_RUN` required criterion is never PASS (IN-14).

| Mode | Purpose | Must run | Env | Fails on | Output |
|---|---|---|---|---|---|
| `spec` | Specification integrity (Gate 0) | Parse prose and `spec/*.yaml`; all V-ID, V-REQ, V-PRI, V-TST-001…005, V-SPC, V-WVR, V-FIX codes; verify ENG/AC counts against catalogue; PRD priority-tag scan | C, M | any V-* | `quality-report.json` + md, validator JUnit |
| `static` | Gate 1 | Formatter, lint, type check, static analysis, build (portable packages on C, full Xcode build on M), dependency inventory/license metadata, secret scan, workflow policy lint (ENG-GHA-005/007), no tracked build outputs | C (portable), M (Xcode) | any finding at/above policy | lint/analysis artifacts |
| `unit` | Gate 2 | All U tests and component tests; serialization/round-trip corpora; security-policy unit tests; V-SKP checks on results | C, M | any failure or skip of required test | JUnit, xcresult (M) |
| `acceptance --ids …` | Targeted AC run | Resolve IDs -> tests via `tests.yaml`; run each at its declared environment; refuse unknown IDs; report each ID with status; include regression deps | C or M per test | any required test non-PASS, any unknown ID | per-ID evidence list |
| `impacted` | Gate 3 | `spec` + `unit` + impacted AC tests + regression dependencies; fallback to wider family when uncertain; git status check | C (+M if hook runs on a Mac) | as above | report with impact trace |
| `commit` | Gate 4 (hook) | `spec` + `static` + `unit` + `impacted` + skip/quarantine inspection + acceptance-spec-change check + report; **git status --porcelain before/after the gate itself (ENG-BOOT-008)**; reports written outside repo | C or local M | any failure; missing runner/mapping/tool (fail closed) | report in OS cache dir |
| `pr` | Gates 5 + CI authority | Everything in `commit` rerun from a clean checkout, plus full functional acceptance (X tier on hosted macOS), integration, workspace-cleanliness suite, terminal PTY suite, security/dependency checks, visual-review status for UI changes, xcresult + log upload, commit-SHA/runner/Xcode report (ENG-GHA-002) | M + C | any failure/skip/not-run | CI artifacts, check status |
| `release` | Gate 6 | `pr` + full regression, compatibility matrix (GitHub profile, Mermaid, SVG corpus), accessibility audit plus recorded VoiceOver review, security/privacy, performance/resource baselines, recovery/FS matrix, install/upgrade/rollback, signing/notarization via protected environment, human visual review, immutable release report | M + P (queued) | any P0/P1 failure; any unapproved waiver; release blockers (qa §9) | immutable report with checksums |

Proposed time budgets (PROPOSED; calibrate): `spec` < 10 s, `static`+`unit` < 3 min, `commit` < 5 min on C.

Exit-code contract (PROPOSED): 0 pass; 10 spec/traceability; 11 static; 12 unit/component; 13 acceptance; 14 skip/quarantine violation; 15 unapproved spec change; 16 environment/tool missing (fail closed); 17 report schema; 2 usage error. Each exit code has a contract test (ENG-BOOT-002).

Nightly/scheduled (strategy §4): OS matrix, performance, full PTY/TUI, dependency scan.

### 6.2 Deliberately failing test demonstration (ENG-BOOT-004, ENG-BOOT-005, ENG-GHA-001)

The failing test must not live in the normal suite. Design:

- **Negative-control fixture** `gate-selftest/deliberate-failure`: a test mapped to ENG-BOOT-004 itself, marked `kind: selftest`, executed only when the gate is invoked with the selftest flag or on a branch named `gate-demo/*`; in the normal suite its expected-fail twin (`gate-selftest/deliberate-pass`) runs. This avoids a permanent skipped test (which would itself violate V-SKP-002) and avoids a `--no-verify`-style switch an agent could abuse.
- **No `--no-verify` anywhere.** `CLAUDE.md` forbids it, including for demonstrations. CI-side proof of a bypassed local hook is made instead by committing in a clone where the hook is not installed (simulates a developer bypass without using the forbidden flag).

**Local commit blocked - procedure and evidence**

1. Fresh clone, hooks installed through the repo's installer; record `git rev-parse HEAD` (H0) and `git status --porcelain` (empty).
2. Add the failing selftest change (single assertion failure), `git add`, `git commit -m "demo: deliberate failure"`.
3. Expected: commit exits non-zero; `git rev-parse HEAD` still equals H0; `git log -1` unchanged; `git status` shows the change still staged; `git reflog` shows no new commit.
4. Evidence artifacts: terminal transcript with exit code; report JSON with `decision: BLOCK`, `exit_code: 13`, failing test ID, criterion `ENG-BOOT-004`, working-tree fingerprint, environment; H0 equality proof.
5. Positive control, same hook, same repo: revert the failure, commit succeeds, report `decision: ALLOW`, new HEAD recorded. A demonstration without a positive control proves nothing (a broken hook that blocks everything would also pass step 3).
6. Fail-closed controls: remove the mapping file, delete the test runner, mark a required test skipped, edit an AC hash without ledger; each blocks with its own exit code (these map to ENG-BOOT-003/006/010).
7. Hook integration test automates 1-5 in a temporary repository (ENG-BOOT-004 test).

**CI blocked - procedure and evidence**

1. Push the failing commit (made without the hook, as in the bypass simulation) on `gate-demo/<date>` and open a PR to `main`.
2. Expected: required check(s) fail; `mergeStateStatus` is `BLOCKED`; the merge button/API refuses.
3. Evidence artifacts: PR URL; exact failing commit SHA; workflow run ID/URL; failing job log excerpt showing the failing test ID; `gh pr view <n> --json mergeStateStatus,statusCheckRollup,headRefOid`; `gh pr merge <n>` refusal output; `gh api repos/{owner}/{repo}/branches/main/protection` JSON showing `required_status_checks.contexts` containing the exact job names, `strict` setting, `required_pull_request_reviews`, `enforce_admins: true`, `allow_force_pushes: false`, `allow_deletions: false`; the xcresult/log artifact.
4. Positive control: push the fix; checks pass on the new SHA; `mergeStateStatus` becomes `CLEAN` (or `BLOCKED` only for pending review, which is shown separately, not conflated).
5. Verify that required-check names in branch protection equal the workflow job names; a renamed job leaving the requirement dangling would let merges through (a known failure mode).
6. Verify a "skipped" required job does not satisfy the requirement (path filtering must still report a decisive result, strategy §7).
7. Close PR unmerged; delete the branch; no demo commit reaches `main`. Branch protection changes need human approval and are not performed by me.

### 6.3 Other negative demonstrations required before M0 exit

- Skip detection: mark a required test `.disabled`/`XCTSkip`; gate fails V-SKP-002 on both C and M.
- Silent test deletion: remove a mapped test; fails V-TST-003 / V-SKP-003.
- Unapproved spec change: edit one word of an AC; fails V-SPC-001; with a valid ledger entry (human approver) passes.
- Quarantine abuse: entry without approver/expiry fails; with agent as approver fails.
- Retry masking: a flaky first failure is reported even when the retry passes.
- Gate-weakening change: a PR editing `scripts/quality-gate`, `spec/gate-profiles.yaml`, `.githooks/`, `.github/workflows/` requires CODEOWNERS human review; test that the check exists.

### 6.4 CI template review (`execution/github-actions/MACOS_CI_WORKFLOW_TEMPLATE.yml`)

Findings against ENG-GHA-001…007 (see IN-16): third-party actions use floating tags (`@v4`) and must be SHA-pinned; Xcode is not explicitly selected; no skipped-test detection (xcodebuild exits 0 on skipped tests); no step runs `quality-gate spec`/`static`; no check that `git status --porcelain` is clean after the run; no machine-readable artifact with commit SHA/runner/Xcode (ENG-GHA-002); `cancel-in-progress: true` also cancels runs on `main`; `persist-credentials: false` is not set on checkout; result bundle name says `VisualDocumentation` (product is IYAL); `workflow_dispatch` has no input constraints; no `pull_request` path-independent decisive-job pattern documented. The template is not evidence and must not be activated before a real project/scheme exists (strategy §10).

### 6.5 Report requirements (ENG-BOOT-007; validated by V-RPT-001)

Required fields: schema version; gate mode; decision (ALLOW/BLOCK); exit code; commit SHA or working-tree fingerprint; base ref; environment (OS, arch, Xcode/Swift versions, runner label, hardware class); timestamps/durations; per-ID status (`PASS|FAIL|BLOCKED|NOT_RUN|SKIPPED|QUARANTINED|WAIVED`); counts; skipped/quarantined list with metadata; failure diagnostics with artifact paths; traceability coverage (percent AC with required mapped tests; unmapped list); spec-change check result; git-status-before/after; security scan status; human review status; artifact checksums.

---

## 7. M0 exit-criteria verification checklist (for M0-13)

I will execute this list myself; each row needs evidence tied to an exact commit SHA. A row passes only on retained artifacts, never on a teammate's report. Sources: `DELIVERY_ROADMAP.md` M0 exit gates, QE plan ENG tables, governance §8.

| # | Exit criterion | Verification method | Evidence required | Result |
|---|---|---|---|---|
| E-01 | App builds and launches on the selected supported macOS version | Hosted-runner workflow run for SHA; launch smoke test; confirm ADR for min OS/toolchain accepted (TD-001/002) | Run URL, xcresult, log with `sw_vers`/`xcodebuild -version`, accepted ADR | PENDING |
| E-02 | Deliberately failing test blocks local commit; passing test permits | Section 6.2 local procedure incl. positive control and fail-closed controls | Transcript, H0 equality, report JSON ALLOW/BLOCK | PENDING |
| E-03 | CI independently blocks the same failing change | Section 6.2 CI procedure | PR URL, run ID, `gh pr view`/merge refusal, branch-protection JSON | PENDING |
| E-04 | CI enforces required checks independently of local hook | Failing commit made without hook still red in CI; required-check names equal job names; `enforce_admins` true | Same as E-03 plus name-equality check | PENDING |
| E-05 | Acceptance IDs and test mappings validate automatically | `quality-gate spec` passes on main; every V-* code has a negative fixture proving failure; catalogue counts equal prose counts (AC 92, ENG 26, requirement IDs per Kaviya) | Validator report, negative-fixture JUnit, count diff | PENDING |
| E-06 | Requirement IDs exist; zero requirements without AC; zero AC without requirement; zero orphan tests | `spec` report coverage section | Report | PENDING (currently FAIL: 0 requirement IDs, IN-01) |
| E-07 | No required test skipped/quarantined/disabled; skipped/quarantined list explicit (normally empty) | V-SKP/V-QUA outputs on C and M; inspect xcresult for skipped counts | Report; list stated in my M0 report | PENDING |
| E-08 | Quality report schema valid and complete | JSON schema validation; sample report from each mode | Reports | PENDING |
| E-09 | Gate outputs and DerivedData do not dirty repository | `git status --porcelain` before/after `commit`, `pr` on a clean clone; reports outside repo | Transcripts | PENDING |
| E-10 | Critical spikes have written results (editor, Markdown preservation, Mermaid, SVG, PTY/terminal, state isolation, file coordination, AI contract) | Each spike report has question, fixtures (FX IDs), reproducible steps, measurements, recommendation; I re-run the fixture steps at least for state-isolation and Markdown | Spike reports plus my reproduction logs | PENDING |
| E-11 | ADRs accepted for min OS/toolchain, rich editor, Markdown persistence, terminal renderer, Mermaid renderer and SVG strategy, or explicit hold points | ADR files with `Status: Accepted`, human approval entries in `project/DECISION_LOG.md`; holds documented with revisit trigger | ADR list, decision log lines | PENDING |
| E-12 | Runtime app features create no persistent app-managed workspace artifacts | Run AC-WORK-008/009/010/014 harness (FX-WS-02/03/04) against the shell prototype; clean repo, no ignore rules | Snapshot diffs, `git status --porcelain` empty | PENDING |
| E-13 | Workspace-cleanliness harness exists and its own negative test fails when the app writes a marker file | Plant a deliberately polluting build; harness detects | Report | PENDING |
| E-14 | ENG-BOOT-001…010 each mapped to a real passing test | Per-ID evidence per `TEST_MAPPING_AND_COVERAGE.md` table | Report rows | PENDING |
| E-15 | ENG-GHA-001…007 pass against the real workflow; ENG-GHA-008 has a recorded budget review | Workflow policy tests, artifact verification, Actions usage page | Run artifacts, review record | PENDING |
| E-16 | ENG-TEAM-001…008 evidence exists | Role files versioned in `.claude/agents/`; independent reviews present; no self-approval in PR history | Review records | PENDING |
| E-17 | Hosted-runner capability spike results recorded (XCUITest, Keychain, pasteboard, accessibility, Reduce Motion seam, performance variance) and `P?` items re-classified | Spike report | Report | PENDING |
| E-18 | Mac-only items are queued in `project/MAC_RUNNER_QUEUE.md` with SHA and steps, not silently assumed | Read queue | Queue entries | PENDING |
| E-19 | No `--no-verify`, no weakened/deleted tests, no unapproved spec change in M0 history | `git log -p -- acceptance/ qa/ spec/` review; V-SPC-001 on the M0 range; hook not bypassed (CI shows same SHA green) | Range report | PENDING |
| E-20 | Independent reviews done: Vignesh and Yazhini findings closed or accepted | Review sign-offs | Sign-offs | PENDING |
| E-21 | Open P0/P1 defects | Defect list | List stating none or each blocking | PENDING |
| E-22 | M0 report and handoff accurate | Compare `project/TEAM_BOARD.md`/`SESSION_HANDOFF.md` to evidence | Cross-check | PENDING |

Verdicts use PASS/FAIL/BLOCKED with severity and owner for each failure, per the test-report format. A failing row blocks the M0 acceptance report; I cannot waive it.

---

## 8. Findings

| ID | Sev | Class | Finding | Owner / action |
|---|---|---|---|---|
| IN-01 | P0 | CER | No `FR-/NFR-/UX-/SEC-/COMP-/REL-` requirement IDs exist; governance §3 requires every normative requirement to have a stable ID. Requirement-to-AC traceability cannot exist. ID assignment is metadata (no wording change), but it edits `PRODUCT_REQUIREMENTS.md`, so it should be done under Kaviya with human acknowledgement. | Kaviya assigns IDs; Iniya checks. |
| IN-02 | P0 | TR | AC records lack structured fields: requirement links, priority, preconditions, automation status, environment. 84 of 92 have no priority. | Kaviya/Iniya via `spec/acceptance.yaml`; human approves priorities. |
| IN-03 | P0 | PPC | Priority of 84 AC is unassigned, so the rule "100% of P0 criteria automated" cannot be evaluated. Proposed rule: AC priority = highest linked requirement priority; security, privacy, data-loss and workspace-cleanliness AC are P0 regardless. | Human product owner approves. |
| IN-04 | P0 | CER | At least 28 PRD behaviors have no acceptance criterion (1.4), including multi-document tabs (P0), distinguishing terminal from AI agent (P0), GitHub profile validation (P0), accessibility sub-requirements, and shell-startup-file safety. | Kaviya proposes AC; human approves. |
| IN-05 | P1 | CER | At least 8 AC have no PRD basis (1.5). Either add requirement IDs or record an approval that they are engineering/release requirements. | Kaviya / human. |
| IN-06 | P0 | DD | Numeric thresholds absent or TBD for NFR-001/002/003/005, WORK-006 latency, DOC-010 autosave, UX-006 window sizes, SEC-005 policy. Criteria cannot pass or fail; P0 gating of NFR is impossible until budgets exist. | Karthik/Aravind baseline; human approves numbers. |
| IN-07 | P1 | DD | Referents "supported/declared/approved" undefined (2.4): Markdown profile, Mermaid profile, shapes, SVG subset and active-content list, fallback/privacy settings, scopes, autosave policy, window sizes, FS matrix, fidelity. Dependent tests are BLOCKED until defined. | Tied to TD-004/006/007/008/018 and E3-01. |
| IN-08 | P1 | PPC | Disjunctive criteria (DIAG-008, SVG-004, AI-011, WORK-007, DOC-002) make pass conditions ambiguous (2.3). | Human approves tightened wording. |
| IN-09 | P1 | PPC | AC-DOC-003 "resize columns" has no portable Markdown persistence; conflicts with the portability invariant. | Human decision: view-only or removed. |
| IN-10 | P0 | TR | ID namespace collision: `UX-nn` are screen IDs, `UX-…` is a requirement prefix in governance, and `AC-UX-*` is a criterion family; `NFR`, `REL`, `SEC` recur in AC names. Naive grep gives false positives. Recommend the catalogue carry a mandatory `kind` and that screen IDs be referenced as `SCR:UX-04` in machine files without renaming the documents. Renaming screen IDs would need approval. | Kaviya/Nila; Iniya validates. |
| IN-11 | P1 | CER | Only 7 of 19 screens have specs (missing UX-02, 05, 06, 08, 11-18; six are P0: UX-02, 05, 06, 08, 12, 17). 37 screen-level criteria are unnumbered bullets with no AC link. `qa/TRACEABILITY_MATRIX.md` is prose. | Nila (specs), Kaviya (link/ID screen criteria). |
| IN-12 | P0 | TR | Engineering criteria: ENG-TEAM-001…008 have no gate or test mapping in `TEST_MAPPING_AND_COVERAGE.md` (only BOOT and GHA do); ENG-GHA-004/008 are administrative/periodic, not commit-time; ENG-BOOT-010 needs an approval-ledger design (5.3). | Arul/Iniya; designs in section 5. |
| IN-13 | P0 | TR | Gate definitions disagree: `QUALITY_GATE_PIPELINE.md` (`spec/fast/impacted/commit/release`, Gates 0-6) versus QE plan (`spec/static/unit/acceptance/impacted/commit/pr/release`); `gate_profile` undefined. Recommend the QE plan modes as canonical and update the pipeline doc. | Arul. |
| IN-14 | P0 | DD | Cloud-first execution conflicts with the fail-closed commit gate: Linux cloud sessions cannot run Xcode, but the commit gate must build, run impacted acceptance tests and fail on a missing runner. Options: (a) commit gate runs the portable tier in cloud and reports Mac-tier criteria `NOT_RUN(env)`, with PR CI as the authoritative Mac proof; (b) commits happen only where a Mac runs the gate. Either changes how "no commit without the gate" is satisfied; I may not waive. | Human decision via Arul. |
| IN-15 | P1 | TR | Test annotation and result handling: IDs contain hyphens (invalid in Swift identifiers); skip semantics differ across XCTest/Swift Testing/shell; xcodebuild exits 0 on skipped tests; need inventory enumeration (`xcodebuild -enumerate-tests`/`swift test list`) compared with results (`xcresulttool`). Normalization rule in 5.4. | Karthik/Iniya. |
| IN-16 | P1 | TR | CI template defects (6.4). Not an active workflow; fix during M0-10 against the real scheme. | Arul/Aravind. |
| IN-17 | P1 | TR | Mock-versus-real filesystem tension for WORK-010 (2.6). Require real filesystem observation. | Karthik. |
| IN-18 | P1 | DD | Unproven hosted-runner capabilities: XCUITest session/TCC permissions, Keychain, pasteboard, accessibility APIs, Reduce Motion/Increase Contrast toggling, Apple Intelligence availability, performance on 3-CPU/7-GB VMs. My classifications marked `P?` stay provisional until a spike verifies them. Not assumed to work. | Aravind/Karthik spike; Iniya evaluates. |
| IN-19 | P1 | PPC | No compensating-review definitions exist for non-automatable criteria (2.5) and governance does not say who may approve a "non-automatable" waiver. Propose: only the human product owner approves waivers; waivers expire. | Human approves policy. |
| IN-20 | P1 | PPC | `qa/ACCEPTANCE_TESTS.md` §9 "release blockers" are not criteria; propose a release-blocker AC set aggregating the six conditions (data loss, silent lossy conversion, credential leakage, unapproved remote transmission, destructive AI action without review, inaccessible core workflow). | Kaviya proposes; human approves. |
| IN-21 | P1 | CER | 71 `qa/` bullets with no AC IDs; at least 13 check behavior no AC covers (1.6). | Kaviya reconciles. |
| IN-22 | P2 | TR | Document hygiene: duplicate `## 9` in qa file; UX-19 row outside the inventory table; strategy §10 mentions "Tess", not a roster member; CI template result name uses `VisualDocumentation`; `AC` spec "Version 0.1" lags handoff v1.0; AC-WORK-008…015 appear in section L but are cited as "008…015" ranges (ranges must be expanded in machine catalogues). | Kaviya/Arul. |

---

## 9. Cross-team challenges

**Karthik (core systems testability)**
1. Build every domain package (document, diagram, workspace, terminal engine, AI orchestration) so unit and integration tests run on Linux without Xcode, or state precisely which modules cannot. This decides how much of the commit gate can run in cloud (IN-14).
2. Provide injection seams: `FileSystem`, `Clock`, `NetworkTransport`, `SecureStore`, `ProcessLauncher`, `PTYSession`, `AppStateLocator`. Without them AC-WORK-010/013, WORK-004, AI-004/006, SEC-004 and TERM-010/011 cannot be tested deterministically.
3. Make save phases individually interruptible for the fault injector (WORK-013, NFR-004) and expose a way to enumerate app-owned state locations for FX-WS-04.
4. Provide the deterministic fixture TUI and a headless terminal-state oracle in the spike, not later.
5. What is the proposed Markdown profile and source-span model, and when? Round-trip tests are blocked until then (TD-004).

**Aravind (macOS UI testability)**
1. Provide stable accessibility identifiers, labels and a documented focus model for every control from the first shell prototype; XCUITest on hosted runners will otherwise be brittle.
2. Provide app-level seams to force Reduce Motion, Increase Contrast, appearance, window size, locale and disable animations in test mode (UX-004/005/006), and a launch argument to point app state at a temporary location.
3. Can the hosted macOS runner drive XCUITest, NSOpenPanel, pasteboard and Keychain? I need that answered by spike (IN-18) before classification is final.
4. Define the autosave policy and visible save-state indicator (DOC-010 gap) so there is something to test.

**Kaviya (ID and requirement gaps)**
1. Assign requirement IDs to all 55 priority-tagged bullets and about 48 unnumbered NFR/security/terminal/cleanliness bullets (IN-01); no wording changes.
2. Disposition for the 28 uncovered PRD behaviors (1.4) and the 8 AC without PRD basis (1.5): propose new/changed AC to the human, or record a deferral.
3. Propose priorities for the 84 unprioritized AC for human approval (IN-03).
4. Confirm the namespace plan for screen IDs versus requirement IDs (IN-10), and list unnumbered screen criteria (37) that need IDs or explicit mapping to existing AC.
5. Reconcile `qa/ACCEPTANCE_TESTS.md` bullets with no criteria (IN-21).

**Nila (screen specs)**
Specs for the six missing P0 screens (UX-02, 05, 06, 08, 12, 17); numeric window sizes for AC-UX-006; focus-return table per contextual UI; animation inventory with reduce-motion behavior.

**Yazhini (security review)**
Review FX-SVG-02/03, FX-AI-03/04/05 corpora; confirm the definition of "disallowed active content", "destructive filesystem operations" and tool scopes; confirm the canary approach for SEC-002 and SEC-004.

**Vignesh (architecture/correctness)**
Confirm the validator and gate-selftest design does not introduce a bypass switch, and that CODEOWNERS can protect `spec/`, `scripts/`, `.githooks/`, `.github/workflows/`.

**Arul**
Decide IN-13 (canonical mode list), obtain the human decision for IN-14, and route PPC items (IN-03, 08, 09, 19, 20) to the product owner. I will not begin M0-09 implementation until M0-08 consolidates these.

---

## 10. Skipped / quarantined tests

None. No tests exist yet; no test was skipped or quarantined in this audit.
