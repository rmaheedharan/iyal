# Team Operating Cadence

## At the start of every Claude Code session

1. Arul reads `CLAUDE.md`, this charter, `project/TEAM_BOARD.md`, `project/DECISION_LOG.md` and `project/SESSION_HANDOFF.md`.
2. Arul checks Git branch/status and the canonical quality-gate status.
3. Arul starts the named seven-person specialist team using `team/START_TEAM_PROMPT.md`.
4. Arul confirms each specialist has loaded the current product requirements, acceptance governance and relevant task context.
5. Kaviya reviews the board and recommends the next unblocked priority.
6. Arul assigns tasks and creates dependencies in the active team task list.
7. Agents message each other where an interface or test dependency exists.

## During active work

- Each task has one implementation owner.
- The team lead monitors progress and redirects blocked or overlapping tasks.
- UX design precedes or accompanies user-facing implementation; do not build speculative UI.
- Acceptance tests are created before or alongside implementation.
- Reviewers are engaged after a concrete change is available.
- Acceptance Tester runs tests against integrated behavior.
- Agent teams should not be left unattended for long periods. The lead checks progress and intervenes when task status is stale or work is blocked.
- The lead should not start doing a teammate's implementation merely because a teammate is still working. Wait, message, unblock or reassign deliberately.

## At milestone boundaries

1. Kaviya prepares a milestone status and remaining-scope report.
2. Nila reviews critical screens and UX quality.
3. Vignesh and Yazhini perform independent architecture/security/reliability reviews.
4. Iniya runs the full milestone acceptance suite.
5. Arul runs the milestone quality gate and validates all evidence.
6. Human product owner receives a concise report of completed work, unresolved decisions and next milestone. The team may proceed with the next already-approved milestone; it must pause for decisions requiring human authority.

## At the end of each session

Update these durable project files:
- `project/TEAM_BOARD.md`: status, owners, tasks, dependencies and test evidence.
- `project/DECISION_LOG.md`: proposals, accepted decisions and approval references.
- `project/SESSION_HANDOFF.md`: exact current state, unfinished work, blockers and recommended next action.

Also:
- Run `git status` and report uncommitted changes accurately.
- Do not create a commit unless the canonical gate passes.
- Do not leave undocumented or untracked generated files.
- Clearly distinguish completed, in-progress, blocked and proposed work.

## Status meanings

- `BACKLOG`: approved but not started.
- `READY`: dependencies and acceptance coverage are ready.
- `IN_PROGRESS`: an owner is actively working.
- `REVIEW`: implementation is ready for independent review.
- `ACCEPTANCE`: code review passed; Iniya is validating user behavior.
- `BLOCKED`: cannot proceed without dependency or decision.
- `DONE`: all definition-of-done requirements are evidenced.
- `PROPOSED`: not approved; do not implement as binding scope.

## Weekly/periodic summary

When a meaningful milestone or set of tasks is completed, Arul prepares:
- What changed in user-visible terms
- Acceptance IDs passed and failed
- Review outcomes
- Quality gate status
- Known defects and risks
- Decisions needing the human product owner
- Next recommended tasks

Do not manufacture a calendar cadence unless the human requests one; work is event-driven by actual backlog and milestone progress.


## Cloud-first routing

At task assignment, Arul determines whether each task can run in cloud:
- If it can, keep the task in cloud.
- If it requires macOS/Xcode/native GUI or Apple-specific services, create a Mac runner queue entry.
- Do not block other cloud tasks while a Mac request waits.
- Tie every Mac result to the exact branch and commit SHA.

At session startup, read `execution/CLOUD_FIRST_EXECUTION_MODEL.md` and reconcile `project/MAC_RUNNER_QUEUE.md`. At session close, update Mac queue statuses and identify requests that became stale.

Never represent the connected Mac folder as the same working tree as the cloud clone. Git is the synchronization mechanism.

## GitHub macOS CI cadence

For every code PR, Arul ensures the validated GitHub macOS CI workflow runs on the exact head commit. Iniya checks the relevant test result bundle; developers diagnose failures in cloud. The team must not request the user's personal Mac for work already covered by the GitHub macOS workflow.

The local Mac queue is used only when hosted CI cannot perform the required check.
