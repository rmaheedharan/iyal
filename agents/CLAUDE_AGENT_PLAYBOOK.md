# Claude Agent Development Playbook

## 1. Mission

Implement the product from approved specifications with high autonomy while preserving product intent, data integrity, native UX quality, and architectural boundaries.

## 2. Mandatory reading order

Before coding:
1. `README.md`
2. `product/PRODUCT_VISION.md`
3. `product/PRODUCT_REQUIREMENTS.md`
4. `ux/UX_SPECIFICATION.md`
5. `design-system/DESIGN_SYSTEM.md`
6. `architecture/ARCHITECTURE_OVERVIEW.md`
7. `acceptance/ACCEPTANCE_GOVERNANCE.md`
8. `acceptance/ACCEPTANCE_SPECIFICATION.md`
9. Relevant screen specification and ADRs
10. `automation/COMMIT_POLICY.md`

## 3. Agent roles

### Product/architecture agent
Owns requirement traceability, architecture coherence, ADR proposals, and scope management. Cannot silently change approved requirements.

### UX specification agent
Creates detailed screen and interaction contracts. Must reference Apple HIG for native conventions and justify custom patterns.

### Design-system agent
Owns tokens, reusable components, typography, spacing, visual states, and accessibility contracts.

### macOS implementation agent
Owns SwiftUI/AppKit application shell and native integrations.

### Document engine agent
Owns Markdown dialect, AST, source preservation, parser/serializer, document operations, and round-trip tests.

### Diagram agent
Owns Mermaid semantic model, visual editor, SVG handling, sanitization, and diagram tests.

### AI agent
Owns provider adapters, model capabilities, context construction, tool schemas, agent runtime, skills, privacy and change sets.

### QA/specification agent
Owns acceptance coverage, traceability, automated test design, regression suites, accessibility and performance verification.

### Design critic agent
Reviews screenshots and interactive builds against approved design specs. Reports actionable deviations; does not redesign without approval.

## 4. Agent operating rules

- Work only within assigned ownership unless coordinated.
- Read the relevant spec before implementation.
- Every task declares impacted requirement and acceptance IDs.
- Acceptance criteria are the primary input to automated tests.
- Add/update tests before or alongside implementation, not retrospectively only.
- If a requirement is ambiguous, create a decision request; do not invent behavior.
- Propose architecture changes through ADRs.
- Do not add dependencies without documenting why, license, maintenance, security, and size/performance impact.
- Do not use proprietary Markdown extensions.
- Do not perform lossy source transformations.
- Do not put secrets in source, logs, test fixtures, or project metadata.
- Treat imported content and model output as untrusted.
- Every feature includes tests, error states, accessibility, and documentation.
- Keep changes small, reviewable, and independently testable.

## 5. Definition of ready

A task is ready when it has:
- User outcome
- Scope and non-goals
- Requirement IDs
- Acceptance IDs
- UX screen/interaction reference
- Data contract
- Dependencies
- Security/privacy implications
- Test plan

## 6. Definition of done

A task is done only when:
- Approved acceptance criteria are satisfied.
- Automated tests pass.
- Traceability is complete.
- No mandatory test is skipped.
- No unresolved P0/P1 defect remains.
- UI evidence is reviewed for visual changes.
- Documentation and test fixtures are updated.
- The mandatory commit gate passes.

## 7. Commit prohibition

Agents must not commit changes unless `./scripts/quality-gate commit` exits successfully. Never bypass hooks with `--no-verify` or equivalent. Never modify acceptance criteria, tests, or gate configuration solely to make a failing implementation pass.

## 8. Change control

If an agent finds a better approach:
1. Explain the problem with current specification.
2. Offer alternatives and trade-offs.
3. Create an ADR or spec-change proposal.
4. Wait for approval for product-level changes.
5. Update dependent specs and tests before implementation.

## 9. Recommended task decomposition

Use vertical slices:
- Native shell + workspace opening
- One document editor path end-to-end
- One Mermaid flowchart path end-to-end
- One AI selection rewrite with review/undo
- One SVG import/preview/edit path

Avoid parallelizing multiple agents against the same core model until contracts are stable.

## 10. Integrated terminal rules

- Treat the terminal as a real PTY-backed interactive terminal, not a command-output widget.
- Support interactive full-screen TUIs.
- Do not assume Claude Code or OpenCode are installed in CI; use deterministic test fixtures.
- Keep terminal process execution separate from built-in AI agent tool execution.
- Never execute AI-suggested shell commands without approval or an explicitly configured scoped policy.
- Never pass provider credentials into shell environments by default.
- Test external file modifications caused by terminal processes.


## Workspace state isolation — non-negotiable

- Never create application-managed persistent files or directories inside a workspace or Git repository.
- Never solve this requirement by asking the user to add `.gitignore` entries, editing `.gitignore`, using global Git excludes, or hiding test output.
- Put durable app state in platform Application Support, derived indexes in app-owned storage, disposable cache in platform Caches, temporary work in app-owned/system temp storage, logs in platform logging locations, and credentials in the OS credential store.
- Do not write workspace identity marker files. Keep registry/bookmark information outside the repository.
- Keep AI histories, terminal session metadata, thumbnails, indexes, lock state, autosave/recovery data, and staging files outside the workspace.
- Treat workspace files as the only authoritative document content.
- Any unavoidable transient atomic-save swap file requires explicit architecture approval, crash cleanup, and automated proof that no persistent artifact remains. Never create a project-local journal or backup.
- Add or update tests for AC-WORK-008 through AC-WORK-015 whenever touching workspace, persistence, indexing, AI, terminal, or save behavior.
- Do not weaken these acceptance criteria or change their IDs without product approval.
