# Mandatory Commit Policy

## Policy

A code change cannot be committed until the canonical `quality-gate commit` command succeeds.

## Required behavior

1. Git hook invokes the canonical gate.
2. Gate validates specification/test traceability.
3. Gate runs static checks and fast tests.
4. Gate runs impacted acceptance tests.
5. Gate checks that mandatory tests were not skipped.
6. Gate writes a report.
7. Non-zero exit blocks commit.

## CI enforcement

Protect the main branch and require:
- Spec integrity check
- Build/lint/type check
- Unit/component suite
- Impacted acceptance suite
- Security checks
- Required visual review for UI changes

The CI policy is authoritative even if a local hook is bypassed.

## Emergency exception

An emergency bypass is not a normal development path. It requires explicit human approval, documented risk, an issue with owner and expiry, and a follow-up fix. Security, privacy, and data-integrity failures cannot be waived for routine release.

## Agent instruction

Claude agents must never:
- Use `--no-verify`.
- Disable a failing test to proceed.
- Reduce assertions without an approved spec change.
- Modify the gate to make their own change pass.
- Commit when the gate fails.
