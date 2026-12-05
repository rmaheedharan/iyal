# IYAL — Team Board

**Board owner:** Kaviya (Product Manager)
**Coordinator:** Arul
**Baseline:** Product handoff as committed at `6a7e07a`. The baseline version is disputed (v0.5, v0.7, v0.9 and v1.0 are all cited); see D-02.
**Current milestone:** M0 — Implementation readiness and architecture spikes
**Last updated:** 2026-12-06
**Board status:** **The readiness audit is complete. The team is stopped at the M0 approval checkpoint**, awaiting the product owner's answers to Tier A decisions D-01…D-08.

## Team roster (session of 2026-12-06)

The teammates were spawned as named Agent Team members. Effective models were verified from the session transcripts by checking the model field on every turn.

| Agent | Role | Agent type | Mandated model | Verified model | Session status |
|---|---|---|---|---|---|
| Arul | Team Lead | main session | Opus | claude-opus-5-5 | active |
| Kaviya | Product Manager | product-manager-kaviya | Sonnet | claude-sonnet-5-5 | spawned |
| Nila | Apple UX Designer | apple-ux-designer-nila | Sonnet | claude-sonnet-5-5 | spawned |
| Aravind | Swift Developer — macOS UI | swift-developer-aravind | Sonnet | claude-sonnet-5-5 | spawned |
| Karthik | Swift Developer — Core Systems | swift-developer-karthik | Sonnet | claude-sonnet-5-5 | spawned |
| Vignesh | Reviewer — Architecture/Correctness | code-reviewer-vignesh | Opus | claude-opus-5-5 | spawned |
| Yazhini | Reviewer — Security/Reliability | code-reviewer-yazhini | Opus | claude-opus-5-5 | spawned |
| Iniya | Acceptance Tester | acceptance-tester-iniya | Sonnet | claude-sonnet-5-5 | spawned |

Live teammates exist only for the duration of the interactive session. They do not keep working after it ends.

## M0 board

The full task plan, including requirement/AC IDs and evidence, is in `implementation/IMPLEMENTATION_TASK_PLAN.md`.

| Task ID | Task | Owner | Status | Dependencies | Evidence |
|---|---|---|---|---|---|
| M0-01 | Product/roadmap audit | Kaviya | IN REVIEW | — | `implementation/audit/M0-01-PRODUCT-AUDIT.md` |
| M0-02 | UX/HIG audit | Nila | IN REVIEW | — | `implementation/audit/M0-02-UX-HIG-AUDIT.md` |
| M0-03 | Shell/editor spike plan | Aravind | IN REVIEW | — | `implementation/audit/M0-03-SHELL-EDITOR-SPIKE-PLAN.md` |
| M0-04 | Core systems spike plan | Karthik | IN REVIEW | — | `implementation/audit/M0-04-CORE-SYSTEMS-SPIKE-PLAN.md` |
| M0-05 | Architecture review | Vignesh | DONE (delivered) | — | `implementation/audit/M0-05-…`, `M0-05b-…` |
| M0-06 | Security review | Yazhini | DONE (delivered) | — | Held privately (DOC-SEC-001); stub `implementation/audit/M0-06-SECURITY-REVIEW-HELD-PRIVATELY.md` |
| M0-07 | Acceptance/traceability audit | Iniya | IN REVIEW | — | `implementation/audit/M0-07-…` |
| M0-08 | Readiness consolidation | Arul | REVIEW (owner checkpoint) | M0-02…07 | `implementation/IMPLEMENTATION_READINESS_REPORT.md`, `TECHNICAL_SPIKE_PLAN.md`, `IMPLEMENTATION_TASK_PLAN.md`, `QUALITY_GATE_DESIGN.md`, ADR-005…008 (Proposed) |
| M0-08a | Module contract agreement | Karthik → Aravind | IN PROGRESS (conditionally signed; open: D2, D3-B, D6, D9(b), D10, D11 items 1–3/5) | M0-03, M0-04 | `implementation/audit/M0-08a-MODULE-CONTRACT-AGREEMENT.md` |
| M0-16 | Human decision pack | Kaviya | REVIEW (owner) | M0-01…07 | `implementation/audit/M0-16-HUMAN-DECISION-PACK.md`, `M0-16b-…` (Nila) |
| M0-09…M0-22 | Gate, CI, catalogue, fixtures, spikes, exit | per task plan | **BLOCKED** on Tier A decisions | D-01…D-08 | — |

