# Mac Runner Queue

**Purpose:** Queue work that specifically requires the user's local Mac. Cloud-capable work must continue without waiting for this queue.

## Queue protocol

Every entry must include task ID and owner, why macOS is required, branch and exact commit SHA, exact commands or GUI workflow, prerequisites/permissions, expected logs/screenshots/results, status and artifact references.

Statuses: `QUEUED`, `READY`, `RUNNING`, `PASSED`, `FAILED`, `BLOCKED`, `CANCELLED`, `STALE`.

A successful result is tied to the exact commit SHA. Any subsequent relevant code change makes the old validation `STALE` until rerun.

## Queue

| Request ID | Task | Owner | Branch | Commit SHA | Required Mac work | Status | Evidence |
|---|---|---|---|---|---|---|---|
| — | No requests yet | — | — | — | — | — | — |

## Safety rules

- Use the designated development checkout only.
- Default to read-only validation.
- Do not access personal files or unrelated repositories.
- Do not change system settings, certificates, signing identities or Keychain entries without explicit human approval.
- Do not execute destructive commands.
- Do not treat a Mac request as permission to modify source code.
- Cloud team must continue other work while a Mac request is queued.
