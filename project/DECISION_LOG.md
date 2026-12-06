# Team Decision Log

Use this file for durable decisions and proposals. Accepted architecture decisions must also be recorded as ADRs. Product decisions requiring user authority remain pending until explicitly approved.

## Status vocabulary

- `PROPOSED`: recommendation only; not implementation authority.
- `AWAITING HUMAN APPROVAL`: decision reserved for the product owner.
- `ACCEPTED`: approved by the appropriate authority and recorded in an ADR or product specification.
- `REJECTED`: not selected; rationale retained.
- `DEFERRED`: intentionally postponed with revisit trigger.

## Initial decisions

| ID | Decision | Status | Owner | Evidence / Notes |
|---|---|---|---|---|
| TEAM-001 | Use named Claude Code team roles stored in project `.claude/agents/` | ACCEPTED | Human product owner | Project-scoped reusable role definitions |
| TEAM-002 | Use Arul as fixed main-session team lead | ACCEPTED | Human product owner | Team lead is the orchestrator, not a spawned specialist |
| TEAM-003 | Seven named specialists: Kaviya, Nila, Aravind, Karthik, Vignesh, Yazhini, Iniya | ACCEPTED | Human product owner | Defined in `team/TEAM_CHARTER.md` |
| TEAM-004 | Reconstruct the active team in each interactive session and persist progress in project files | ACCEPTED | Human product owner | Claude Code team sessions are not persistent workers between sessions |
| TEAM-005 | Two independent reviewers and independent acceptance verification | ACCEPTED | Human product owner | Vignesh/Yazhini and Iniya must not self-approve implementation |

| BRAND-001 | Name the product IYAL (இயல்) | ACCEPTED | Human product owner | Approved brand direction: an intellectual, thoughtful space for writing, ideation and visual expression; subtle Tamil influence. |

## M0 readiness session — 2026-12-06

| ID | Decision | Status | Owner | Evidence / Notes |
|---|---|---|---|---|
| TEAM-006 | Add mandated `model:` frontmatter to `.claude/agents/*.md` (Sonnet for Kaviya, Nila, Aravind, Karthik, Iniya; Opus for Vignesh, Yazhini) | ACCEPTED (human mandate, 2026-12-06 session prompt) | Human product owner; applied by Arul | The files had no `model:` lines. The effective models were verified from transcripts. Change uncommitted pending D-03. |
| M0-D-01…D-47 | Consolidated human decision pack | AWAITING HUMAN APPROVAL | Human product owner | `implementation/audit/M0-16-HUMAN-DECISION-PACK.md`; Tier A = D-01…D-08 |
| ADR-005 | Developer ID, notarized, Hardened Runtime, unsandboxed; compensating controls | PROPOSED | Human + security | `architecture/adrs/ADR-005-…`; validated by SPK-SBX-01; = D-06 |
| ADR-006 | Save via staging outside the workspace plus a single external journal | PROPOSED | Human (TD-005) | `architecture/adrs/ADR-006-…`; SPK-WS/ISO |
| ADR-007 | Byte-exact span model for Markdown preservation | PROPOSED | Human (TD-004) | `architecture/adrs/ADR-007-…`; SPK-MD |
| ADR-008 | Gate environment profiles, CI authority, enforced agent controls, bootstrap exception | PROPOSED | Human | `architecture/adrs/ADR-008-…`; = D-03/D-04 |
| LEAD-001 | TD-003 to be resolved in M0, with an editor-only hold point as fallback; M1 scope unchanged | PROPOSED (lead ruling) | Arul | M0-08a review by Aravind; VG-10 |
| LEAD-002 | DocumentEngine owns the byte-exact undo history; the editor groups transactions | PROPOSED (lead ruling) | Arul | Subject to SPK-ED-02 |
| LEAD-003 | Mac runner isolation (YZ-26) gates the first Mac connection, not cloud work | PROPOSED (lead ruling) | Arul | Reviewers differed on the tier; = D-08 |
| LEAD-004 | Spec catalogue in TOML with a stdlib-only Python validator (deviates from the YAML proposal) | PROPOSED (lead ruling) | Arul | `implementation/QUALITY_GATE_DESIGN.md` §4; Iniya to confirm |