## Decisions awaiting human approval

**Tier A** (answer first):
- D-01 approval checkpoint rule
- D-02 spec baseline and requirement IDs
- D-03 cloud gate meaning and bootstrap exception
- D-04 agent permission controls and no-secrets rule
- D-05 minimum macOS and Intel support
- D-06 distribution and sandbox
- D-07 project and bundle identity
- D-08 Mac runner isolation

**Time-sensitive:**
- D-09 repository visibility. The repo is public, but `execution/CLOUD_SESSION_START.md` says private.
- D-10 licence

All 47 items are in `implementation/audit/M0-16-HUMAN-DECISION-PACK.md`.

## Blockers

1. **Tier A human decisions are pending.** Nothing past M0-08 can start.
2. **Agent communication limits.** Teammates lack `SendMessage`, so cross-team exchanges are relayed by Arul. There are no shared task-list tools, so this board is the task list.
3. **No `gh` CLI in this environment.** GitHub ruleset and required-check state cannot be read or changed from here.
4. **No commit until the gate exists.** The canonical quality gate does not exist yet, so nothing from this session is committed. The audit and documentation changes are uncommitted (see `project/SESSION_HANDOFF.md`). Committing them requires the D-03 bootstrap exception or explicit owner instruction.

## Lead technical rulings (team authority; PROPOSED until reviewed)

- **TD-003 (editor surface):** resolve it within M0. The fallback is a hold point on the editor surface only. M1 scope is unchanged.
- **Undo:** DocumentEngine owns the byte-exact undo history, and the editor groups transactions. To be confirmed by SPK-ED-02.
- **YZ-26 (Mac runner isolation):** a precondition of the first Mac connection, not of cloud work.
- **Catalogue format:** TOML with a stdlib-only Python validator. This deviates from Iniya's YAML proposal, which she still needs to confirm.

## Completion rule

A task moves to DONE only when the definition of done in `team/TEAM_CHARTER.md` is met and its evidence is linked.

## Execution environment policy

The team works cloud-first. The Mac is requested only for Apple SDK, Xcode, native-runtime or platform checks, and all such work is tracked in `project/MAC_RUNNER_QUEUE.md`. **This session ran on the owner's local Mac, for documentation only.** There are no Mac-runner queue entries yet; the first entry needs D-08.

## Update — M0 checkpoint answered (2026-12-06, later in the same session)

The product owner has answered Tier A. The details are in `project/DECISION_LOG.md`.
- **Approved:** D-01 to D-04, D-06 and D-08, as recommended.
- **D-05:** Apple Silicon only. The minimum is macOS 26, as a working assumption.
- **D-07:** free Apple account, so builds are **unsigned**. The bundle ID is assumed to be `io.github.rmaheedharan.iyal`.
- **D-09:** the repo stays **public**, and a GitHub bot account will author agent commits.
- **Documentation:** committed on branch `m0/readiness-audit` (DOC-EXC-001). Local paths were stripped. Full security reviews are held privately (DOC-SEC-001).

**M0 status:** M0 is now **unblocked for autonomous work** (D-01), apart from these prerequisites that only the owner can complete:
1. Create the bot account, add it as a Write collaborator, and give it a fine-grained token scoped to this repo.
2. In repo settings, turn on secret scanning and push protection, and set "require approval for all outside collaborators".
3. Optionally create a private companion repo for the held security reviews.
4. **D-10 licence** is still open. Until then, no LICENSE file is added and no outside contributions are accepted.

**Next team actions** (cloud-first, committed by the bot on feature branches):
- M0-14 catalogue
- M0-09 gate under the D-03 bootstrap exception, with M0-09T by Iniya
- D-04 agent controls as a reviewed PR
- Wave 0 spikes: SPK-MD, SPK-AI-01, SPK-SVG-01 threat model
- M0-18 fixtures
- Then SPK-TOOL-01 on the `macos-26` runner, followed by M0-17 to create the Xcode project
