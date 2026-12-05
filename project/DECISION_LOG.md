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
