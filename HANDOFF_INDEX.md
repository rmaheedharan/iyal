# IYAL — Handoff Index

IYAL's product name is approved: **IYAL (இயல்)**. Its identity and positioning are documented in `product/BRAND_IDENTITY.md`.

Start here:
1. README.md
2. product/PRODUCT_VISION.md
3. product/PRODUCT_REQUIREMENTS.md
4. ux/UX_SPECIFICATION.md
5. design-system/DESIGN_SYSTEM.md
6. architecture/ARCHITECTURE_OVERVIEW.md
7. agents/CLAUDE_AGENT_PLAYBOOK.md
8. qa/ACCEPTANCE_TESTS.md

Screen-level specs are under `ux/screens/`. Proposed architecture decisions are under `architecture/adrs/`.

Important: This handoff has evolved through v0.5. Binding product decisions and accepted ADRs are authoritative; proposed technologies and open questions must be validated and approved before they become binding.

## Mandatory acceptance-driven engineering

- `acceptance/ACCEPTANCE_GOVERNANCE.md`
- `acceptance/ACCEPTANCE_SPECIFICATION.md`
- `acceptance/TEST_MAPPING_AND_COVERAGE.md`
- `automation/QUALITY_GATE_PIPELINE.md`
- `automation/COMMIT_POLICY.md`

These policies are mandatory for all agents and all changes.

## Integrated terminal

- `ux/screens/UX-19-INTEGRATED-TERMINAL.md`
- `acceptance/ACCEPTANCE_SPECIFICATION.md` (AC-TERM-*)
- `architecture/ARCHITECTURE_OVERVIEW.md`

The terminal is a real PTY-backed subsystem and must support interactive TUIs.

- `architecture/adrs/ADR-004-WORKSPACE-STATE-ISOLATION.md` — binding decision: all app-managed state stays outside repositories; no `.gitignore` dependency.
- Workspace cleanliness requirements and tests: `AC-WORK-008` through `AC-WORK-015` in acceptance and QA documents.


## Implementation blueprint v0.5

- `implementation/IMPLEMENTATION_BLUEPRINT.md` — master execution blueprint and binding constraints.
- `implementation/TECHNOLOGY_STRATEGY.md` — candidate stack, rationale and technical references.
- `implementation/REPOSITORY_STRUCTURE.md` — proposed repository and module structure.
- `implementation/DELIVERY_ROADMAP.md` — milestones M0–M8 and exit gates.
- `implementation/IMPLEMENTATION_BACKLOG.md` — initial epic/task breakdown.
- `implementation/AGENT_OPERATING_MODEL.md` — agent roles, ownership, parallelism and decision rights.
- `implementation/QUALITY_ENGINEERING_PLAN.md` — engineering acceptance IDs and quality-gate implementation.
- `implementation/OPEN_TECHNICAL_DECISIONS.md` — open ADRs and required spikes.
- `implementation/ARCHITECTURE_SPIKE_PLAYBOOK.md` — repeatable spike process and evaluation scorecard.
- `implementation/CLAUDE_CODE_KICKOFF_PROMPT.md` — ready-to-paste Claude Code kickoff prompt.


## Cloud-first execution v0.8

- `execution/CLOUD_FIRST_EXECUTION_MODEL.md` — cloud default, Mac-only routing, Git handoff and security boundaries.
- `execution/CLOUD_SESSION_START.md` — setup steps and ready-to-paste cloud kickoff prompt.
- `project/MAC_RUNNER_QUEUE.md` — durable queue of requests that require local macOS/Xcode execution.

## GitHub-hosted macOS runners v0.9

- `execution/GITHUB_MACOS_RUNNER_STRATEGY.md` — primary GitHub macOS CI policy, runner choices, security, cost and operating flow.
- `execution/github-actions/MACOS_CI_WORKFLOW_TEMPLATE.yml` — starter workflow template to adapt once the Xcode project and scheme exist.
- `project/GITHUB_MACOS_RUNNER_POLICY.md` — concise runner governance.
