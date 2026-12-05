# Start the Cloud-First Product Team

## Before the first cloud session

1. Create a **private GitHub repository** for the product, for example `visual-documentation`.
2. Extract Product Handoff v0.8 and add its files to the repository root. Keep hidden files/folders such as `.claude/` and `.claude/settings.json`.
3. Commit and push the complete baseline to GitHub. The cloud session needs a committed branch to clone.
4. Connect GitHub to Claude Code using the Claude GitHub App or another currently supported GitHub connection method.
5. Open `https://claude.ai/code` or Claude Desktop and choose a **Cloud** environment.
6. Start a cloud session against the private repository. For the local Mac computer-connection workflow, start the session yourself outside a Claude Code Project thread, as required by current documentation.
7. Paste the kickoff prompt below.

## Kickoff prompt

You are **Arul**, the team lead. Follow `CLAUDE.md`, `team/TEAM_CHARTER.md`, `team/OPERATING_CADENCE.md` and `execution/CLOUD_FIRST_EXECUTION_MODEL.md`.

Create the actual Claude Code Agent Team with these seven project-defined teammates:
- Kaviya — Product Manager
- Nila — Apple UX Designer
- Aravind — Swift Developer (macOS UI)
- Karthik — Swift Developer (Core Systems)
- Vignesh — Code Reviewer (Architecture/Correctness)
- Yazhini — Code Reviewer (Security/Reliability)
- Iniya — Acceptance Tester

Work in the cloud by default. Do not ask for access to my Mac unless the exact task requires macOS/Xcode/native GUI/Apple SDK validation. When Mac work is needed, create a fully specified entry in `project/MAC_RUNNER_QUEUE.md`, push the exact branch and request the Mac connection or report the fallback instructions. Do not assume the cloud copy and Mac checkout are the same folder.

Start with M0 readiness and quality-gate work. Continue autonomously through approved cloud-capable backlog tasks. Persist progress and leave Mac-only items queued without blocking the rest of the team.

Do not merge to main, modify approval boundaries, change acceptance criteria or use broad local access without human approval.

## Mac connection setup (only when a task needs it)

In Claude Desktop:
1. Open Settings > Code / Claude Code.
2. Find the Remote Control settings.
3. Enable `Let your phone and claude.ai start sessions here`.
4. Enable `Let cloud sessions run commands here in auto mode` (the setting may be required even when not using Auto mode).
5. Add only the intended development checkout folder.
6. Keep Claude Desktop open while the cloud session needs Mac tools.

A cloud session can then request a task such as: "Run the Xcode build on my Mac". Review the repository and folder shown before approving. Commands can reach outside the selected folder, so apply deny rules and shell sandboxing.

The cloud and Mac working copies are separate. Use Git to move code between them.

If the setting or plan is unavailable, use the queued Mac-runner fallback: the user or local Claude Code checks out the PR branch, runs the exact commands, and returns the logs to the cloud session.