## Product-owner decisions — 2026-12-06 (M0 checkpoint)

Source: product owner's in-session reply, "Approve Tier A as recommended; i want to use the github actions macos runner which is available for public, so i'd stay public."

| ID | Decision | Status | Notes |
|---|---|---|---|
| D-01 | Stop once now; work autonomously through M0; stop again at the M0→M1 boundary | ACCEPTED | — |
| D-02 | Approve the current spec set as the baseline, with the open items listed; requirement IDs as sidecar metadata, with no wording change | ACCEPTED | M0-14 unblocked |
| D-03 | Environment-aware gate profiles; `DEFERRED_TO_CI` is never a pass; 4 non-deferrable security checks; bootstrap exception scoped to the M0-09/M0-10 gate-introduction commits, with a retroactive gate run | ACCEPTED | ADR-008 part 1 and part 4 approved in principle |
| D-04 | Agent deny rules, PreToolUse hook, reviewer Bash allowlist, write-blocking of protected paths; no repository or org secrets, signing secrets only in a protected Environment | ACCEPTED | Implementation is an M0 task; settings changes go through review |
| D-05 | Minimum macOS / Intel support | **OPEN** | The team gave no recommendation, so "as recommended" does not resolve it. Asked the owner. |
| D-06 | Developer ID, notarized, Hardened Runtime, unsandboxed, full terminal, with compensating controls; final confirmation after SPK-SBX-01 | ACCEPTED (working assumption) | ADR-005 remains Proposed until the spike evidence |
| D-07 | IYAL naming for the project and scheme; specs stay at repo root | ACCEPTED (partial) | **Bundle ID and Apple Developer Team still OPEN.** Asked the owner. |
| D-08 | A dedicated macOS user with no signing identities for any personal-Mac work | ACCEPTED | Precondition of the first Mac-runner queue entry |
| D-09(a) | Repository stays **public**, to use free standard GitHub-hosted macOS runners | ACCEPTED | Supersedes the "private repository" instruction in `execution/CLOUD_SESSION_START.md:5`; that doc is to be updated in M0-22. D-09(b) review model and D-09(c) fork policy remain OPEN. |
| D-05 | Apple Silicon only (no Intel). **Minimum macOS 26 is a working assumption set by Arul.** It matches the free `macos-26` arm64 runner, and Foundation Models is available on it. | ACCEPTED (architecture); minimum OS = working assumption, confirm at SPK-TOOL-01 | The owner said "apple silicon versions" without naming a minimum OS. |
| D-07b | Owner has a free Apple account only, not the paid Developer Program. Builds are **unsigned** (`CODE_SIGNING_ALLOWED=NO` in CI; "Sign to Run Locally"/ad-hoc for local runs). Bundle ID working assumption: `io.github.rmaheedharan.iyal` (a reverse-DNS form of a domain the owner controls via GitHub). | ACCEPTED | Consequences: no notarization, no Developer ID distribution, no Team ID, so no data-protection Keychain access group. ADR-005 distribution and its Keychain control are deferred until the paid program is joined. SPK-SBX-01 runs with ad-hoc signing. Credentials use the default login-keychain item APIs. |
| D-09(b) | A dedicated GitHub **bot (machine) account** authors agent commits and PRs. The owner reviews and approves as the human code owner. No admin bypass. | ACCEPTED | The owner must create the account, add it as a collaborator with Write access, and issue it a fine-grained token scoped to this repo only. Agents never hold an admin token. |
| DOC-EXC-001 | Commit this session's documentation (no code) on branch `m0/readiness-audit` before the quality gate exists | ACCEPTED (owner: "choose the best recommended path") | Docs only. It does not cover code. The branch is not merged to `main` until the gate and the human review exist. |
| DOC-SEC-001 | Keep the full security reviews (M0-06, M0-06b) out of the public repo until their mitigations are verified; public stub plus summary only | ACCEPTED (same) | Private copy held outside the repo. Move it to a private companion repo once the bot account exists. Local absolute paths were stripped from the public docs. |
| D-09(b)-1 | Bot (machine) account created: **`mahee-agent`** | ACCEPTED | Owner, 2026-12-06. Pending: add `mahee-agent` as a **Write** collaborator, never Admin; classic PAT with `repo`+`workflow` scopes and 90-day expiry; store the token in the credential store of each agent environment, never in the repo; commit identity uses the bot's GitHub no-reply email; ruleset on `main` with code-owner review by `@rmaheedharan` and no bypass actors. |
| CONTRIB-001 | **No outside contributions for now.** PRs come only from the owner and `mahee-agent`. Outside PRs are closed without review, and their workflows never run without the owner's approval. | ACCEPTED | Owner, 2026-12-06. Settings: Actions → "Require approval for all outside collaborators". Add a `CONTRIBUTING.md` notice (M0-22). The licence (D-10) is still open. |
| REVIEW-001 | **Human review only where it is required.** Ruleset: PR required, 0 required approvals, Code Owner review ON, `CODEOWNERS` = `@rmaheedharan` for the charter §3 paths. Other PRs are merged by `mahee-agent` after `gate / decision` passes and the independent agent review is recorded. A `needs-human-review` label handles §3 cases in un-owned paths. | ACCEPTED (scoped-review behaviour to be verified on first PRs) | Owner, 2026-12-06. Supersedes the "required review on every PR" assumption in VG-03 / D-09(b). Path map: `implementation/QUALITY_GATE_DESIGN.md` §5. |

