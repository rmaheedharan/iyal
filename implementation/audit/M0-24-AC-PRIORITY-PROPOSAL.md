# M0-24 Acceptance criteria priority proposal (BASELINE-001)

**Status: PROPOSED — HUMAN APPROVAL REQUIRED**
**Author:** Kaviya (Product Manager). **Date:** 2026-12-06.
**Scope:** this file proposes only. It changes no requirement, no acceptance criterion and nothing in `spec/`. The owner decides. If approved, the owner (or Arul with the owner's written approval) adds the priorities to the approved acceptance text and shrinks `spec/baseline.toml`.

## 1. Summary for one-step approval

Part A: the 100 criteria baselined as V-PRI-001 (no stated priority).

| Proposed priority | Count | Of which: taken from the linked requirement | Of which: my judgement |
|---|---|---|---|
| P0 | 70 | 38 | 32 |
| P1 | 29 | 11 | 18 |
| P2 | 1 | 0 | 1 |
| **Total** | **100** | 49 | 51 |

Kinds: 84 product criteria and 16 engineering criteria (ENG-GHA 8, ENG-TEAM 8).

Part B: 34 other baseline entries (25 V-REQ-001, 9 V-REQ-002). Section 4 and 5 give a proposed resolution per group.

**What the owner is asked to do**
1. Approve, change or reject the priority list in section 3 (one answer for all, or list exceptions).
2. Choose a resolution for each group in sections 4 and 5.
3. Answer the four open questions in section 6.

## 2. Rules I used

1. **Floor rule.** A criterion is never lower than the highest priority of any linked requirement. The PRD defines P0 = release-blocking foundation, P1 = first usable release, P2 = later enhancement.
2. **Unspecified requirements.** 51 requirements (security, accessibility, reliability, performance, portability, terminal security, quality metrics) have no stated priority. For a criterion linked only to those, I judged:
   - **P0** when it protects user content (REL, TINT), security or privacy (SEC, TSEC), the product invariants in CLAUDE.md, or an accessibility check that REL-GATE-001 requires for a release candidate.
   - **P1** for performance, offline, visual quality, and design polish. These are needed for the first usable release but are not data-safety items.
   - **P2** for work that can wait.
3. **Raising above the floor.** In 2 cases I propose a priority higher than the linked requirement (P1 to P0) because an invariant applies: AC-AI-005 and AC-SVG-004. Each says so in its reason.
4. Engineering criteria (ENG-*) have no product requirement for the TEAM group and GHA-008. Their priorities depend on the resolution of V-REQ-002 (section 5).
5. This rule gives P0 to 70 of 100. That is a lot, but it follows from the PRD: most approved P0 requirements are release-blocking. If the owner wants fewer P0, the main candidates are the ENG-TEAM items and the REL, SEC and UX items I chose by judgement. I would not lower AC-NFR-004 (crash safety).

## 3. Proposed priority per criterion (V-PRI-001)

"Linked req. priority" is the highest stated priority among the linked requirements ("none stated" when all are unspecified).

| AC | Title | Linked requirements | Linked req. priority | Proposed | Reason |
|---|---|---|---|---|---|
| AC-AI-001 | Provider configuration | FR-AI-001, SEC-001 | P0 | **P0** | Same as the highest linked requirement (FR-AI-001 is P0). |
| AC-AI-002 | Secure credentials | FR-AI-001, SEC-001, SEC-002 | P0 | **P0** | Same as the highest linked requirement (FR-AI-001 is P0). |
| AC-AI-003 | Context visibility | FR-AI-002 | P0 | **P0** | Same as the highest linked requirement (FR-AI-002 is P0). |
| AC-AI-004 | Local model availability | FR-AI-006, SEC-003 | P1 | **P1** | Local model is a first-usable-release feature (FR-AI-006 P1); fallback safety is in AC-AI-005. |
| AC-AI-005 | Local model fallback | FR-AI-006, SEC-003, SEC-004 | P1 | **P0** | Raised above FR-AI-006 (P1): silent fallback to remote is a product invariant and a privacy default (SEC-004). |
| AC-AI-006 | Remote disclosure | FR-AI-005, SEC-004 | P0 | **P0** | Same as the highest linked requirement (FR-AI-005 is P0). |
| AC-AI-007 | Reviewable changes | FR-AI-004, QM-005 | P0 | **P0** | Same as the highest linked requirement (FR-AI-004 is P0). |
| AC-AI-008 | Reject proposal | FR-AI-004 | P0 | **P0** | Same as the highest linked requirement (FR-AI-004 is P0). |
| AC-AI-009 | Selective acceptance | FR-AI-004 | P0 | **P0** | Same as the highest linked requirement (FR-AI-004 is P0). |
| AC-AI-010 | Undo accepted change | FR-AI-004, QM-005 | P0 | **P0** | Same as the highest linked requirement (FR-AI-004 is P0). |
| AC-AI-011 | Invalid model output | FR-AI-003, SEC-005 | P0 | **P0** | Same as the highest linked requirement (FR-AI-003 is P0). |
| AC-AI-012 | Tool permissions | SEC-007 | none stated | **P0** | Agent file access limits (SEC-007) protect user data; security invariant. |
| AC-AI-013 | Untrusted content | SEC-005 | none stated | **P0** | Untrusted content handling (SEC-005) is a security invariant. |
| AC-DIAG-001 | Create flowchart visually | FR-DIAG-001, QM-002 | P0 | **P0** | Same as the highest linked requirement (FR-DIAG-001 is P0). |
| AC-DIAG-002 | Edit semantic properties | FR-DIAG-001 | P0 | **P0** | Same as the highest linked requirement (FR-DIAG-001 is P0). |
| AC-DIAG-003 | Serialize to standard Mermaid | FR-DIAG-002, PORT-002 | P0 | **P0** | Same as the highest linked requirement (FR-DIAG-002 is P0). |
| AC-DIAG-004 | GitHub compatibility | FR-DIAG-002, FR-EXP-002 | P0 | **P0** | Same as the highest linked requirement (FR-DIAG-002 is P0). |
| AC-DIAG-005 | Round-trip graph semantics | FR-DIAG-001, QM-004 | P0 | **P0** | Same as the highest linked requirement (FR-DIAG-001 is P0). |
| AC-DIAG-006 | Unsupported Mermaid preservation | FR-DIAG-003, REL-004 | P0 | **P0** | Same as the highest linked requirement (FR-DIAG-003 is P0). |
| AC-DIAG-007 | Diagram undo/redo | FR-DIAG-001 | P0 | **P0** | Same as the highest linked requirement (FR-DIAG-001 is P0). |
| AC-DIAG-008 | Accessibility alternative | A11Y-001, FR-DIAG-001 | P0 | **P0** | Floor from FR-DIAG-001 (P0); also a core accessibility need. |
| AC-DOC-001 | WYSIWYG editing | FR-DOC-001, QM-003 | P0 | **P0** | Same as the highest linked requirement (FR-DOC-001 is P0). |
| AC-DOC-002 | Core formatting | FR-DOC-001 | P0 | **P0** | Same as the highest linked requirement (FR-DOC-001 is P0). |
| AC-DOC-003 | Tables | FR-DOC-005, FR-EXP-002 | P0 | **P0** | Same as the highest linked requirement (FR-EXP-002 is P0). |
| AC-DOC-004 | Images | FR-DOC-005, FR-DOC-007, PORT-004 | P1 | **P1** | Same as the highest linked requirement (FR-DOC-005 is P1). |
| AC-DOC-005 | Undo and redo | FR-DOC-002 | P0 | **P0** | Same as the highest linked requirement (FR-DOC-002 is P0). |
| AC-DOC-006 | Save and reopen | FR-DOC-003, FR-EXP-001, QM-004 | P0 | **P0** | Same as the highest linked requirement (FR-DOC-003 is P0). |
| AC-DOC-007 | Unsupported syntax preservation | FR-DOC-004, REL-004 | P0 | **P0** | Same as the highest linked requirement (FR-DOC-004 is P0). |
| AC-DOC-008 | Localized edits | FR-DOC-004, REL-004 | P0 | **P0** | Same as the highest linked requirement (FR-DOC-004 is P0). |
| AC-DOC-009 | Keyboard editing | FR-DOC-002, A11Y-002 | P0 | **P0** | Same as the highest linked requirement (FR-DOC-002 is P0). |
| AC-DOC-010 | Autosave and recovery | FR-WS-005, REL-002 | P0 | **P0** | Same as the highest linked requirement (FR-WS-005 is P0). |
| AC-IO-001 | Search | FR-WS-007 | P1 | **P1** | Same as the highest linked requirement (FR-WS-007 is P1). |
| AC-IO-002 | Stable Git diffs | QM-007 | none stated | **P1** | Stable Git diffs (QM-007) matter for first usable release; not release-blocking alone. |
| AC-IO-003 | No proprietary syntax | PORT-001, PORT-002, FR-EXP-002 | P0 | **P0** | Same as the highest linked requirement (FR-EXP-002 is P0). |
| AC-IO-004 | PDF export | FR-EXP-003 | P1 | **P1** | Same as the highest linked requirement (FR-EXP-003 is P1). |
| AC-IO-005 | DOCX export | FR-EXP-004 | P1 | **P1** | Same as the highest linked requirement (FR-EXP-004 is P1). |
| AC-NFR-001 | Main-thread responsiveness | PERF-002, PERF-004 | none stated | **P1** | Responsiveness (PERF-002/004) is a first-usable-release quality goal; thresholds are not yet defined. |
| AC-NFR-002 | Large document behavior | PERF-002, PERF-005 | none stated | **P1** | Large-document behaviour (PERF-002/005) is a first-usable-release goal; thresholds not yet defined. |
| AC-NFR-003 | Large diagram behavior | PERF-003, PERF-005 | none stated | **P1** | Large-diagram behaviour (PERF-003/005); diagrams arrive after M1. |
| AC-NFR-004 | Crash safety | REL-001, REL-002, FR-WS-005 | P0 | **P0** | Same as the highest linked requirement (FR-WS-005 is P0). |
| AC-NFR-005 | Resource cleanup | PERF-002 | none stated | **P1** | Resource cleanup (PERF-002) is quality, not data safety. |
| AC-REL-001 | Clean install | REL-GATE-001 | none stated | **P0** | REL-GATE-001: a release candidate must pass these checks. |
| AC-REL-002 | Upgrade | REL-005, REL-GATE-001 | none stated | **P0** | REL-GATE-001 and REL-005 (migrations); upgrade must not lose user content. |
| AC-REL-003 | Rollback/recovery | REL-GATE-001 | none stated | **P0** | REL-GATE-001; rollback and recovery protect user content. |
| AC-REL-004 | Release evidence | REL-GATE-001 | none stated | **P0** | REL-GATE-001: release evidence is a release condition. |
| AC-SEC-001 | SVG sanitization | SEC-005, SEC-006 | none stated | **P0** | SVG sanitising (SEC-005/006) is a security invariant. |
| AC-SEC-002 | Credential isolation | SEC-001, SEC-002 | none stated | **P0** | Credentials stay in the OS credential store (SEC-001/002); invariant. |
| AC-SEC-003 | Filesystem scope | SEC-007 | none stated | **P0** | Filesystem scope for agents (SEC-007); security invariant. |
| AC-SEC-004 | Remote transmission policy | SEC-004, FR-AI-005 | P0 | **P0** | Same as the highest linked requirement (FR-AI-005 is P0). |
| AC-SEC-005 | Dependency security | REL-GATE-001 | none stated | **P0** | Dependency security is part of REL-GATE-001 release checks. |
| AC-SVG-001 | Import and preview | FR-DIAG-005 | P1 | **P1** | Same as the highest linked requirement (FR-DIAG-005 is P1). |
| AC-SVG-002 | Safe rendering | SEC-005, SEC-006 | none stated | **P0** | Safe SVG rendering (SEC-005/006) is a security requirement; raised above the P1 SVG feature. |
| AC-SVG-003 | Basic visual editing | FR-DIAG-006 | P1 | **P1** | Same as the highest linked requirement (FR-DIAG-006 is P1). |
| AC-SVG-004 | Source preservation | FR-DIAG-006, REL-004 | P1 | **P0** | Raised above FR-DIAG-006 (P1): preserving unsupported source is invariant REL-004 (same as AC-DOC-007). |
| AC-SVG-005 | Portable embedding | FR-DIAG-007, PORT-004 | P1 | **P1** | Same as the highest linked requirement (FR-DIAG-007 is P1). |
| AC-TERM-001 | Launch shell in workspace | FR-TERM-000, FR-TERM-001, FR-TERM-002, FR-TERM-003 | P0 | **P0** | Same as the highest linked requirement (FR-TERM-001 is P0). |
| AC-TERM-002 | Launch in current folder | FR-TERM-009 | P1 | **P1** | Same as the highest linked requirement (FR-TERM-009 is P1). |
| AC-TERM-003 | Interactive TUI support | FR-TERM-004 | P0 | **P0** | Same as the highest linked requirement (FR-TERM-004 is P0). |
| AC-TERM-004 | Resize behavior | FR-TERM-004 | P0 | **P0** | Same as the highest linked requirement (FR-TERM-004 is P0). |
| AC-TERM-005 | Multiple sessions | FR-TERM-005 | P0 | **P0** | Same as the highest linked requirement (FR-TERM-005 is P0). |
| AC-TERM-006 | Hide and restore | FR-TERM-006 | P0 | **P0** | Same as the highest linked requirement (FR-TERM-006 is P0). |
| AC-TERM-007 | Detach window | FR-TERM-012 | P1 | **P1** | Same as the highest linked requirement (FR-TERM-012 is P1). |
| AC-TERM-008 | Launch profile | FR-TERM-008 | P1 | **P1** | Same as the highest linked requirement (FR-TERM-008 is P1). |
| AC-TERM-009 | Command privilege disclosure | TSEC-001 | none stated | **P0** | Privilege disclosure (TSEC-001) is a security requirement for a real PTY terminal. |
| AC-TERM-010 | No implicit AI shell execution | TSEC-002, TSEC-003 | none stated | **P0** | No implicit AI command execution (TSEC-002/003); security invariant. |
| AC-TERM-011 | Credential isolation | TSEC-005 | none stated | **P0** | Credentials must not reach the terminal (TSEC-005); invariant. |
| AC-TERM-012 | No default session recording | TSEC-004 | none stated | **P0** | No default session recording (TSEC-004); privacy default. |
| AC-TERM-013 | External file changes | TINT-001, TINT-002, TINT-003, TINT-004 | none stated | **P0** | External file changes (TINT-001..004) risk silent data loss; same family as REL-003. |
| AC-TERM-014 | Terminal lifecycle | FR-TERM-011, TSEC-008, FR-TERM-005 | P0 | **P0** | Same as the highest linked requirement (FR-TERM-005 is P0). |
| AC-TERM-015 | Standard terminal interactions | FR-TERM-010 | P1 | **P1** | Same as the highest linked requirement (FR-TERM-010 is P1). |
| AC-UX-001 | Keyboard operability | A11Y-002 | none stated | **P0** | Full keyboard operation (A11Y-002); REL-GATE-001 requires accessibility checks. |
| AC-UX-002 | VoiceOver semantics | A11Y-001 | none stated | **P0** | VoiceOver semantics (A11Y-001); REL-GATE-001 requires accessibility checks. |
| AC-UX-003 | Focus management | A11Y-003 | none stated | **P0** | Focus management (A11Y-003); REL-GATE-001 requires accessibility checks. |
| AC-UX-004 | Appearance | A11Y-005 | none stated | **P1** | Appearance and contrast (A11Y-005); owner may prefer P0 because REL-GATE-001 names accessibility. |
| AC-UX-005 | Reduced motion | A11Y-005 | none stated | **P1** | Reduced motion (A11Y-005); owner may prefer P0 (see AC-UX-004). |
| AC-UX-006 | Window resizing | UXR-001 | none stated | **P1** | Window resizing (UXR-001) is native Mac quality for the first usable release. |
| AC-UX-007 | Visual consistency | UXR-002 | none stated | **P1** | Visual consistency (UXR-002) is design quality, not release-blocking by itself. |
| AC-WORK-001 | Create workspace | FR-WS-001 | P0 | **P0** | Same as the highest linked requirement (FR-WS-001 is P0). |
| AC-WORK-002 | Open existing workspace | FR-WS-001, FR-WS-002 | P0 | **P0** | Same as the highest linked requirement (FR-WS-001 is P0). |
| AC-WORK-003 | Native folder selection | FR-WS-001 | P0 | **P0** | Same as the highest linked requirement (FR-WS-001 is P0). |
| AC-WORK-004 | Offline core operation | QM-006 | none stated | **P1** | Offline core operation (QM-006); a first-usable-release goal. No remote dependency is allowed in core editing. |
| AC-WORK-005 | Relative asset references | PORT-004 | none stated | **P1** | Relative asset paths (PORT-004) support portability; first usable release. |
| AC-WORK-006 | External modification detection | REL-003, TINT-002, TINT-003 | none stated | **P0** | External modification detection (REL-003): autosave must never overwrite an externally changed file. |
| AC-WORK-007 | Safe file operations | FR-WS-003 | P0 | **P0** | Same as the highest linked requirement (FR-WS-003 is P0). |
| ENG-GHA-001 | Xcode build/test runs on a GitHub-hosted macOS runner for PRs | REL-GATE-001 | none stated | **P0** | Needed to gate M1 (CLAUDE.md: macOS CI is the primary Mac check). Link REL-GATE-001. |
| ENG-GHA-002 | Workflow validates and reports its exact commit SHA, runner OS/architecture and Xcode version | REL-GATE-001 | none stated | **P0** | Exact-commit evidence is needed before any criterion can be claimed done. |
| ENG-GHA-003 | Xcode test results and diagnostic logs are retained as workflow artifacts | REL-GATE-001 | none stated | **P0** | Test results and logs are the evidence for REL-GATE-001. |
| ENG-GHA-004 | Main branch protection requires the validated macOS CI check | REL-GATE-001 | none stated | **P0** | Protected main with the required check is the control that stops unverified merges. |
| ENG-GHA-005 | Routine PR workflow uses least-privilege token permissions and no signing/provider secrets | REL-GATE-001 | none stated | **P0** | Least-privilege PR workflow is a security rule (no secrets in routine PR jobs). |
| ENG-GHA-006 | Runner labels and Xcode selection are explicit and revalidated during toolchain upgrades | REL-GATE-001 | none stated | **P1** | Pinned runner and Xcode make results repeatable; important but not release-blocking itself. |
| ENG-GHA-007 | Workflow timeouts, concurrency cancellation and artifact retention are configured | REL-GATE-001 | none stated | **P1** | Timeouts and cancellation control cost and flakiness. |
| ENG-GHA-008 | Cost is monitored and high-cost suites are scheduled/manual where appropriate | - | none stated | **P2** | Cost monitoring; no linked requirement (see V-REQ-002). Can be done later. |
| ENG-TEAM-001 | The seven named specialist role definitions are versioned in project `.claude/agents/` | - | none stated | **P1** | Team definitions support repeatability; no linked requirement (see V-REQ-002). |
| ENG-TEAM-002 | Each new interactive session can reconstruct the team from durable project state | - | none stated | **P1** | Session reconstruction supports continuity; no linked requirement. |
| ENG-TEAM-003 | Developers cannot self-approve; independent reviewers are required by risk tier | - | none stated | **P0** | No self-approval is a charter rule that protects every other control; no linked requirement. |
| ENG-TEAM-004 | Acceptance verification is independent from feature implementation | - | none stated | **P0** | Independent verification is a charter rule; no linked requirement. |
| ENG-TEAM-005 | Requirement/acceptance changes require human approval | - | none stated | **P0** | Human approval for requirement and acceptance changes is a charter rule; no linked requirement. |
| ENG-TEAM-006 | Task completion requires mapped tests, review results and acceptance evidence | - | none stated | **P0** | Done needs tests, review and evidence; core to the Definition of Done; no linked requirement. |
| ENG-TEAM-007 | Team ownership prevents concurrent edits to shared contracts/files | - | none stated | **P1** | Avoids edit conflicts; no linked requirement. |
| ENG-TEAM-008 | Session close persists board, decision log and handoff accurately | - | none stated | **P1** | Session-close records; no linked requirement. |

Floor check: no proposed priority is lower than a linked P0 requirement. The script that built this table asserts it (checked for all 100).

## 4. V-REQ-001: 25 requirements with no acceptance criterion

Adding a criterion or a deferral is a human decision (charter section 3). I propose no new criterion wording here, only what kind of resolution each group needs. Where I say "write an AC", Iniya and I would draft wording for the owner to approve.

| Group | Requirements | Proposed resolution |
|---|---|---|
| A. P0, no AC (release-blocking) | FR-WS-004 (tabs or equivalent, M1); FR-TERM-007 (terminal vs built-in AI clearly distinct, M6) | **Write an AC now.** A P0 without a test cannot be verified. FR-WS-004 is needed before the M1 go. FR-TERM-007 can be drafted in M0 and scheduled for M6. |
| B. P1, near-term | FR-WS-006 (recent/pinned, M1); FR-DOC-006 (outline, M2); FR-DOC-008 (internal links, M2) | **Write an AC before the milestone starts.** FR-DOC-006 and FR-DOC-008 are tied to TD-003/TD-004 (editor decision); write after that decision. |
| C. P1, later | FR-WS-008 (Git status, M7); FR-DIAG-004 (other Mermaid types, unplaced); FR-AI-007, FR-AI-008, FR-AI-009 (M5); FR-EXP-005 (M7) | **Record a deferral** with the target milestone. Write the AC at milestone planning. FR-DIAG-004 needs a milestone from the owner first. |
| D. P2 | FR-WS-009; FR-DOC-009; FR-DIAG-008; FR-AI-010; FR-EXP-006; FR-TERM-013 | **Record as deferred**, no AC until scheduled. These are later enhancements by the PRD definition. |
| E. Cross-cutting, no priority: protective rules | PORT-003 (app metadata not in user Markdown); TSEC-006 (terminal profiles are executable content); TSEC-007 (no silent change to shell startup files) | **Write an AC** (propose P0). They match product invariants and security defaults, and are cheap to test. |
| F. Cross-cutting, no priority: quality | A11Y-004 (Dynamic Type); A11Y-006 (not colour alone); QM-001 (first-time user journey); QM-008 (accessibility/visual QA gates) | **Link to existing criteria or REL-GATE-001** instead of new ACs where possible: A11Y-006 to AC-UX-004; A11Y-004 to AC-UX-004/006; QM-001 and QM-008 to the end-to-end journeys in `qa/ACCEPTANCE_TESTS.md` and AC-REL-004. Changing links is a crosswalk change, so it needs approval. |
| G. Cross-cutting, needs a number | PERF-001 (launch and workspace open feel responsive) | **Owner decision:** the threshold is not defined. Until set, it cannot be tested. Suggest a threshold with SPK evidence in M1. |

## 5. V-REQ-002: 9 engineering criteria with no requirement

| Criteria | Proposed resolution |
|---|---|
| ENG-TEAM-001 to ENG-TEAM-008 (8) | Add **one governance requirement** ("Team operating model", for example GOV-TEAM-001) and link all eight. They come from the charter, not from the PRD. Alternative: keep them outside the product catalogue as a separate governance catalogue. I recommend the first because the gate already tracks them. |
| ENG-GHA-008 (cost monitoring) | Link to REL-GATE-001 (as ENG-GHA-001 to 007 are), or to a small new governance requirement for CI. Recommend linking to REL-GATE-001. |

Either way a new requirement means a requirements change, so it is `PROPOSED — HUMAN APPROVAL REQUIRED`. Priorities in section 3 for these 9 are provisional until this is settled.

## 6. Open questions for the owner

1. Approve the section 3 list as a whole? List any exceptions. The main judgement calls: AC-UX-004/005 (P1 or P0), AC-NFR-001..003 (P1, no thresholds yet), AC-WORK-004 offline (P1).
2. Group A (FR-WS-004, FR-TERM-007): write the missing ACs now?
3. Groups E, F, G: agree with the proposed resolutions? PERF-001: who sets the threshold, and when?
4. V-REQ-002: new governance requirement, or a separate governance catalogue?

After approval, the baseline can only shrink: each approved item removes one entry from `spec/baseline.toml`. Nothing in this proposal is applied until then.

## 7. N-1: should `.saveAsPartOfOperation` be the default? (product view)

Source: `implementation/audit/M0-09R-GATE-AND-C2-C18-REREVIEW-VIGNESH.md`, N-1 (R-2). Nila writes the UX view separately; Arul reconciles.

**What it is.** A multi-file operation (for example rename or move with link updates) touches several documents. If one affected document has the user's own unsaved edits, `.saveAsPartOfOperation` saves those edits too, together with the operation's change. The alternatives are to refuse until the user saves, or to ask per document.

**What the user expects.** A user who renames a file does not expect their typed but unsaved text in a different file to be written to disk. "Rename" sounds like a file action. But the user also does not want a half-updated set of links, or to lose their typing. Most Mac editors ask first when they would write unsaved work.

**Risks of making it the default**
- **Surprise write.** Unsaved text that the user may have meant to discard (or not yet reviewed) reaches disk. For files in Git or synced folders this can be seen by others or become a commit by accident. This conflicts with the "no silent loss, no surprise change" spirit of REL-001 and AC-WORK-007.
- **Mixing two changes.** The operation's edit and the user's edit land in one save, so a reviewer or undo cannot separate them. AI-driven operations must be reviewable and reversible (QM-005); mixing makes that harder.
- **Crash recovery.** Finishing such saves at launch could overwrite a file that changed meanwhile. The review says recovery must use the plan fingerprint (`mustMatch`) or report `partiallyApplied`.
- **Hidden data policy.** Whether unsaved edits get saved is a data-handling default. The charter reserves data-loss and similar defaults to the owner.

**Risks of the opposite (never save, refuse until saved)**: the operation cannot run, or links become inconsistent. This is annoying but safe.

**Recommendation (PROPOSED — HUMAN APPROVAL REQUIRED)**
1. **Not the default.** The safe default is: show a confirmation that names each affected document with unsaved edits, and offer three clear choices: "Save these documents and continue", "Continue without those documents" (or cancel), "Cancel". No choice is pre-selected for saving without the user seeing the list. Cancel is the keyboard default.
2. `.saveAsPartOfOperation` stays available, but only after the user chooses it in that confirmation. A "remember my choice" option is out of scope until the owner approves it.
3. The confirmation text must say plainly that unsaved changes in those documents will be written to disk. Wording and layout are Nila's.
4. Operations driven by the AI assistant must never use it without the same explicit confirmation.
5. Crash recovery follows the review: `mustMatch(plan fingerprint)`, otherwise `partiallyApplied`; never write at launch over a changed file.
6. Test evidence needed (Iniya): a case where an affected document has unsaved edits; the default path writes nothing until confirmed; cancel leaves all files and unsaved buffers unchanged.

**Product decision needed?** If the team keeps "ask first" as the default, this stays inside approved requirements (AC-WORK-007, REL-001) and needs no owner approval. If anyone proposes saving unsaved edits by default, that is a data-handling default change and needs the owner.
