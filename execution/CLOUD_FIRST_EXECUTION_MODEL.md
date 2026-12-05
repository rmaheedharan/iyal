# Cloud-First, Mac-on-Demand Execution Model

**Status:** Product/team execution policy  
**Default execution location:** Cloud  
**Local Mac access:** Explicitly requested only for platform-specific tasks  
**Repository source of truth:** GitHub remote and protected branches

## 1. Objective

The team should perform the overwhelming majority of planning, design, implementation, code review, test authoring, documentation and coordination in cloud sessions.

The user's Mac is a specialized execution/validation resource. The team must request access only when a task requires macOS, Xcode, Apple frameworks, signing/provisioning, a real native app launch, or a Mac-specific GUI/accessibility check that cannot be proven in the cloud.

Do not keep the Mac permanently occupied. Do not treat the Mac as the default coding environment.

## 2. Environment responsibilities

### Cloud is the default

Use cloud sessions for product management and backlog planning; UX research and screen specifications; architecture research and ADRs; Swift source editing/refactoring where code does not require Apple frameworks to execute; portable document/domain logic and tests; AI provider contract and mock tests; test design and traceability; code/security review; documentation; CI configuration; Git branch and PR preparation; and any work that does not require local Mac resources.

A cloud Linux VM must not be assumed to support `xcodebuild`, AppKit, SwiftUI runtime, Simulator, Keychain, macOS signing, notarization or native GUI testing. Check the actual environment. If it cannot execute a macOS-specific check, route that check to the Mac.

### Mac is on demand

Request Mac execution only for:
- `xcodebuild` and macOS target builds that need Apple SDKs
- AppKit/SwiftUI compilation and runtime validation
- Native app launch and window/menu/focus behavior
- Actual macOS UI acceptance and VoiceOver checks
- Xcode-based UI tests and simulator/device-specific checks where relevant
- Keychain behavior and macOS security-scoped bookmark behavior
- PTY behavior and terminal integration on the target macOS version
- Code signing, provisioning, notarization and packaging
- Performance/memory profiling meaningful only on the target Mac
- GUI-only inspection or interaction that cannot be reliably automated in cloud

Before requesting Mac time, the owning agent must state exactly which Mac-only command/check is necessary, why cloud execution is insufficient, the required branch/commit, expected outputs and resource needs. Batch Mac checks where practical.

## 3. GitHub is the handoff boundary

GitHub is the authoritative integration point between cloud and Mac copies.

Required workflow:
1. Keep the main branch protected.
2. Each independently implemented task gets a dedicated branch or pull request.
3. The cloud session clones the remote repository and works in its isolated branch/environment.
4. Cloud changes are pushed to GitHub; do not assume they appear in a local Mac folder automatically.
5. When a Mac check is needed, Arul requests a Mac validation task for the exact branch and commit SHA.
6. The Mac checkout fetches and checks out that exact branch/commit.
7. Run only the requested Mac-specific checks and save logs/screenshots/test results as review artifacts.
8. Send results back to the cloud session and attach them to the PR/task.
9. If code changes after Mac validation, the previous result is stale; rerun relevant Mac checks against the new commit.
10. Merge only after reviewers, acceptance tester, quality gate and human merge policy requirements pass.

Do not have cloud and Mac copies independently edit the same branch simultaneously. The Mac runner should normally be read-only for validation. If a fix is needed locally, create a separate branch/commit and push it, then let the team reconcile it.

## 4. Mac task request protocol

Maintain `project/MAC_RUNNER_QUEUE.md`.

Every request includes task ID and owner; why the check requires macOS; repository and branch; exact commit SHA; exact commands or UI workflow; required app/tools/permissions; expected artifacts and output paths; resource constraints; whether read-only or source edits are allowed; data/security considerations; result status and artifact references.

Statuses:
`QUEUED`, `READY`, `RUNNING`, `PASSED`, `FAILED`, `BLOCKED`, `CANCELLED`, `STALE`.

A task with status `PASSED` becomes `STALE` as soon as its tested commit changes.

The Mac queue is a request channel, not a promise that a computer is always available. If the Mac is offline or Claude Desktop is closed, cloud work continues and the Mac-only task remains queued.

## 5. Connect a cloud session to the Mac using Claude Desktop

Claude's cloud-session computer connection can let a cloud session use tools and files on a connected Mac through Claude Desktop.

