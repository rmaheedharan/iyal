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
