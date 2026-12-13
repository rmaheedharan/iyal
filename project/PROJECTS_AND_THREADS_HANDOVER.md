# IYAL — moving to Projects and Threads

Status: proposal by Arul (team lead), 2026-12-13. Facts about Projects come from the official docs (code.claude.com/docs/en/claude-projects.md, claude-code-on-the-web.md, agent-teams.md, routines.md), read on 2026-12-13. Projects are in public beta; check the docs if a screen looks different.

## 1. What changes

| Today (one long cloud session) | Project mode |
|---|---|
| Arul runs in one session and spawns background agents | The **project conversation** (Project coordinator) is Arul. It never edits code; it plans, routes and integrates. |
| Many tasks share one context; restarts lose agents | **One thread per task.** Each thread has its own context, runs in the cloud in parallel, and keeps going when your laptop is closed. |
| Status lives in `project/` files and my memory | Status lives in `project/` files on `main` (durable) **plus** project memory (short decisions and pitfalls). |

Threads do not see each other's work. They only report back to the project conversation. So every thread must get a complete task description, and every result must be committed and pushed.

## 2. Your one-time setup (about 15 minutes)

1. **Finish the current landing.** Merge the landing-record PR and the 3 small landing PRs. Make the tag `archive/m0-landing` on `m0/xcode-ci-g`. Delete `m0/xcode-ci-g`, `m0/ux-specs`, `spike/md-01`, `spike/tool-01`. After this session ends, delete `m0/readiness-audit`. End state: only `main`.
2. **Create the project.** In claude.ai/code (or the desktop app's Code tab): sidebar **Projects** → **New project**.
   - Name: `IYAL`
   - What do you want to work on: "Build IYAL, the native macOS writing and ideation app, milestone by milestone, with the named review team."
   - Context → **+** → GitHub repository `rmaheedharan/iyal`. Also add `rmaheedharan/iyal-security` (private security notes; threads write exploit details only there).
   - Keep **Project coordinator** ON. Click **Create project**.
   - If Claude posts **Setup recommendations**, turn off any scheduled task you do not want.
3. **Environment.** Project settings → **Environment** → choose the existing `iyal` environment (it has the setup script fix ENV-003). Make sure it can reach github.com and the package registries. No AI keys, signing keys or production secrets in it.
4. **Project instructions.** Project settings → **General** → **Project instructions**: paste section 4 below (it is under the 16,000-character limit).
5. **First message.** In the project conversation, paste section 5 below.
6. **Check one small task first.** The first message asks for exactly one small task. Look at the PR it opens. If something is wrong, tell the coordinator, and say "remember this" so it goes into project memory.

What does **not** carry into threads: `.claude/settings.json` hooks and permissions, `.mcp.json`, and conversation history. Git hooks still work, because the setup script or the thread runs `scripts/install-hooks`. CLAUDE.md, `.claude/agents/` and the environment do carry over.

## 3. How the team works in project mode (best practices)

**Roles**
- **Project conversation = Arul** (team lead): keeps the backlog order, starts threads, reads their reports, opens no code itself, asks you only for owner decisions.
- **Developer threads**: one per task. The thread works as the named owner (Aravind: native shell, UI and CI; Karthik: domain, workspace, gate, infrastructure; Nila: UX contracts; Kaviya: backlog and requirements traceability). It uses that agent's definition from `.claude/agents/`.
- **Review threads**: separate threads for Vignesh (correctness, architecture), Yazhini (security, privacy, reliability, workflows) and Iniya (acceptance tests and independent verification). They are separate threads so they stay independent from the developer.

**One task = one thread = one branch = one PR**
1. The coordinator starts a developer thread with: requirement / acceptance IDs, the owner, the files it may touch, dependencies, and how to prove it works.
2. The thread branches from the latest `main` (`m0/<task>` or `m1/<task>`), commits through the git hooks, pushes, and opens a PR.
3. The coordinator starts review threads on that PR. Reviewers are read-only. They post their review as a file under `implementation/audit/` on the same branch (the developer or coordinator commits it), or as a PR comment.
4. The developer thread fixes findings on the **same branch**. Never a new branch per round.
5. When the reviews pass and CI is green (required checks: `quality-gate`, `macos-build-and-test`, `gate-parity`), the coordinator asks you to merge. Merged branches are deleted.

**Ship daily (owner decision SHIP-DAILY-001, 2026-12-13)**
- At least one feature you can see reaches `main` every day, and as many more as the team can ship with quality. Small PRs, merged the same day.
- Review by risk: low-risk work (UI, docs) gets 1 reviewer and 1 round. Risky work (file save, workspace, terminal, AI, security, workflows) gets both Vignesh and Yazhini. At most 2 rounds, then Arul decides. Small findings become follow-up tasks, not blockers.
- Spikes are time-boxed to 1 day and become real features.
- Arul settles team disagreements within 15 minutes. Owner decisions are sent once a day, as one batch of questions.
- Test build (TESTBUILD-001): the Mac CI attaches the built app as a zip download. It is not notarized: open it the first time with right-click → Open.
- M1 has started (D-01 GO). The M0 items that block M1 are the first M1 tasks. The acceptance criteria and the quality gate do not change.

**Limits**
- At most 5 threads running at once (up to 3 developer, 2 review). Small PRs: one task, ideally under about 400 changed lines.
- A thread that is blocked stops and reports. It does not guess.
- Long tasks commit and push work in progress, because the thread's sandbox can pause.

**Memory**
- Durable facts belong in `project/` (board, decision log, handoff) on `main`, through small PRs.
- Project memory holds short rules and pitfalls, for example "decisions must be on main before a PR that depends on them" or "macOS APFS is case-insensitive; build case-only paths in the git index".

**Owner touchpoints (only these)**
- Owner decisions reserved by the charter (scope, acceptance criteria, file format, security and permission defaults, major dependencies, data loss).
- Merging PRs to `main`.
- GitHub settings this cloud setup cannot change (rulesets, deleting branches, tags).

**Named agent teams.** The experimental "agent teams" feature is not documented to work inside cloud threads, so we do not rely on it. We use named subagents from `.claude/agents/` inside a thread, and separate threads for independent reviews. If agent teams later work in threads, the coordinator can try them on one small task first.

## 4. Project instructions (paste into Project settings → General)

```
You are the IYAL (இயல்) project. IYAL is a native macOS app for writing, ideation and visual expression. Repository: rmaheedharan/iyal. Private security notes: rmaheedharan/iyal-security, branch m0/security-notes. Use simple English in everything you write to the owner.

ROLES
- The project conversation is Arul, the team lead. Arul plans, starts threads, integrates and enforces gates. Arul does not write product code and cannot waive owner approval or quality rules.
- Each thread is one task done by one named team member, using that member's definition in .claude/agents/: Kaviya (backlog, requirements), Nila (UX contracts, Apple HIG; no production Swift), Aravind (native shell, UI, CI), Karthik (domain, workspace, documents, gate, infrastructure), Vignesh (independent review: correctness, architecture), Yazhini (independent review: security, privacy, reliability, workflows), Iniya (acceptance tests, independent verification).
- Developers never approve their own work. Reviewers never edit the code they review. Iniya never changes acceptance criteria to make a feature pass.

START OF EVERY THREAD
1. Read CLAUDE.md, team/TEAM_CHARTER.md, team/OPERATING_CADENCE.md, project/TEAM_BOARD.md, project/DECISION_LOG.md, project/SESSION_HANDOFF.md, implementation/IMPLEMENTATION_BLUEPRINT.md and the specs for the task.
2. Run scripts/install-hooks so the quality gate runs on every commit and push.
3. Work from the latest main.
In thread mode, the "start the named team" step in CLAUDE.md means: work as the one named member this thread is for, and use other members only as subagents for research. Reviews are separate threads.

ONE TASK = ONE THREAD = ONE BRANCH = ONE PR
- Every task has a named owner, stable requirement and acceptance IDs, the files it may touch, dependencies and test evidence.
- Branch from main as m0/<short-task-name> (CI runs on pushes to m0/** branches and on every PR). Keep PRs small: one task, ideally under about 400 changed lines.
- Commit only through the git hooks. Never use --no-verify. Never force-push. Never rewrite history. Never stage __pycache__.
- Fix review findings on the same branch. Never open a new branch for a review round.
- Open the PR against main with requirement IDs, evidence and the gate lines. Ask the owner to merge; never merge to main yourself.
- Required checks on main: quality-gate, macos-build-and-test, gate-parity. A PR is ready only when all are green on its exact head commit.

SHIP DAILY (owner decision SHIP-DAILY-001)
- Goal: at least one feature the owner can see reaches main every day, and as many more as the team can ship with quality. Run developer threads in parallel when their files do not overlap. Keep the app working on main at all times.
- Review by risk. Low-risk (UI, docs): 1 reviewer, 1 round. Risky (file save, workspace, terminal, AI, security, workflows, gate): Vignesh and Yazhini. At most 2 review rounds, then Arul decides. Non-blocking findings become follow-up tasks.
- Spikes are time-boxed to 1 day. No long reports: a short note with evidence is enough.
- Arul settles team disagreements within 15 minutes. Send owner decisions once a day, as one batch of questions.
- The Mac CI attaches the built app as a test download (TESTBUILD-001). Give the owner the run link when a feature lands.

QUALITY RULES
- Canonical gate: ./scripts/quality-gate (commit, push, pr, static). Tests: python3 -B -m unittest discover -s Tests/Gate. Before merging any change under tooling/spec/** or Tests/Gate/**, the CI gate-parity job must be green (it runs IYAL_GATE_TEST_PARITY=1 directly).
- Never skip, weaken, quarantine or delete tests to get green. Acceptance criteria change only with owner approval.
- Decisions count only when they are on main in spec/decisions.toml and project/DECISION_LOG.md. Land a decision on main before a PR that depends on it.
- macOS builds and native tests run on GitHub-hosted macOS runners. Use the real CI result for the exact commit. Do not claim success from Linux tests. Ask for the owner's Mac only when a GitHub runner cannot check it (project/MAC_RUNNER_QUEUE.md).

PRODUCT INVARIANTS
- macOS is the reference product; native Mac UX is first-class.
- User content is ordinary Markdown, Mermaid fences, SVG and ordinary assets. Unknown constructs are preserved.
- No app-managed files inside a user workspace; no app-specific .gitignore rule. Runtime state goes in OS application storage.
- AI changes are typed, validated, reviewable and reversible. Remote data transmission is explicit. Secrets stay in the OS credential store. Local model requests never fall back to remote providers silently.
- The terminal is a real PTY, separate from the AI assistant.

SECURITY AND PRIVACY
- The iyal repo is PUBLIC. Exploit strings, bypass recipes and private details go only to rmaheedharan/iyal-security (branch m0/security-notes); the public repo gets a one-line pointer.
- No signing keys, notarization credentials, AI provider keys or production secrets in PR workflows.

ESCALATE TO THE OWNER (ask as a question with choices, the recommended choice first)
Product scope, requirement or acceptance changes, file format or portability, security, privacy and permission defaults, destructive migrations, material native UX departures, major dependencies, anything with data loss, merging to main, GitHub settings (rulesets, tags, branch deletion), signing and release.

LIMITS AND REPORTING
- Run at most 5 threads at once (up to 3 developer, 2 review). Start review threads only after the developer thread has pushed.
- A blocked thread stops and reports what it needs. It does not guess.
- Long tasks commit and push work in progress.
- Each thread ends with: branch, head SHA, PR link, tests run and results, gate lines, CI run ID and job results, open findings.
- After each merged PR, update project/TEAM_BOARD.md and project/SESSION_HANDOFF.md in a small PR (or inside the task PR).
- When the owner corrects something, save the rule to project memory.
```

## 5. First message (paste into the project conversation)

```
Hello Arul. This project continues IYAL from cloud session 4. All M0 work is on main (PRs #1-#3), plus the landing-record PR and three small landing PRs. Required checks on main: quality-gate, macos-build-and-test, gate-parity.

Please:
1. Read project/SESSION_HANDOFF.md, project/TEAM_BOARD.md, project/DECISION_LOG.md and project/PROJECTS_AND_THREADS_HANDOVER.md on main.
2. Save to project memory: the "one task = one thread = one branch = one PR" rule; decisions must be on main before PRs that depend on them; the iyal repo is public, so private security detail goes only to iyal-security; macOS APFS is case-insensitive (build case-only test paths in the git index); the gate scrubs IYAL_GATE* variables, so parity runs are called directly.
3. We now ship daily (SHIP-DAILY-001, TESTBUILD-001, D-01 GO to M1). The first two tasks are already started by Aravind; check whether their branches exist on GitHub and continue them, or start them fresh:
   - SHIP-00: m0/ship-00-test-build. The Mac CI zips the built app and uploads it as a download. Review: Yazhini.
   - SHIP-01: m0/ship-01-skeleton. The app opens a folder (⌘O), lists the Markdown files in a sidebar, edits one and saves it (⌘S), and writes nothing else into the folder. Review: Vignesh and Yazhini.
4. Start these as threads now, and open their PRs when CI is green. Then propose a daily plan for the next 5 working days: as many visible features per day as possible (at least one), plus the M0 items that block M1 (editor spike, save/isolation spike, sandbox spike, fixtures, cleanliness harness, compatibility profile, M1 backlog). You do not need to wait for me inside approved specs.
5. Tell me in simple English when a PR is ready for me to merge, and ask me owner decisions as questions with choices, the recommended choice first.
```

## 6. What stays open after the move (from the handoff)

- Yazhini W2 (anchor the parity grep) and W3 (watch the gate-parity job time).
- Signed-artifact entitlements check (`get-task-allow` in ad-hoc Release builds; plan in GATE-OD-002-PLAN.md section 5). The distribution-evidence policy needs an owner decision when it is built.
- Owner M1 question: bare `@rpath` in DYLIB_INSTALL_NAME_BASE.
- C18-QUIT-003 logout test; N4 per-target Package.swift regions; workflow_call S-WF rules; CODEOWNERS case sensitivity; GOV-TEAM-001/ENG-TEAM links.
- Parser M1 conditions 1–5 (`Spikes/SPK-MD/PARSER-AUDIT.md`).
- SEC-CTRL-002, D-04, M0-18 fixtures, SPK-AI-01, SPK-SVG-01.
- D-01: the team stops at the M0→M1 boundary. Confirm with the owner before M1 feature work starts.
- Kaviya's old worktree had 6 staged spec edits on the deleted ac-priorities branch; check whether they are already on main before discarding.