Current documented prerequisites (re-check before setup):
- An eligible Claude plan; current documentation lists Pro, Max and Ultra for this personal computer connection.
- Start a cloud session yourself outside a Claude Code Project thread for this connection flow.
- Claude Desktop at the documented minimum version (current docs specify v5.11492.5 or later; verify current requirement).
- Claude Desktop remains open while the cloud session uses the computer.
- In Claude Desktop Settings > Code / Claude Code > Remote Control, enable:
  - `Let your phone and claude.ai start sessions here`
  - `Let cloud sessions run commands here in auto mode`
- Add only the intended development checkout folder to the allowed folder list.
- Approve the specific connection/session request only after checking the repository and folder.

Important security note: commands start in the selected folder, but the connected computer can potentially reach files outside that folder. Auto mode can run commands and edit files without asking. Add local deny rules, enable shell sandboxing where supported, and do not connect a personal Mac with broad access casually. Do not expose personal documents, passwords, unrelated repositories or signing credentials unnecessarily.

The cloud repository copy and selected local folder are separate copies. Use Git fetch/checkout/push to synchronize; never assume the cloud session's edits automatically appear in the Mac folder.

Official setup reference:
https://code.claude.com/docs/en/claude-code-on-the-web

## 6. Safe fallback when Mac connection is unavailable

If the plan, Desktop version, project type or network does not support the computer connection:
- Continue all cloud-capable work.
- Keep the Mac-only check in `MAC_RUNNER_QUEUE.md`.
- Push a branch/PR with exact build/test instructions.
- The user or a separate local Claude Code session checks out the PR branch, runs the commands and returns logs/results.
- The cloud team analyzes failures and prepares fixes.

Do not block the entire team because one Mac-only test is waiting.

## 7. Agent-team behavior

The named team remains:
- Arul — Team Lead
- Kaviya — Product Manager
- Nila — Apple UX Designer
- Aravind — Swift Developer (macOS UI)
- Karthik — Swift Developer (Core Systems)
- Vignesh — Code Reviewer (architecture/correctness)
- Yazhini — Code Reviewer (security/reliability)
- Iniya — Acceptance Tester

Expected routing:
- Arul: cloud orchestration; requests Mac validation when required.
- Kaviya, Nila, Vignesh, Yazhini: cloud by default.
- Aravind and Karthik: cloud implementation by default; Mac for Apple SDK/runtime validation.
- Iniya: cloud test authoring and portable suites; Mac for native acceptance results.

Agent Teams must be spawned in an interactive Claude Code session. In cloud sessions, use repository agent definitions and enable `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1`. If the cloud session does not spawn an actual team, stop and report the limitation rather than pretending a team exists.

## 8. Cloud autonomy and permissions

The team may autonomously read/modify its assigned repository branch, run approved setup/build/test commands in cloud, open draft PRs, request reviews and continue work after the user closes the browser, subject to cloud session lifecycle/limits.

The team must not autonomously merge to protected main, change binding requirements/acceptance criteria, broaden Mac access, change local security settings, sign/notarize/release, execute destructive scripts on the user's Mac, or store secrets in repository files.

Use the least-permissive cloud network policy that allows the task. Prefer restricted network access; expand only for specific dependency/provider needs. Never commit API keys or certificates.

## 9. Cost and capacity

Cloud execution consumes Claude usage limits. Each teammate has its own context and increases token consumption. Use parallel teammates only when work is genuinely independent; use one agent or a smaller subgroup for sequential/same-file tasks.

The seven roles define available responsibilities, not a requirement to keep all seven agents active continuously.

## 10. Mac is not an always-on server

The Mac is called only when needed and only while the connection is active. If the Mac sleeps, loses network, Claude Desktop closes or access is revoked, Mac-only work pauses safely while cloud-capable work continues.

## GitHub-hosted macOS runners (primary automated Mac layer)

Before requesting the personal Mac, use GitHub-hosted macOS Actions runners for Xcode builds and automated macOS tests. These are ephemeral CI VMs triggered by repository events; they are not interactive Claude teammates and do not replace cloud development. The exact runner workflow is defined by `execution/GITHUB_MACOS_RUNNER_STRATEGY.md`.

The personal Mac is now the third-line resource: use it only for human interactive review, local-only capabilities or failures that cannot be reproduced on hosted runners.
