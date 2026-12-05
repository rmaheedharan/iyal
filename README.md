# IYAL — Product Handoff

This repository is the source of truth for IYAL's product definition, UX, architecture, autonomous implementation, and quality assurance.

## IYAL product intent

Build a Mac-first, local-first visual documentation application for creating professional documents and diagrams without requiring users to know Markdown, Mermaid, or SVG. The underlying content remains portable and standards-based:

- Markdown for documents
- Mermaid fenced blocks for supported semantic diagrams
- SVG for freeform vector diagrams and illustrations
- Ordinary image assets referenced by relative paths

The application should feel unmistakably at home on macOS. Adopt native Apple interaction patterns by default; introduce custom patterns only when native conventions do not adequately support the product's workflows.

## Confirmed product direction

- Initial platform: macOS, designed and validated on MacBook-class devices.
- Future platforms: web and Windows.
- Primary audience: broad professional documentation users, with engineering and architecture as the initial focus.
- Collaboration: local-first, with Git-based sharing initially.
- AI: bring-your-own-provider/API key; local on-device models where available.
- Editor strategy: document and diagram foundations developed together.
- Development: autonomous, Claude-agent-led implementation with human product/design approval gates.
- Quality ambition: award-worthy craft, usability, accessibility, performance, and reliability.

## Repository map

- `product/` — vision, PRD, scope, requirements, principles
- `ux/` — platform-neutral UX specification and screen-level contracts
- `design-system/` — visual language, tokens, native component rules
- `architecture/` — technical architecture and decision records
- `agents/` — autonomous development operating model and agent contracts
- `qa/` — test strategy and acceptance criteria

## How agents must use this repository

1. Read `product/PRODUCT_REQUIREMENTS.md` and `architecture/ARCHITECTURE_OVERVIEW.md` before implementation.
2. Read the relevant UX screen specification and design-system rules before changing UI.
3. Treat accepted specifications and ADRs as binding.
4. Do not invent proprietary document syntax or silently introduce non-portable Markdown extensions.
5. Preserve unknown or unsupported source content losslessly.
6. Do not make product-level trade-offs without recording a proposal and waiting for approval.
7. Every feature must include tests and relevant UX states.
8. UI work is not complete until screenshot-based visual review has passed.

## Status

These artifacts have evolved through v0.9. Product requirements and accepted ADRs remain the source of truth. They intentionally distinguish confirmed decisions from proposed decisions requiring technical spikes or product approval. Do not interpret a proposed technology as irrevocably selected until its ADR is accepted.

## Mandatory acceptance and commit policy

Acceptance specifications are the primary input to automated tests. No change may be committed unless the canonical commit quality gate passes. See `acceptance/ACCEPTANCE_GOVERNANCE.md`, `acceptance/ACCEPTANCE_SPECIFICATION.md`, `automation/QUALITY_GATE_PIPELINE.md`, and `automation/COMMIT_POLICY.md`.

## Integrated terminal

The product includes a real PTY-backed integrated terminal for interactive shells and external AI TUIs such as Claude Code and OpenCode. See `ux/screens/UX-19-INTEGRATED-TERMINAL.md` and the `AC-TERM-*` acceptance criteria. Terminal execution is powerful and runs with the user's OS privileges; AI-triggered shell commands require explicit approval by default.


## Workspace cleanliness guarantee

The application must not create a hidden app folder, project-local database, cache, index, lock, persistent temp file, or other application-managed state in a workspace. No application-specific `.gitignore` entry should ever be needed. See ADR-004 and acceptance criteria AC-WORK-008 through AC-WORK-015.


## Implementation blueprint (v0.5)

The `implementation/` directory converts the product handoff into a Claude Code execution plan. Read `implementation/IMPLEMENTATION_BLUEPRINT.md` first, then use `implementation/CLAUDE_CODE_KICKOFF_PROMPT.md` to start the readiness and architecture-validation phase. The first action is an audit and spike plan, not a full feature build.


## Cloud-first development (v0.8)

The team is designed to work primarily in cloud sessions and request the local Mac only for Xcode, Apple SDK, native macOS runtime, UI/accessibility, signing or other platform-specific validation. See `execution/CLOUD_FIRST_EXECUTION_MODEL.md` and `execution/CLOUD_SESSION_START.md`. GitHub is the bridge between the cloud clone and the local Mac checkout.

## GitHub-hosted macOS CI (v0.9)

GitHub-hosted macOS runners are now the primary automated Xcode build/test environment. See `execution/GITHUB_MACOS_RUNNER_STRATEGY.md` and its workflow template. Your personal Mac is reserved for special interactive/local checks.