## M0 Wave 0 session — 2026-12-05 (cloud)

Source of owner decisions: in-session answers this session (branch permission; environment approval prompt).

| ID | Decision | Status | Owner | Evidence / Notes |
|---|---|---|---|---|
| BRANCH-001 | Team may create and push `m0/*`, `spike/*` and `gate-demo/*` branches. Never `main`, never force-push. | ACCEPTED | Human product owner (in-session answer) | Branches pushed this session: `m0/quality-gate`, `m0/ux-specs`, `spike/md-01`, `spike/tool-01`, `m0/readiness-audit`. |
| BOT-VERIFY-001 | `mahee-agent` verified as GitHub pusher and commit author from a cloud session. | ACCEPTED (verified) | Arul | Throwaway commit `71dfa0d`: author/committer `mahee-agent`, activity actor `mahee-agent`. The cloud proxy refuses branch deletion, so `m0/identity-check` remains on GitHub — **owner to delete it**. |
| ENV-001 | Personal cloud environment `iyal` for this repo: adds host `download.swift.org`; setup script sets the bot git identity (Swift install to be added once its script is tested). | ACCEPTED | Human product owner (approval prompt) | Swift 6.3.1 for Linux installed and its signature verified ("Swift 6.x Release Signing Key", fingerprint 52BB 7E3D E28A 71BE 22EC 05FF EF80 A866 B47A 981F). |
| GATE-001 | Canonical quality gate committed on `m0/quality-gate` (`577821d`; fixes `7069514`) under the D-03 bootstrap exception; that commit already passed `./scripts/quality-gate commit` through the installed hook. Every later commit this session went through the hook. | ACCEPTED (bootstrap) — reviews say CHANGES REQUIRED before merge to `main` / M0-10 | Arul (author); Vignesh, Yazhini (review); Iniya (M0-09T) | Iniya's 43 black-box tests pass. Negative control: an edited approved AC was blocked with exit 15 and HEAD unchanged; positive control allowed. Merge to `main` needs the human code owner (protected paths). |
| LEAD-004 | Spec catalogue in TOML, stdlib validator | ACCEPTED (team) | Arul; confirmed by Iniya | Iniya: no objection (M0-09T report). |
| GATE-CLAR-001 | Gate contract clarifications A1–A21 (hash rule, status `active|planned|retired`, exit precedence, report location, baseline, V-FIX-001 scope). | ACCEPTED (team, technical) | Arul (contract owner) | Recorded in `Tests/Gate/CONTRACT_QUESTIONS.md`. V-FIX-001 applies to tests and `active` criteria; a `planned` criterion's fixtures are a plan. Under Vignesh's gate review. |
| BASELINE-001 | Record 134 pre-existing specification gaps as KNOWN_GAP in `spec/baseline.toml` (25 V-REQ-001 requirements with no AC; 9 V-REQ-002 ENG criteria with no requirement; 100 V-PRI-001 criteria with no priority in the approved prose). Only these three codes may ever be baselined; they are always reported, never counted as PASS. | ACCEPTED (owner, 2026-12-06) — temporary; list may only shrink; Kaviya proposes priorities for owner approval | Human product owner | `spec/baseline.toml` is a CODEOWNERS path. The underlying fixes are human decisions: assign AC priorities, decide AC/deferral for the 25 requirements, map ENG-TEAM/GHA criteria. |
| D10-RES | M1 includes basic text editing (paragraphs, headings, emphasis, lists, undo/redo). | ACCEPTED as confirmed existing requirement | Kaviya (product), Vignesh, Aravind | `implementation/DELIVERY_ROADMAP.md:47,54-56`. Karthik withdrew the opposite assumption. LEAD-001 stands: resolve TD-003 in M0, editor-only hold point as fallback. If a hold point is used, report it to the owner at the M0→M1 stop. |
| CONTRACT-V0 | Module contracts C0, C1, C2, C3, C7, C8, C11, C12, C18 READY FOR v0 for the non-editor shell slice (Vignesh M0-09R). C18 conditions: Aravind countersigns UI side; recorded as E2-01 section or ADR; deadlock/TSan/termination tests run on `macos-26` before M1 exit; M1 production code still waits for the owner's go (D-01). Minor notes N-1…N-3 open. | ACCEPTED (team, technical) — conditions open | Karthik (author), Aravind (countersign), Vignesh (review) | `implementation/audit/M0-08b-…`, `M0-08c-…`; revision on `spike/md-01` (`Spikes/SPK-MD/M0-08a-REVISION-PROPOSAL.md`). |
| P-1 / D9(b) | Clean document changed on disk: auto-reload with a visible, VoiceOver-announced notice **only when the undo stack is empty**; otherwise a non-modal "changed on disk — Reload / Keep Mine" banner. Reload clears undo history and says so; the pre-reload bytes stay reachable by a visible restore command. Until approved, the build uses the safe "ask" policy via one `CleanReloadPolicy` switch. | ACCEPTED (owner, 2026-12-06) | Kaviya, Nila (proposal) | It interprets AC-WORK-006 ("presents a conflict/reload/compare path"). Kaviya `implementation/audit/M0-23-…`; Nila `ux/contracts/UXC-SHELL-01-…` §12 and R-11 answer. |
| UX-P-2 | Single workspace root per window; no multi-root "Add Folder to Workspace". | ACCEPTED (owner, 2026-12-06) | Nila | UXC-SHELL-01 PROPOSED section. |
| ADR-007-EV | SPK-MD supports the ADR-007 byte-span architecture (tiling, no-op identity, runtime re-parse gate). It does not yet show locality or inverse edits. | ADR-007 stays PROPOSED, conditional on SPK-MD-03/04 | Karthik; Vignesh (review) | 1,000,000-iteration fuzz 0 failures; INV-5 220/221; known gap for link-reference labels. |
| SEC-CTRL-001 | D-04 agent controls specification (deny rules, fail-closed PreToolUse hook, reviewer read-only Bash allowlist) | PROPOSED — implementation pending (next session) | Arul (implement), Yazhini (spec) | `implementation/audit/M0-06c-…`. **Human action:** install the controls at user/managed level (B1, B2); agents must not install them. |
| SEC-R1 | Bot token: fine-grained PAT scoped to this repo instead of classic `repo`+`workflow` | CHANGED (owner, 2026-12-06): **keep the classic token for now**; accepted known risk (wide `repo`+`workflow` scope). Revisit if fine-grained tokens can reach collaborator repos, or before M5 provider keys. | Human | Yazhini R1. |
| SEC-R4 | Extend CODEOWNERS to security-critical modules (AI orchestration, terminal, workspace/save, SVG sanitizer) | ACCEPTED (owner, 2026-12-06) — team adds the paths to CODEOWNERS | Human | Yazhini R4 (reason held privately). |
| TD-019 | CI on `macos-26` with Xcode 26.6 (runner image 20261130) vs owner's local Xcode 27.2 | ACCEPTED (owner, 2026-12-06): CI uses Xcode 26.6 on `macos-26`, minimum macOS 26; no Xcode 27-only features until GitHub ships Xcode 27 | Aravind, Arul; human | runner-images README fetched 2026-12-05. |
| GATE-REVIEW-001 | Gate reviews: Vignesh M0-09R (G-1 Critical; G-2…G-8 Major; G-9…G-11 Minor) and Yazhini M0-06d (B1, B2 High; B3 High; B4, B5 Medium). G-1 and B1 fixed in `7069514`. All others must be fixed before the gate merges to `main` or becomes the required check. Until then the gate is a local bootstrap control only. | ACCEPTED (team) | Arul (fix), Vignesh, Yazhini (re-review), Iniya (new negative tests) | `implementation/audit/M0-09R-…`, `M0-06d-…`. |
| SEC-R1-PP | Turn on GitHub secret scanning and push protection for the repository (server-side; cannot be bypassed by skipping hooks). | DONE (owner, 2026-12-06) — turned on | Human | Yazhini M0-06d R1. |
| TOOL-001 | SPK-TOOL-01 passed on GitHub-hosted `macos-26` (Xcode 26.6, macOS 26.7.2, arm64): hand-written pbxproj builds; XCUITest runs unsigned; `xcodebuild build test` 67 s; 2 passed, 0 skipped. Keep the hand-written project (no XcodeGen/Tuist). A second run for repeatability is still needed. | ACCEPTED (team, technical) | Aravind; Yazhini approved the workflow with notes N1–N4 | Run https://github.com/rmaheedharan/iyal/actions/runs/47581989365; `spike/tool-01` 38f5c05; `implementation/audit/M0-11a-…`. |
| ENV-002 | `iyal` environment setup script now installs Swift 6.3.1 with signature check when swift is missing. | DONE (tested in this container; unproven in a fresh session) | Arul | Test run exit 0, "Good signature", `Swift version 6.3.1`. |
| SEC-CTRL-002 | Agent controls (Yazhini B1/B2) are installed by the owner at user level; the team prepares files and step-by-step instructions. | ACCEPTED (owner, 2026-12-06) | Human (install); Arul, Yazhini (prepare) | Next session. |
| SEC-NOTES-001 | Private security notes go to a new private companion repo created by the owner, with the bot added; the team pushes them there next session. | ACCEPTED (owner, 2026-12-06) | Human (create repo); Arul (push) | DONE: private repo `rmaheedharan/iyal-security` (verified private), branch `m0/security-notes` commit 41c1f1a; `main` untouched. |
| D-10 | Licence: no licence for now (all rights reserved); no outside contributions; decide before the first public release. | ACCEPTED (owner, 2026-12-06) | Human | — |
| BOT-CLEAN-001 | Owner deletes branch `m0/identity-check`. | DONE (verified: branch list no longer has it) | Human | — |
