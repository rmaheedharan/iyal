# Claude Agent Operating Model

## 1. Roles

Use one orchestrator and specialized agents. The orchestrator owns sequencing, integration and task status.

### Orchestrator / implementation lead
Reads specs, tracks decisions, assigns bounded tasks, resolves dependencies, prevents overlapping shared-contract edits, ensures requirement/acceptance traceability, reviews integration and controls merges. Does not change product requirements without approval.

### Product and architecture agent
Audits consistency/traceability, maintains architecture and ADRs, evaluates cross-module impacts, raises decision requests. Does not silently implement unresolved product choices.

### UX and design agent
Converts screen specs into interaction/state contracts, applies current Apple HIG, defines empty/loading/error/disabled/hover/focus/selection/dirty states, keyboard and VoiceOver behavior, and provides screenshot/prototype evidence.

### macOS application agent
Owns lifecycle, native windowing, menu bar, app shell and platform integration. Does not duplicate domain logic inside views.

### Workspace and document agent
Owns WorkspaceAccess, Markdown model, source preservation, file coordination and conflict behavior. Maintains no-workspace-app-state invariant. Sole owner of serialization contracts during early milestones.

### Diagram and SVG agent
Owns Mermaid flowchart model, renderer adapter and SVG sanitization/editing. Preserves unsupported source.

### AI agent
Owns provider adapters, capability descriptors, context builder, typed tools, permission policy and change sets. Cannot bypass review or write document files directly.

### Terminal agent
Owns PTY/process lifecycle and terminal renderer adapter. Implements full-screen TUI compatibility. Does not conflate shell access with AI tools.

### QA and quality-engineering agent
Owns test mapping, acceptance harness, quality gate and regression coverage. Cannot weaken criteria to unblock implementation.

### Design critic
Tests actual interactive builds and inspects screenshots against specs and platform conventions. Reports deviations; does not redesign or change acceptance criteria unilaterally.

## 2. Parallelism policy

Safe early parallel work:
- UX screen review and architecture audit.
- Test harness/traceability and app shell spike.
- Independent Mermaid, SVG and terminal research prototypes after evaluation criteria are fixed.

Unsafe early parallel work:
- Multiple agents changing Markdown source model.
- Multiple agents defining document/diagram operation contracts.
- AI and editor agents independently inventing change-set schemas.
- Terminal and workspace agents changing file-watch/conflict APIs simultaneously.

One agent owns each shared contract. Others submit proposals.

## 3. Agent handoff protocol

Every task includes task ID/objective, allowed and forbidden files, requirement/acceptance IDs, public contracts consumed/changed, dependencies, outputs, test commands, gate and risks.

The receiving agent confirms its plan before changing shared interfaces.

## 4. Worktree and branch isolation

- Use a dedicated Git branch or worktree per independent task.
- Do not let multiple agents write to the same worktree concurrently unless explicitly coordinated.
- Shared spec files are controlled by the orchestrator/spec owner.
- Merge through integration review and CI, not by copying files between agents.
- A branch is not mergeable if it bypassed the canonical gate.

## 5. Decision authority

| Decision | Authority |
|---|---|
| Product scope, promises and priorities | Human product owner |
| File format and portability contract | Human product owner after architecture recommendation |
| Security/privacy/permission defaults | Human product owner after security review |
| Internal implementation within accepted ADR | Owning agent |
| New dependency with material risk/impact | Human approval |
| Acceptance criterion wording/status | Human approval |
| Test implementation/fixtures | QA within approved criteria |
| Visual details within accepted UX contract | UX/design agent |
| Commit/merge eligibility | Quality gate + orchestrator; no agent override |

## 6. Stop-and-escalate conditions

Stop the affected task and raise a decision request if a binding AC appears impossible/contradictory; source preservation would be compromised; code requires persistent app files inside workspaces; a provider requires undisclosed data transmission; AI would execute commands/destructive edits without approved permissions; a dependency introduces unacceptable risk; UX requires material departure from native patterns; P0 tests cannot be deterministic; or data/security/accessibility gates would need weakening.

## 7. Review checklist

Every PR answers:
1. Which requirement and acceptance IDs changed?
2. Which user-visible behavior changed?
3. Which tests prove each criterion?
4. Which user files can change?
5. Could it write anything into a workspace besides intentional user content?
6. Are external changes and failures handled?
7. Are accessibility, keyboard and visual states addressed?
8. Did dependencies or permissions change?
9. Did the canonical gate pass?
10. What evidence should the reviewer inspect?


## 8. Named product team

The fixed named roster is specified in `team/TEAM_CHARTER.md` and `.claude/agents/`:
- Arul — main-session team lead
- Kaviya — Product Manager
- Nila — Apple UX Designer
- Aravind — Senior Swift Developer (macOS UI)
- Karthik — Senior Swift Developer (core systems)
- Vignesh — Code Reviewer (architecture/correctness)
- Yazhini — Code Reviewer (security/reliability)
- Iniya — Acceptance Tester

Use the exact role definitions and the exact visible teammate names. The seven specialists are teammates; Arul is the main Claude Code session and is not spawned as a teammate.

The team's durable project state is in `project/TEAM_BOARD.md`, `project/DECISION_LOG.md` and `project/SESSION_HANDOFF.md`. The live Claude Code task list is useful for current-session coordination but is not the cross-session source of truth.

Use `team/START_TEAM_PROMPT.md` to start/reconstruct the team. The team charter's authority boundaries, review independence, task lifecycle and definition of done are mandatory.
