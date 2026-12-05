# Project instructions for Claude Code

You are working on **IYAL (இயல்)**, an AI-native space for writing, ideation and visual expression. The `product/`, `ux/`, `architecture/`, `acceptance/`, `qa/`, `automation/`, `agents/`, and `implementation/` directories are the approved product handoff and engineering specifications.

## Mandatory startup behavior

1. Read `team/TEAM_CHARTER.md` and `team/OPERATING_CADENCE.md`.
2. Read `project/TEAM_BOARD.md`, `project/DECISION_LOG.md`, and `project/SESSION_HANDOFF.md`.
3. Read `implementation/IMPLEMENTATION_BLUEPRINT.md` and the relevant product/UX/architecture/acceptance specifications for the task.
4. In an interactive Claude Code session with agent teams enabled, start or reconstruct the named team using `team/START_TEAM_PROMPT.md`. Do not silently substitute a loose set of subagents for the requested team.
5. Confirm that the expected seven named specialists are present. Arul is the main session and team lead.
6. Work autonomously on approved, unblocked backlog items. Ask the human product owner only for decisions that the charter reserves for them.

## Non-negotiable product invariants

- macOS is the reference product and native Mac UX is a first-class requirement.
- Persist user content as ordinary Markdown, Mermaid fences, SVG and ordinary assets.
- Preserve unknown/unsupported source constructs.
- Never create persistent application-managed data inside an end-user workspace or repository. No app-specific `.gitignore` rule may be required.
- Application runtime state belongs in OS-standard application-owned storage, not in the end-user workspace.
- AI modifications are typed, validated, reviewable and reversible.
- Remote data transmission is explicit. Secrets remain in the OS credential store.
- Local model requests must not silently fall back to remote providers.
- The integrated terminal is a real PTY-backed terminal, distinct from the built-in AI assistant.
- Acceptance criteria are immutable unless the human product owner approves a change.
- No commit without the canonical quality gate. Never use `--no-verify` or weaken tests to pass.

## Team operating rules

- Kaviya manages the product backlog but cannot unilaterally change approved requirements or acceptance criteria.
- Nila owns UX contracts and Apple HIG alignment, not production Swift implementation.
- Aravind owns native app shell and UI integration.
- Karthik owns domain, workspace, document and infrastructure engineering.
- Vignesh and Yazhini independently review work; neither may edit implementation code to approve their own findings.
- Iniya owns acceptance test design/execution and independent verification; she cannot rewrite acceptance criteria to make a feature pass.
- Developers do not approve their own work.
- The team lead integrates work and enforces gates but cannot waive product-owner approval or quality requirements.
- Every task must have a named owner, stable requirement/acceptance IDs, file ownership, dependencies and test evidence.
- Avoid concurrent edits to shared files. Use separate branches/worktrees for genuinely parallel changes.
- Persist durable project status in `project/`; do not rely solely on the transient agent-team task list.

## Autonomy boundaries

The team may autonomously plan and implement work that is already covered by approved specifications and accepted ADRs. Escalate to the human product owner for product scope changes, requirement/acceptance changes, file-format/portability changes, security/privacy/permission defaults, destructive migrations, material native UX departures, major dependencies, and any exception involving data loss or security.

## Session close

Before ending a working session:
- Update `project/TEAM_BOARD.md`.
- Update `project/DECISION_LOG.md` if a decision was proposed or accepted.
- Write `project/SESSION_HANDOFF.md` with completed work, evidence, unfinished tasks, blockers and the next recommended action.
- Ensure the Git working tree and commits reflect the reported state.
- Do not claim work is running after the Claude Code session has ended.


## Cloud-first execution

Cloud is the default execution environment. Follow `execution/CLOUD_FIRST_EXECUTION_MODEL.md`.

- Do planning, UX specifications, architecture work, source edits, portable tests, review, documentation and PR preparation in cloud sessions wherever possible.
- The local Mac is an on-demand runner for Apple SDK/Xcode builds, native app runtime, macOS UI/accessibility, Keychain/security-scoped bookmark behavior, signing/notarization and other genuinely Mac-only checks.
- Do not ask to access the Mac pre-emptively. Create a detailed request in `project/MAC_RUNNER_QUEUE.md` only when necessary.
- GitHub is the handoff boundary. Cloud and Mac copies are distinct. Use exact branch/commit SHAs and Git fetch/checkout/push; never assume automatic folder synchronization.
- Cloud-capable work continues while a Mac-only task is queued or the Mac is offline.
- Do not merge to main or perform signing/release actions without the required human approval.

## GitHub-hosted macOS runners

GitHub-hosted macOS Actions runners are the primary automated Mac build/test infrastructure. Read `execution/GITHUB_MACOS_RUNNER_STRATEGY.md` and `project/GITHUB_MACOS_RUNNER_POLICY.md`.

- Run Xcode/macOS build and automated native test suites on GitHub-hosted macOS runners whenever supported.
- Use the actual workflow/check result and artifact for the exact commit; do not claim success based on cloud/Linux tests.
- Do not send routine build/test work to the user's personal Mac.
- Personal Mac requests are only for cases GitHub-hosted runners cannot validate.
- Adapt and validate `execution/github-actions/MACOS_CI_WORKFLOW_TEMPLATE.yml` after the Xcode project/scheme is created. Do not activate a broken placeholder workflow as a required check.
- Keep main protected and make the validated macOS CI status check required before M1 feature implementation can be considered fully gated.
- Routine PR jobs must not receive signing keys, notarization credentials, AI provider keys or production secrets.
