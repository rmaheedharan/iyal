# Visual Documentation — Team Board

**Board owner:** Kaviya (Product Manager)  
**Coordinator:** Arul  
**Baseline:** Product Handoff v0.7  
**Current milestone:** M0 — Implementation readiness and architecture spikes  
**Last updated:** 2026-12-05  
**Board status:** Initialised; team not yet spawned in Claude Code

## Team roster

| Agent | Role | Status |
|---|---|---|
| Arul | Team Lead | Awaiting Claude Code session |
| Kaviya | Product Manager | Not spawned |
| Nila | Apple UX Designer | Not spawned |
| Aravind | Senior Swift Developer — macOS UI | Not spawned |
| Karthik | Senior Swift Developer — Core Systems | Not spawned |
| Vignesh | Code Reviewer — Architecture/Correctness | Not spawned |
| Yazhini | Code Reviewer — Security/Reliability | Not spawned |
| Iniya | Acceptance Tester | Not spawned |

## Current milestone objective

Establish implementation readiness, validate high-risk technical decisions, and implement the canonical acceptance/commit/CI quality foundation before broad feature development.

## Initial backlog

| Task ID | Task | Owner | Status | Dependencies | Evidence |
|---|---|---|---|---|---|
| M0-01 | Read and audit the full v0.5 handoff | Kaviya | BACKLOG | — | Readiness report |
| M0-02 | UX/HIG audit and missing-state inventory | Nila | BACKLOG | M0-01 | UX audit |
| M0-03 | Native shell/editor technology spike plan | Aravind | BACKLOG | M0-01 | Spike report |
| M0-04 | Markdown/filesystem/diagram/AI/terminal spike plan | Karthik | BACKLOG | M0-01 | Spike report |
| M0-05 | Independent architecture/correctness audit | Vignesh | BACKLOG | M0-01 | Review report |
| M0-06 | Independent security/privacy/reliability audit | Yazhini | BACKLOG | M0-01 | Review report |
| M0-07 | Acceptance and traceability audit | Iniya | BACKLOG | M0-01 | QA gap report |
| M0-08 | Consolidate readiness, risks and decision requests | Arul | BACKLOG | M0-02…M0-07 | Readiness report |
| M0-09 | Implement spec validator and canonical quality gate | Iniya + Arul | BACKLOG | M0-08 | Passing/failing gate evidence |
| M0-10 | Implement pre-commit and protected CI enforcement | Arul + Iniya | BACKLOG | M0-09 | Hook/CI reports |
| M0-11 | Execute P0 technical spikes and propose ADRs | Aravind + Karthik | BACKLOG | M0-08 | Spike reports |
| M0-12 | Independent review of M0 output | Vignesh + Yazhini | BACKLOG | M0-09…M0-11 | Review sign-offs |
| M0-13 | Iniya verifies M0 exit criteria | Iniya | BACKLOG | M0-12 | M0 acceptance report |

## Work-in-progress

None. The named team has not yet been started in Claude Code.

## Decisions awaiting human approval

None recorded yet. New items must be added to `project/DECISION_LOG.md`.

## Blockers

- The live Claude Code agent team must be spawned from an interactive session.
- P0 technical decisions in `implementation/OPEN_TECHNICAL_DECISIONS.md` require spikes and approved ADRs.

## Completion rule

A task only moves to DONE when the definition of done in `team/TEAM_CHARTER.md` is met and evidence is linked. A team member's statement that work is finished is not sufficient.


## Execution environment policy

Cloud-first. The Mac is requested only for Apple SDK/Xcode/native runtime/platform checks. Track all such work in `project/MAC_RUNNER_QUEUE.md`. Cloud tasks continue independently while Mac work waits. All Mac evidence must reference the tested commit SHA.
