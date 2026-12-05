# ADR-008: Quality gate profiles and enforced (not honour-based) governance

- **Status:** Proposed. It needs human approval, because it changes settings, introduces CODEOWNERS and a ruleset, and contains a bootstrap exception.
- **Date:** 2026-12-06
- **Proposed by:** Arul, consolidating VG-01…07, VG-26 (Vignesh), YZ-05…07 (Yazhini) and IN-14 (Iniya)
- **Design:** `implementation/QUALITY_GATE_DESIGN.md`

## Context
The commit policy requires a fail-closed gate before every commit. Xcode runs only on macOS, and the team is cloud-first, so a single gate profile either always fails in cloud or silently degrades (VG-01/IN-14). Governance is currently honour-based (YZ-05):
- Hooks can be bypassed with `-n` or `core.hooksPath`.
- Read-only reviewers have Bash.
- Acceptance files are writable by any agent.

## Proposed decision
1. **Environment profiles.**
   - `linux-portable`, `macos-local` and `macos-hosted`.
   - Non-runnable criteria are reported as `DEFERRED_TO_CI` and never counted as passes.
   - Merging requires the `macos-hosted` `pr` profile on the exact SHA.
   - The secret scan, workflow lint and protected-path checks are never deferrable.
2. **CI is the authority.**
   - A single required check, `gate / decision`, aggregates all jobs.
   - The ruleset on `main` has no bypass actors, and CODEOWNERS requires human review of gate, spec, workflow, hook and `.claude/` paths.
3. **Agent-side controls.**
   - `.claude/settings.json` deny rules plus a `PreToolUse` hook blocking `--no-verify`/`-n`/`core.hooksPath`/force-push and writes to protected paths.
   - A read-only Bash allowlist for reviewer roles.
4. **Bootstrap exception (VG-07).** A single recorded exception covers only the commit series that introduces the gate, on `m0/quality-gate`, up to the first commit where the gate passes on itself.

## Consequences
- Cloud commits can land before native tests run, but cannot merge.
- The human owner becomes the code-owner reviewer for protected paths. With a single GitHub identity, the VG-03 review model needs an explicit human decision.
