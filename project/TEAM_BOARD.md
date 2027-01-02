# IYAL — Team Board

**Board owner:** Kaviya (Product Manager)
**Coordinator:** Arul
**Baseline:** Product handoff as committed at `6a7e07a`. The baseline version is disputed (v0.5, v0.7, v0.9 and v1.0 are all cited); see D-02.
**Current milestone:** M0 — Implementation readiness and architecture spikes
**Last updated:** 2026-12-20
**Board status:** M0 Wave 1 (cloud session 3, 2026-12-06): gate fixes implemented and re-review round 2 in progress. The latest update is the last section of this file.

## Team roster (session of 2026-12-06)

The teammates were spawned as named Agent Team members. Effective models were verified from the session transcripts by checking the model field on every turn.

| Agent | Role | Agent type | Mandated model | Verified model | Session status |
|---|---|---|---|---|---|
| Arul | Team Lead | main session | Opus | claude-opus-5-5 | active |
| Kaviya | Product Manager | product-manager-kaviya | Sonnet | claude-sonnet-5-5 | spawned |
| Nila | Apple UX Designer | apple-ux-designer-nila | Sonnet | claude-sonnet-5-5 | spawned |
| Aravind | Swift Developer — macOS UI | swift-developer-aravind | Sonnet | claude-sonnet-5-5 | spawned |
| Karthik | Swift Developer — Core Systems | swift-developer-karthik | Sonnet | claude-sonnet-5-5 | spawned |
| Vignesh | Reviewer — Architecture/Correctness | code-reviewer-vignesh | Opus | claude-opus-5-5 | spawned |
| Yazhini | Reviewer — Security/Reliability | code-reviewer-yazhini | Opus | claude-opus-5-5 | spawned |
| Iniya | Acceptance Tester | acceptance-tester-iniya | Sonnet | claude-sonnet-5-5 | spawned |

Live teammates exist only for the duration of the interactive session. They do not keep working after it ends.

## M0 board

The full task plan, including requirement/AC IDs and evidence, is in `implementation/IMPLEMENTATION_TASK_PLAN.md`.

| Task ID | Task | Owner | Status | Dependencies | Evidence |
|---|---|---|---|---|---|
| M0-01 | Product/roadmap audit | Kaviya | IN REVIEW | — | `implementation/audit/M0-01-PRODUCT-AUDIT.md` |
| M0-02 | UX/HIG audit | Nila | IN REVIEW | — | `implementation/audit/M0-02-UX-HIG-AUDIT.md` |
| M0-03 | Shell/editor spike plan | Aravind | IN REVIEW | — | `implementation/audit/M0-03-SHELL-EDITOR-SPIKE-PLAN.md` |
| M0-04 | Core systems spike plan | Karthik | IN REVIEW | — | `implementation/audit/M0-04-CORE-SYSTEMS-SPIKE-PLAN.md` |
| M0-05 | Architecture review | Vignesh | DONE (delivered) | — | `implementation/audit/M0-05-…`, `M0-05b-…` |
| M0-06 | Security review | Yazhini | DONE (delivered) | — | Held privately (DOC-SEC-001); stub `implementation/audit/M0-06-SECURITY-REVIEW-HELD-PRIVATELY.md` |
| M0-07 | Acceptance/traceability audit | Iniya | IN REVIEW | — | `implementation/audit/M0-07-…` |
| M0-08 | Readiness consolidation | Arul | REVIEW (owner checkpoint) | M0-02…07 | `implementation/IMPLEMENTATION_READINESS_REPORT.md`, `TECHNICAL_SPIKE_PLAN.md`, `IMPLEMENTATION_TASK_PLAN.md`, `QUALITY_GATE_DESIGN.md`, ADR-005…008 (Proposed) |
| M0-08a | Module contract agreement | Karthik → Aravind | IN PROGRESS (conditionally signed; open: D2, D3-B, D6, D9(b), D10, D11 items 1–3/5) | M0-03, M0-04 | `implementation/audit/M0-08a-MODULE-CONTRACT-AGREEMENT.md` |
| M0-16 | Human decision pack | Kaviya | REVIEW (owner) | M0-01…07 | `implementation/audit/M0-16-HUMAN-DECISION-PACK.md`, `M0-16b-…` (Nila) |
| M0-09…M0-22 | Gate, CI, catalogue, fixtures, spikes, exit | per task plan | **BLOCKED** on Tier A decisions | D-01…D-08 | — |

## Decisions awaiting human approval

**Tier A** (answer first):
- D-01 approval checkpoint rule
- D-02 spec baseline and requirement IDs
- D-03 cloud gate meaning and bootstrap exception
- D-04 agent permission controls and no-secrets rule
- D-05 minimum macOS and Intel support
- D-06 distribution and sandbox
- D-07 project and bundle identity
- D-08 Mac runner isolation

**Time-sensitive:**
- D-09 repository visibility. The repo is public, but `execution/CLOUD_SESSION_START.md` says private.
- D-10 licence

All 47 items are in `implementation/audit/M0-16-HUMAN-DECISION-PACK.md`.

## Blockers

1. **Tier A human decisions are pending.** Nothing past M0-08 can start.
2. **Agent communication limits.** Teammates lack `SendMessage`, so cross-team exchanges are relayed by Arul. There are no shared task-list tools, so this board is the task list.
3. **No `gh` CLI in this environment.** GitHub ruleset and required-check state cannot be read or changed from here.
4. **No commit until the gate exists.** The canonical quality gate does not exist yet, so nothing from this session is committed. The audit and documentation changes are uncommitted (see `project/SESSION_HANDOFF.md`). Committing them requires the D-03 bootstrap exception or explicit owner instruction.

## Lead technical rulings (team authority; PROPOSED until reviewed)

- **TD-003 (editor surface):** resolve it within M0. The fallback is a hold point on the editor surface only. M1 scope is unchanged.
- **Undo:** DocumentEngine owns the byte-exact undo history, and the editor groups transactions. To be confirmed by SPK-ED-02.
- **YZ-26 (Mac runner isolation):** a precondition of the first Mac connection, not of cloud work.
- **Catalogue format:** TOML with a stdlib-only Python validator. This deviates from Iniya's YAML proposal, which she still needs to confirm.

## Completion rule

A task moves to DONE only when the definition of done in `team/TEAM_CHARTER.md` is met and its evidence is linked.

## Execution environment policy

The team works cloud-first. The Mac is requested only for Apple SDK, Xcode, native-runtime or platform checks, and all such work is tracked in `project/MAC_RUNNER_QUEUE.md`. **This session ran on the owner's local Mac, for documentation only.** There are no Mac-runner queue entries yet; the first entry needs D-08.

## Update — M0 checkpoint answered (2026-12-06, later in the same session)

The product owner has answered Tier A. The details are in `project/DECISION_LOG.md`.
- **Approved:** D-01 to D-04, D-06 and D-08, as recommended.
- **D-05:** Apple Silicon only. The minimum is macOS 26, as a working assumption.
- **D-07:** free Apple account, so builds are **unsigned**. The bundle ID is assumed to be `io.github.rmaheedharan.iyal`.
- **D-09:** the repo stays **public**, and a GitHub bot account will author agent commits.
- **Documentation:** committed on branch `m0/readiness-audit` (DOC-EXC-001). Local paths were stripped. Full security reviews are held privately (DOC-SEC-001).

**M0 status:** M0 is now **unblocked for autonomous work** (D-01), apart from these prerequisites that only the owner can complete:
1. Create the bot account, add it as a Write collaborator, and give it a fine-grained token scoped to this repo.
2. In repo settings, turn on secret scanning and push protection, and set "require approval for all outside collaborators".
3. Optionally create a private companion repo for the held security reviews.
4. **D-10 licence** is still open. Until then, no LICENSE file is added and no outside contributions are accepted.

**Next team actions** (cloud-first, committed by the bot on feature branches):
- M0-14 catalogue
- M0-09 gate under the D-03 bootstrap exception, with M0-09T by Iniya
- D-04 agent controls as a reviewed PR
- Wave 0 spikes: SPK-MD, SPK-AI-01, SPK-SVG-01 threat model
- M0-18 fixtures
- Then SPK-TOOL-01 on the `macos-26` runner, followed by M0-17 to create the Xcode project

## Update — M0 Wave 0 (cloud session, 2026-12-05/06)

All seven named teammates ran as background agents in a cloud session, each in its own Git worktree. They have all finished; none is running now.

| Task ID | Task | Owner | Status | Branch / commit | Evidence |
|---|---|---|---|---|---|
| M0-14 | Requirement catalogue `spec/requirements.toml` (115) | Kaviya | DONE (in gate branch) | `m0/quality-gate` 577821d | `spec/README.md`, `spec/crosswalk-ac-to-req.md` |
| M0-14 | Acceptance catalogue `spec/acceptance.toml` (92 AC + 26 ENG) | Iniya | DONE (in gate branch) | `m0/quality-gate` 577821d | `spec/README-acceptance-hash.md` |
| M0-09 | Canonical quality gate (bootstrap, D-03) | Arul | **CHANGES REQUIRED** (G-1, B1 fixed; G-2…G-11, B2…B5 open) | `m0/quality-gate` 7069514 | `implementation/audit/M0-09R-…`, `M0-06d-…` |
| M0-09T | Gate black-box tests (43, linux-portable) | Iniya | DONE for `spec`; new negative tests requested (Vignesh, Yazhini B3) | `m0/quality-gate` | `Tests/Gate/` — 43 OK |
| M0-23 | D9(b)/D10 product answers | Kaviya | DONE; D9(b) awaits owner | `m0/readiness-audit` | `implementation/audit/M0-23-…` |
| UXC-SHELL-01 | Workspace shell UX contract | Nila | DONE (proposals P-1, P-2 await owner) | `m0/ux-specs` 0b5ab40 | `ux/contracts/UXC-SHELL-01-…` |
| M0-11c | SPK-MD-01/02 byte-span spike | Karthik | DONE; ADR-007 stays Proposed (needs SPK-MD-03/04) | `spike/md-01` 5238a4c | `Spikes/SPK-MD/REPORT.md`, `M0-08c-…` |
| M0-08a | Contract v0 (C0–C3, C7, C8, C11, C12, C18) | Karthik, Aravind | READY FOR v0 (C18 conditions open) | `spike/md-01` | `M0-08b-…`, `M0-08c-…`, `M0-09R-…` |
| M0-11a | SPK-TOOL-01 Xcode project on `macos-26` | Aravind | PASSED first run; repeat run pending | `spike/tool-01` 38f5c05 | Actions run 47581989365; `M0-11a-…` |
| M0-06c/d | Agent controls spec; gate security review | Yazhini | DONE (reviews) | — | `M0-06c-…`, `M0-06d-…`; private parts held outside repo |
| ENV | `iyal` cloud environment with Swift 6.3.1 | Arul | DONE | — | DECISION_LOG ENV-001, ENV-002 |

**Blockers now:** owner approvals listed in `project/DECISION_LOG.md` (BASELINE-001, P-1/D9(b), UX-P-2, SEC-R1, SEC-R1-PP, SEC-R4, B1/B2 user-level controls, TD-019); gate fixes before M0-10. The "no commit until the gate exists" blocker is resolved: every commit this session went through the hook.

## Update — M0 Wave 1 (cloud session 3, 2026-12-06)

The seven named teammates ran as background agents in this cloud session (Arul lead). None runs after the session ends.

| Task ID | Task | Owner | Status | Branch / commit | Evidence |
|---|---|---|---|---|---|
| M0-09 | Gate fixes G-2…G-11, B2, B4, B5, R2, R7, NEW-1/2, R2-1…R2-8, S-WF-016 | Arul (gate.py/validate.py/catalog.py/hooks), Karthik (static_checks.py) | APPROVED WITH NOTES (Vignesh round 3 at 4bb26d7; Yazhini final at 4318b57). Not yet the required check: needs M0-17 CI + M0-10 ruleset | `m0/quality-gate` 028d977 | `implementation/audit/M0-09F-GATE-FIX-PLAN.md`; `commit` → ALLOW_LOCAL_DEFERRED exit 0; Linux `pr` → BLOCK exit 16 by design (V-GATE-008) |
| M0-09T | Gate negative tests (G-1…G-10, B3, R4, R7, push, shallow, nested token, CODEOWNERS, NEW-1/2, R2-*) | Iniya | DONE (S-WF-016 test still to add) | `m0/quality-gate` 4bb26d7 | 215 tests OK, 0 skipped (`python3 -B -m unittest discover -s Tests/Gate`); 55 of them fail on 7069514 as expected |
| SEC-R4 | `.github/CODEOWNERS` (human owner only, security module paths) | Arul, Yazhini | REVIEW; owner approval needed (CODEOWNERS-001) | `m0/quality-gate` ad2d74c | S-PP-002 coverage check returns no problems |
| M0-11c | SPK-MD N-3 fix, N-2 note, SPK-MD-03/04, MD-R1…R3 fixes, ADR7-C1…C9 | Karthik | REVIEWED (Vignesh: MD-R1…R3 FIXED; agrees ADR-007 accepted-with-conditions; add Mac correctness to C5) — owner decides ADR-007 | `spike/md-01` d5db3ee (pushed) | 18 tests passed, 1 known issue (existing); 237 intents, inverse 237/237, git 237/237 |
| M0-11a | SPK-TOOL-01 repeat run | Aravind | DONE | run 47581989365 attempt 2 | identical: 2 passed, 0 skipped |
| M0-17 | Xcode project + `quality.yml` plan; C18 UI countersign | Aravind | PLAN DONE; implementation next | `implementation/audit/M0-17-…` | Q1 (gate job on macos-26) needs a lead decision |
| M0-24 | AC priority proposal (BASELINE-001 shrink) + N-1 product view | Kaviya | REVIEW (owner) | `m0/readiness-audit` | AC-PRI-001, N1-SAVE |
| M0-25 | N-1 UX view | Nila | REVIEW (owner) | `m0/readiness-audit` | N1-SAVE |
| ENV-003 | Setup script fixed: `apt-get update` before installing Swift build packages | Arul | DONE (saved; unproven until a fresh session) | — | apt failed with "Unable to locate package" |
| GATE-OD-001 | Xcode project checks (pbxproj, xcconfig, scheme, entitlements); XC-ALLOW-001 allow-list | Karthik (code), Iniya (tests) | DONE — merged into `m0/quality-gate` (round 12 approved by Vignesh, Yazhini, Iniya; test fix 3e23cae accepted by Iniya) | `m0/quality-gate` ac03915 (merges fee38d6, da0c5bd; a6f7e21 DR-K8-PARSER-003; 5d34981 XC-REAL-001; 6850ca9 case-only test fix for macOS APFS) | 825 tests OK; gate ALLOW_LOCAL_DEFERRED, known gaps 24; reviews `implementation/audit/M0-09-GATE-OD-001-R*-*.md`; later-round scope in `GATE-OD-001-XCODE-CHECK.md`; N12-1 / Yazhini N1–N3 non-blocking |
| XCODE-CI-G | Merge GATE-OD-001 gate with the real Xcode project; CI on macos-26; runner questions | Aravind (CI), Karthik (case test fix 6850ca9), Iniya (check) | DONE — green on macos-26 with GATE-OD-002 merged (run 48994729900: build/test, TSan, G8, gate all success; gate `ALLOW (exit 0); blocking 0, known gaps 24`) | `m0/xcode-ci-g` 80ccc30 (merges `m0/quality-gate` ac03915 into 6f17579 (70e0214 + 70c0387 timeout 30→60, runner-questions.yml, answers doc + fixes); runner-questions.yml must be removed (or push trigger dropped) before main | 17 Xcode findings approved by owner (XC-REAL-001, `spec/approvals.toml` APPR-XC-REAL-001-01..17); quality run 48972621582 on 70c0387 ALL GREEN (gate job 150627078726 ALLOW, ~26.5 min; GATE-NEG-XCODE-003 passes on macOS); answers `implementation/audit/GATE-OD-001-RUNNER-ANSWERS.md` (runner-questions run 48979073852) |
| GATE-OD-002 | Gate follow-ups from runner answers: stage timers; xcconfig trim (one `;`, space/tab only; other Unicode space S-XC-000; N12-1/N2 closed); binary entitlements refused (GATE-OD-002-BIN); plist/R8-1/surrogate tests | Karthik (code), Iniya (tests) | DONE — merged into `m0/quality-gate` (fast-forward) | `m0/quality-gate` ac03915 | 849 tests OK (Iniya); reviews `M0-09-GATE-OD-002-*` and `-R2-*` (Vignesh, Yazhini approve with notes); push gate ALLOW; 17 XC-REAL-001 digests unchanged. Open, non-blocking: Unicode space at value start / before `=` (Vignesh N2-1, Yazhini R2-1); signed-artifact entitlements check (plan section 5; distribution-evidence policy goes to owner later) |
| GATE-OD-003 | Gate test speed-up (in-process Xcode check for blocked results, with PARITY / FULL_PATH switches); xcconfig white space only space/tab outside values, directives and conditions (N2-1, F1) | Karthik (code), Iniya (tests) | DONE — approved (Vignesh R3, Yazhini R2), accepted (Iniya R3); goes to `main` in PR 2 | `m0/gate-od-003` 50e830b | 868 tests OK in default (362 s), PARITY (677 s, `gate-parity: 643 fast answers compared, 0 mismatches`) and FULL_PATH (650 s); 17 real-project findings unchanged; F1 private note in iyal-security |
| GATE-PARITY-CI | CI step that runs the gate tests in parity mode, called directly (not through `quality-gate`, which scrubs `IYAL_GATE*`): `IYAL_GATE_TEST_PARITY=1 python3 -B -m unittest discover -s Tests/Gate`; the log must show the `gate-parity: N fast answers compared, 0 mismatches` line with N > 0. Until it exists, run it by hand before merging any change under `tooling/spec/**` or `Tests/Gate/**`. | Aravind | DONE in PR 3 (`gate-parity` job; CI run 49067193506: `gate-parity: 643 fast answers compared, 0 mismatches`); Yazhini approved (`M0-09-PR3-WORKFLOW-REVIEW-YAZHINI.md`). W1 done (required on `main`). Open: W2 anchor the grep (small PR, Aravind). W3 watch the job time (25 of 60 min) | — | Required by GATE-OD-003 reviews (Vignesh Major 1 / R2-2, Yazhini P2) |
| SHIP-00 | Mac CI attaches the built app as a zip test download (TESTBUILD-001) | Aravind; review Yazhini | DONE — PR #5 merged | — | artifact `iyal-app-<sha>-<attempt>` on every main run |
| SHIP-01 | Walking skeleton: Open Folder (⌘O), Markdown file list, edit, save (⌘S), quit guard; nothing else written into the folder | Aravind; review Vignesh and Yazhini (approved round 2) | DONE — PR #6 merged | 14 follow-ups listed in PR #6 | macOS CI 6 tests passed; main run 49208941614 artifact `iyal-app-c713f669-1` |
| SHIP-02 | CI only on PRs and main; gate-parity on Linux and only when gate inputs change (fails closed) | Aravind; review Yazhini (blockers B1, B2 fixed) | DONE — PR #10 merged | selector negative test; record path-conditional parity | PR run about 18 min (was 30–90); Mac queue about 3 s |
| SHIP-03 | Make quality-gate faster in pr mode: the Python test files of a stage run in parallel (one worker per CPU; `IYAL_GATE_JOBS` 1–64 overrides); results are judged in catalogue order exactly as before; no check removed | Karthik; review Vignesh and Yazhini (both APPROVE, round 1) | DONE — PR #15 merged (983b0cb) | Follow-ups SHIP-03-F1 one shared helper for the parallel and serial skip rules; F2 record finished results before a worker error; F3 gate docs note: per-file times and timeouts are measured under shared CPU | Mac CI run 49265913482: unit stage 1171 s → 575 s (3 workers), gate job about 19.7 → 10 min; Linux 322 s → 96 s; parity 873 tests, 643 compared, 0 mismatches |
| GATE-SPEED-002 | Speed tests in GATE-NEG-XCODE-010 no longer fail on a busy macOS runner: they measure CPU time of the test process (not wall clock), keep the 15 s ceiling, and add a growth check (8x bytes must take < 24x time). Two real slow spots in `xcode_checks.py` fixed with the same answers | Karthik; review Vignesh and Yazhini (both APPROVE, round 1) | DONE — PR #20 merged (114be50) | Follow-ups GATE-SPEED-002-F1 move the timing tests in `test_neg_xcode_round6.py` and `round7.py` to CPU time (Vignesh 1); F2 take the best of 2 for the full-size reading too if it ever flakes (Vignesh 3); F3 note: a small quadratic part (full size about 2–3x linear) and a constant slowdown under 5x pass; CPU time does not see waits, so the macOS CI job time stays the watch for those (Vignesh 2, Yazhini) | CI run 49550904970 on 917446a: all green, `quality-gate pr: ALLOW`, `gate-parity: 643 fast answers compared, 0 mismatches`; Linux 8 MB `$` value 8.1 s → 2.0 s; 874 gate tests OK |
| RELEASE-01 | Tag and GitHub Release with the Mac app for visible changes (decisions RELEASE-001, RELEASE-002) | Aravind; reviewed | DONE — PR #17 merged (head a655630, merge 15c0f71) | Follow-ups RELEASE-01-F1 "re-run failed jobs" is broken by `run_attempt` in artifact names in `quality.yml` and `release.yml`; F2 use an allow list for the release publish steps instead of a deny list; F3 watch the first real release-build run | `release.yml` first run 49549888684 on 15c0f71: success, and it correctly made no release |
| REVIEW-GATE-01 | Required `review-gate` check for PRs to `release/**` (decision RELEASE-003); read only, no checkout, no secrets | Aravind; reviewed | DONE — PR #18 merged (head 3bda479, merge 1c7beab) | Follow-ups REVIEW-GATE-01-F1 watch the first real review-gate run; F2 (optional) require that the review label was added by an expected account | — |
| DR-K8 | Parser decision | Karthik | DONE — ACCEPTED (DR-K8-PARSER-003) with M1 conditions 1–5 | `spike/md-01` dd3efc3 | CI 47842153730 green; `Spikes/SPK-MD/PARSER-AUDIT.md` |

**Waiting on the owner:** AC-PRI-001, N1-SAVE, CODEOWNERS-001 (incl. fixtures narrowing), ADR-007 status after Vignesh's review, hardened runtime (D-06/D-07b).

## Update — 5-day plan (2026-12-14, Kaviya)

Plan for Mon 14 to Fri 18 Dec: `project/PLAN_5_DAYS_2026-12-14.md` (PROPOSED). Daily features SHIP-04 folder tree, SHIP-05 never lose unsaved edits, SHIP-06 safe save, SHIP-07 reopen last folder, SHIP-08 live folder updates, SHIP-09 sidebar context menu, SHIP-10 "changed on disk" notice; M1 blockers M0-18, M0-11b, M0-15, M0-11i, M0-19, M0-20. Owner questions Q1 (D-17), Q2 (FR-WS-006 AC), Q3 (editor spike).

**CI note (PR #10 follow-up):** `gate-parity` is path-conditional. It runs the full parity tests only when gate inputs change (`tooling/spec/**`, `Tests/Gate/**`, workflows and the other paths in the `quality.yml` selector); otherwise it reports success without running them. The selector fails closed (a `git diff` error fails the job).

## Update — daily branch `release/2026-12-16` (Arul, 2026-12-16)

First day on the daily branch (RELEASE-002, RELEASE-003). Branch made from `main` 114be50. Every task PR below targets `release/2026-12-16`, got `review:approved` from Arul after the reviews by risk, and auto-merged. The daily PR `release/2026-12-16` → `main` needs the owner's merge.

| Task ID | Task | Owner; review | Status | PR / commit on the daily branch | Follow-ups (not blocking) |
|---|---|---|---|---|---|
| SHIP-09 | Sidebar right-click menu: Reveal in Finder, Copy Path, Copy Relative Path | Aravind; Vignesh | DONE | PR #25, 5ed3ddf | SHIP-09-F1 Menu key / Shift+F10 check; F2 row lookup with multi-select; F3 menu-bar Reveal / Copy Path items |
| SHIP-05 | Never lose unsaved edits: Save / Don't Save / Cancel, Edited mark | Aravind; Vignesh, Yazhini | DONE | PR #23, 68e1818 | SHIP-05-F1 UI tests for sheet, dot and focus (Iniya); F2 close-guard delegate re-attach; F3 quit stuck when no sheet shows; F4 crash recovery / autosave (owner question, next batch) |
| SYMLINK-001 | Decision record: refuse links outside the open folder | Karthik; Vignesh | DONE | PR #24, 663c6c6 | — |
| M0-18 | Fixture corpus: Tamil, emoji, BOM, CRLF, big files, links | Iniya; Vignesh | DONE | PR #26, 082290e | M0-18-F1 save-through-outside-link case; F2 remove the unused Spec exclusion |
| SHIP-06 | Safe save keeps bytes, tags, attributes and permissions | Karthik; Vignesh, Yazhini (round 2) | DONE | PR #22, c2cacff | see PR #22 review comments |
| M0-15 | Markdown compatibility profile (draft, then owner approval MD-PROFILE-001, DR-K4-001) | Kaviya; Vignesh | DONE | PR #27, 0eed70d; PR #31, 385bf4a | M0-15-F1 tilde fence sentence; F2 D-16(b) pointer |
| M0-19 | Workspace isolation check, first part (nothing written in the folder; D-17 allow-list with `com.apple.quarantine`) | Karthik; Vignesh, Yazhini, Iniya | DONE | PR #29, a1bcd0d | M0-19-F1 allow-list content check; F2 file made and removed during the run; F3 writes outside the folder; F4 D-17 root-only entries |
| ENT-BOOKMARK-001, READONLY-SAVE-001 | Decision records | Karthik; Vignesh | DONE | PR #30, 1a31e49 | — |
| SHIP-07 | Reopen the last folder at launch; File > Open Recent (FR-WS-006-AC-001) | Karthik; Vignesh, Yazhini (round 2) | DONE | PR #28, 2ccd747 | see PR #28 review comments |
| XC-SYNC-001 / XC-SYNC-01 | Xcode synchronized folders: new Swift files no longer edit `project.pbxproj` (owner decision) | Aravind; Vignesh, Yazhini | DONE | PR #32, 54a3095; PR #33, 3a6b06c | — |
| SHIP-08 | Live folder updates: the sidebar follows files added, removed or renamed outside the app (FSEvents, read only) | Karthik; Vignesh, Yazhini (round 2) | DONE | PR #35, 06ce6e2 | SHIP-08-F1 one listing at a time, then one more if events arrived (Yazhini 1); F2 "folder moved or deleted" and "selected file removed" states go with SHIP-10 / X05 (Yazhini 2); F3 a quiet note or a Refresh item when watching fails (Yazhini 3); F4 Mac UI check that folder expansion survives an update (Iniya). Small: comment that `watcher` is test-visible; a stream-start-failure test needs a seam (Vignesh) |
| M0-11i | Sandbox spike, quarantine mark on saved files | Aravind | IN REVIEW | PR #34 (open) | — |

**Process notes from the first day:** (1) the `release-daily` ruleset needed `review-gate` added and "Do not require status checks on creation" ticked (owner did both). (2) A push after `review:approved` makes `review-gate` fail; Arul removes and adds the label again (merge-only pushes need no new review, Arul decides). (3) A cancelled Mac job needs a full re-run of all jobs, not "re-run failed jobs" (RELEASE-01-F1). (4) On 2026-12-16 from about 15:12 UTC, queued `macos-26` jobs got no runner and were cancelled after 15 minutes (PR 37 runs 49829503414 attempts 1–3; other PRs recovered at about 16:00). Follow-up CI-RUNNER-01 (Aravind): find why, and whether a fresh run works where a re-run does not. (5) `execution/RELEASE_AND_DAILY_BRANCH.md` still says "1 approval, up to date"; it should match RELEASE-003 (follow-up RELEASE-DOC-01, docs).

**Next:** SHIP-10 "Changed on disk" notice (Aravind; risky: Vignesh and Yazhini). It depends on SHIP-08 (merged) and touches `WorkspaceModel.swift` and a new `ExternalChangeBanner.swift`; no open PR touches those files. In parallel without overlap: M0-11b editor spike (`Spikes/SPK-ED/**`), M0-20 M1 backlog (`implementation/M1_BACKLOG.md`).

## Update — daily branch `release/2026-12-17` (2026-12-19)

Branch made from `main` after the daily PR #37 (v0.1.0). Every task PR below targets `release/2026-12-17` and was merged by the team after its reviews by risk and green required checks (owner rule 2026-12-19: the team merges release-branch PRs; only PRs to `main` wait for the owner). The owner removed "Require review from Code Owners" from the `release-daily` ruleset on 2026-12-19. Daily PR to `main`: #46 (label `release:minor`, becomes v0.2.0).

| Task ID | Task | Owner; review | Status | PR / merge on the daily branch | Follow-ups (not blocking) |
|---|---|---|---|---|---|
| EXTCHG-DIRTY-001 | Decision record: changed-on-disk choice when there are unsaved edits | Kaviya; reviewed | DONE | PR #38, bf60ba0 | — |
| SHIP-10 | The app notices when the open file changes on disk and offers Reload; with unsaved edits it always asks first (AC-WORK-006) | Aravind; Vignesh, Yazhini | DONE | PR #39, 619ab79 | SHIP-10-F1 keep the older restore point on a second reload; F2 500 ms retry for a short "missing" state; F3 do not save when the disk state is unreadable; F4 compare inside SafeSave to close the check-to-swap gap; F5 size limit on the disk check read; F6 more tests (deleted+Close+Save, quit-save refused, Keep Mine after non-UTF-8); F7 fresh read on Reload; F8 CI: re-run of failed jobs looks for the wrong attempt's artifact (same as RELEASE-01-F1) |
| CI-DOCS-SKIP-001 / CI-RUNNER-01 | Docs-only PRs skip the Mac build (the gate checks the diff); TSan runs only on PRs to `main`; note on Mac runner cancels | Aravind; reviewed | DONE | PR #42 + #43, 167a480; PR #41, 3dfc5cf | — |
| SHIP-07-F | Fix flaky reopen-last-folder test (a replaced listing waits for the newest) | Karthik; reviewed | DONE | PR #44, cbeed3b | — |
| SHIP-06-F | Regression test for the flaky failed-save test | Karthik; Vignesh, Yazhini | DONE | PR #45, 24e96be | — |
| M0-11i | Sandbox spike, quarantine mark on saved files | Aravind | IN REVIEW | PR #34 (open; moves to the next daily branch) | — |

**Next:** after the owner merges #46: check `main` CI and the v0.2.0 release, make today's daily branch from `main`, move PR #34 onto it, and start the next backlog tasks (at most 3 threads).

## Update — daily branch `release/2026-12-19` (Kaviya, 2026-12-19)

**Released:** v0.2.0 from daily PR #46 (`release/2026-12-17` to `main`, merge 8684514, owner merged).

Task PRs merged into `release/2026-12-19` so far (head of the branch: 561a1bc).

| Task ID | Task | Owner; review | Status | PR / merge | Follow-ups (not blocking) |
|---|---|---|---|---|---|
| SHIP-10-F3, F4 | Do not save over an unreadable or changed file; the check is inside SafeSave | Karthik; Vignesh (B1 fixed on the same branch), Yazhini | DONE | PR #48, 14d56e6 | SHIP-10-F9 an unreadable file has no way out in the UI (M1-06); SHIP-10-F10 the "deleted" banner waits for the watcher (M1-07) |
| M0-20 | M1 backlog `implementation/M1_BACKLOG.md` | Kaviya; reviewed | DONE | PR #49, 579c1aa | Today: hot-file order has M1-21 after M1-19 and before M1-22; Tab-key row added to M1-11 |
| M0-11i | Sandbox spike, quarantine mark on saved files (`Spikes/SPK-SBX`) | Aravind; Yazhini | DONE | PR #34, 5b180e4 | Yazhini's 5: (1) the help text must say the mark also hits scripts, shebang files and Git hooks, not only "executable files"; (2) check on the owner's Mac through the open and save panels; (3) add a source for the Apple DTS claim or soften it; (4) **a file saved again after it was deleted outside gets mode 600** (task for Karthik); (5) no exploit detail in the public repo (no action). Owner question Q-SBX-1 |
| NILA-02 (M1-02) | File-operations UX contract `ux/contracts/UXC-FILEOPS-01-FILE-OPERATIONS.md` | Nila; Iniya | DONE | PR #51, 4135f8d | Iniya 5 New position with many rows selected; 6 per-row Test column for E01..E08; 7 L01 folder-rename example; 8 Tab key in M1-11 (done in the backlog today); 9 AC-WORK-007 row in `acceptance/TEST_MAPPING_AND_COVERAGE.md` with the first SHIP-11 test task; 10 tests for N01..N08, V04, D02, D04, D06 wait for owner answers Q1 to Q5 |
| M0-11b (TD-003) | TextKit 2 editor spike (`Spikes/SPK-ED`), non-required workflow `spike-editor` | Aravind; Vignesh (B1, N1..N6 fixed) | DONE. ADR TD-003 is **PROPOSED**, not accepted | PR #50, c0a600f | ADR conditions 1 to 7 (below); Vignesh N7 Tamil Backspace UX (Nila) |
| SHIP-11(a) | Safe core for New Markdown file (refuses to overwrite, name clash, symlink rule SYMLINK-001); no UI yet | Karthik; Vignesh, Yazhini | DONE | PR #52, 0b87443 (head aed8d34; CI run 50476070707, 119 passed) | SHIP-11(b) UI and menu next (Aravind; hot-file order in `implementation/M1_BACKLOG.md`) |
| M1-06 | An unreadable file has a way out: why, how to fix it, Try Again, Keep My Text, Close (closes SHIP-10-F9) | Aravind; reviewed | DONE | PR #54, f20efd3 | — |
| SHIP-11(b) | New Markdown File menu (File menu and sidebar menu) and the inline name step | Aravind; Vignesh, Yazhini (B1 fixed on the same branch) | DONE | PR #55, 561a1bc (head cacee44) | SHIP-11b-F1..F7 below |

**TD-003 conditions** (`Spikes/SPK-ED/README.md`; each becomes a task before the M1 editor is called done): 1 Return and paste use the file's own line ending (CRLF Return), with a test; 2 editor text defaults, smart quotes, dashes, text replacement and spelling correction OFF; 3 real input-method check on a Mac (Tamil, Japanese, Chinese, Korean, emoji picker); 4 VoiceOver and keyboard-only script; 5 block visuals spike (tables, code, Mermaid, images); 6 the edit hook checks `hasMarkedText()` and holds marked edits, with a test at the hook's level; 7 undo with real grouping, undo after an external reload, Cmd-V paste with RTF plus plain text.

**Next (proposed by Kaviya, 2026-12-19, after PR #55):** the hot-file chain is now at step 5. Three tasks that can run at the same time because their files do not overlap:

| ID | Owner; review | Req / AC IDs | Files it may touch | Depends on | Risk |
|---|---|---|---|---|---|
| M1-07 deleted banner shows at once; SHIP-10-F2 500 ms retry | Aravind; Vignesh, Yazhini | AC-WORK-006, UXC-SHELL-01-X05 | `WorkspaceModel.swift`, `ExternalChangeBanner.swift`, `WorkspaceWatcher.swift` (read only), `ExternalChangeTests.swift`, `spec/tests.toml` | M1-06 and SHIP-11(b) merged (done) | R |
| M1-03 re-run of failed jobs works (no `run_attempt` in artifact names; RELEASE-01-F1 = SHIP-10-F8) | Aravind; Yazhini | REL-GATE-001, RELEASE-001..003 | `.github/workflows/quality.yml`, `release.yml` (and `Tests/Gate/**` only if the gate needs a new case) | none | R |
| M1-14 offline check: core operations make no network call | Iniya; Yazhini | AC-WORK-004 | one new test file in `Apps/macOS/IYALTests/`, `spec/tests.toml` | none | R |

Spare, if a slot frees: M1-15 isolation harness part 2 (Karthik; `WorkspaceIsolationTests.swift`, `WorkspaceIsolationAllowList.swift`) and M1-12 shell check against UXC-SHELL-01 (Nila; note only). `spec/tests.toml` is shared, so the later PR merges the release branch first. M1-17 (parser) waits for owner question 7 (`@rpath`).

**SHIP-11(b) follow-ups** (from the two reviews on PR #55; all non-blocking; source: https://github.com/rmaheedharan/iyal/pull/55#issuecomment-7868721536):

| ID | Follow-up | From | Takes it / needs |
|---|---|---|---|
| SHIP-11b-F1 | The context-menu New check (`canCreateItems`) runs on the main thread; move it to the async path or cache it | Yazhini N1, Vignesh 1 | Aravind; fits the hot-file chain (M1-11 or its own small task) |
| SHIP-11b-F2 | Direction-override (Cf) look-alike characters in names: allow or refuse? | Yazhini N2 | Decided 2026-12-19: refuse (NAME-BIDI-001); Karthik, task M1-34 |
| SHIP-11b-F3 | An empty `Untitled.md` stays after Esc; Undo of New comes with SHIP-12 | Yazhini N3 | SHIP-12 |
| SHIP-11b-F4 | Mac check of the N05 tooltip on menu buttons, focus order when the new document opens, stem selection and A01 focus move | Vignesh 2, 3 | Iniya, M1-25 UI tests |
| SHIP-11b-F5 | Tests for click-away paths (name clash with focus lost; selection moved during the name step) | Vignesh 4 | Iniya or Aravind; M1-25 |
| SHIP-11b-F6 | N03 note timing against the contract wording | Vignesh 5 | Nila checks the wording; Aravind fixes if needed |
| SHIP-11b-F7 | A short message when a Save answer is held because a rename is running | Vignesh 6 | Aravind; with M1-09 (close guard and quit) |

**Owner answers of 2026-12-19** (all 11 recorded in `project/DECISION_LOG.md` and `spec/decisions.toml`; "1 B, 2 A, 3 A, 4 B, 5 A, 6 A, 7 A, 8 A, 9 A, 10 A, 11 B"): AUTOSAVE-001 (autosave into the file), XC-RPATH-001, EDITOR-TK2-001, TEXTSUBST-001 (automatic text changes on), FILEOPS-WS/CLASH/LINKS/MOVETO/DELETE-001, NAME-BIDI-001, SBX-OFF-001 (sandbox off for the direct-download build). Follow-up tasks M1-30 to M1-35 are in `implementation/M1_BACKLOG.md`. These decisions must reach `main` before the PRs that depend on them (M1-17, M1-21, M1-24, SHIP-12 and the file-operations UI).

## Update — daily branch `release/2026-12-19`, later (2026-12-19)

Merged into `release/2026-12-19` since the last update (merge commits on the branch; each had the required reviews and green checks on its head). The branch head is a51feca.

| Task ID | Task | Owner; review | Status | PR / merge | Follow-ups (not blocking) |
|---|---|---|---|---|---|
| M1-03 | Re-run of failed jobs finds its artifacts (closes RELEASE-01-F1 = SHIP-10-F8) | Aravind; Yazhini | DONE | PR #57, d39ff64 | M1-03-NB1 release notes artifact is not tied to the version by name or check (add a version line check in `publish`); M1-03-NB2 `iyal-app-<short sha>` can be replaced by a later run on the same commit (note in the TESTBUILD docs). Both to M1-27 |
| M1-07 | Deleted banner shows at once; one 500 ms retry for a short missing state | Aravind; Vignesh, Yazhini | DONE | PR #58, fbf7fc2 | M1-07-F1 the two retry tests sleep 150 ms and can pass without testing the retry (add a test hook); F2 the `.unreadable` branch of `save()` does not bump `diskCheckRequest` like `.missing` does; F3 a save that finds a missing file should wait one retry delay and read again; F4 `save()` reads the disk on the main actor in its failure path; F5 the save error sheet and the deleted banner show together (Nila confirms the UX, same as M1-12l). Also: keep the 500 ms banner delay in the UX note for Iniya's timing checks |
| M1-14 | Test that core work makes no network call (AC-WORK-004) | Iniya; Yazhini, Vignesh | DONE | PR #59, 413653b | M1-14-F1 header says layers 1 and 2 are the guarantee, layer 3 a hint (done in c2f7d8f); F2 when `network.client` is added for AI providers, split the test (no-network build variant or injected offline transport), never loosen it; F3 socket diff keys on fd and family and may flake; F4 the URL sentinel records every request. AC-WORK-004 diagrams part stays planned |
| TEST-FIX-60 | Flaky `testReadOnlyFolderDisablesNew`: a replaced availability check now waits for the newest | Karthik; Vignesh, Yazhini | DONE | PR #60, c754308 | PR 60 follow-ups: (1) after the selection changes `newFileTargetWritable` keeps the old folder's answer until the new check ends (set it false on change); (2) `newMarkdownFile(forRow:)` does not look at `newFileTargetWritable`; (3) the new test covers one replacement only and can pass without the fix (deterministic hook). To M1-10 or M1-11 (Aravind) |
| M1-12 | Shell check against UXC-SHELL-01 (`ux/contracts/UXC-SHELL-01-CHECK-M1-12.md`) | Nila; Vignesh | DONE | PR #61, 31a0fb0 | Gap tasks M1-12a..l (welcome state, sheet not modal panel, window sizes, title and subtitle, placeholder wording, inline read errors, missing menus, toolbar and sidebar toggle check, state restoration, `shell.*` identifiers, keyboard map check, small fixes). Review notes: add the quit alert to M1-12b; Nila amends UXC-EDIT-01 F01 before Aravind builds M1-12l; M1-12d follows W02 and keeps the Edited suffix; Iniya confirms the "Folder Not Found in the window" claim on a Mac |
| M1-15 | Isolation harness part 2 (F1 to F4, move and clone, files stay ordinary) | Karthik; Vignesh, Yazhini, Iniya | DONE | PR #62, c0605bb (review fixes 1af9e18; Mac CI run 50510633442 green on e7cfeb3, 11 isolation tests; run 50524270737 green on 256f5fd) | Fixed on the branch: Yazhini 1, 2, Iniya 1, 2. Open: M1-15-F1 `assertCaught` checks only "not empty" (add an expected text per case); F2 `moveEach` renames inside one folder (add a move into another parent); F3 AC-WORK-015 is covered in part only (upgrade and reinstall steps stay a follow-up); F4 the first open in the move test happens before `takeBefore()` (accepted, named in the AC-WORK-009 notes) |
| OWNER-1219 | Record the owner's 11 answers as decisions; backlog tasks M1-30 to M1-35 | Kaviya; Vignesh, Yazhini | DONE | PR #64, 5745c50 (head f8de086; quality-gate, macos-build-and-test, review-gate green); PR #65, a51feca (M1-17 depends on M1-32) | Open with the owner: AC-DOC-010 (offers recovery of unsaved work) against AUTOSAVE-001 (no recovery copy), in M1-30. The editor ships with automatic text changes OFF until M1-33 merges, a temporary step against TEXTSUBST-001 (owner hears it in the next daily batch) |

**Order rule:** the decisions from PR #64 must be on `main` before the PRs that depend on them (M1-17, M1-21, M1-24, SHIP-12, the file-operations UI, M1-32, M1-34, M1-35). The daily PR `release/2026-12-19` to `main` waits for the owner.


## Update — Core-first replan (Kaviya, 2026-12-20)

Proposal `project/CORE_FIRST_PLAN.md` (PROPOSED): ship "Core-1" first (write, rendered view, Mermaid flowchart, real terminal), then the rest. Five owner questions (Q1 to Q5) are in section 6 of that file. No requirement or acceptance text changed.
## Update — test build crash on macOS 27 (Aravind, 2026-12-20)

| Task ID | Task | Owner; review | Status | PR / merge | Follow-ups (not blocking) |
|---|---|---|---|---|---|
| TESTBUILD-FIX-68 | The test download crashed at launch on macOS 27.2.1 (dyld: `@rpath/IYAL.debug.dylib` not loaded, "different Team IDs"). The zip was the Debug product; it is now a Release build, and CI fails on any `*.debug.dylib` or a failing `codesign --verify --deep --strict` | Aravind; Yazhini (one reviewer, owner rule 2026-12-20) | DONE | PR #68, 49620b6 (head d8d2421; CI run 50569959773 green; artifact `iyal-app-d8d24217`) | TESTBUILD-FIX-68-F1 (Yazhini) the check does not match `__preview.dylib` (covered today because Release has no debug dylib); F2 add a launch check on the `xcode-27` (macOS 27) runner, since CI on macOS 26 never opens the zipped app; F3 owner confirms the new download opens on macOS 27: CLOSED, the owner confirmed it opens (2026-12-20). F1 and F2 stay open |

## Update — daily PR 67 merged (v0.3.0); daily branch `release/2026-12-20` (Kaviya, 2026-12-20)

**Released:** v0.3.0 from daily PR #67 (`release/2026-12-19` to `main`, merge 188a914, owner merged). All required checks were green on its final head aa00f79 (Mac run 50600688858, test build `iyal-app-aa00f796`).

Merged into `release/2026-12-19` after the last board update (merge commits; each with the required reviews and checks on its own head):

| Task ID | Task | Status | PR / merge | Notes |
|---|---|---|---|---|
| TESTBUILD-FIX-68 | The test download is a Release build (fixes the launch crash on macOS 27) | DONE | PR #68, 49620b6 | Follow-ups: see the section above (Aravind) |
| BOARD-69 | Board and handoff for PR #68 | DONE | PR #69, 0b6e43f | |
| CORE-PLAN | Core-first plan (Core-1) `project/CORE_FIRST_PLAN.md` | DONE | PR #70, ac767fe | |
| CORE-UX | UX contracts for the terminal panel, rendered blocks and the flowchart editor, and the review fixes | DONE | PRs #71, 2961f48 and #72, 723e20b | |
| OWNER-1220 | Owner decisions of 2026-12-20 (Core-1 plan, core UX answers, review rules) | DONE | PR #76, 3a81f97 | |
| M1-35 | App Sandbox OFF for the direct-download build (SBX-OFF-001) | MOVED | PR #73 (d4e55d5) taken out by revert PR #77 (aa00f79) | The gate needs SBX-OFF-001 ACCEPTED on `main` before the approvals that cite it (V-SPC-003). The owner chose to ship the decisions first |

Merged into `release/2026-12-20` so far (branch created from 874cc0b):

| Task ID | Task | Status | PR / merge | Notes |
|---|---|---|---|---|
| M1-32 | The gate allows exactly `DYLIB_INSTALL_NAME_BASE = @rpath` (XC-RPATH-001) | DONE | PR #74, cc75f64 | Unblocks M1-17 (parser as a framework) |
| SPK-TERM-02 | Ghostty (libghostty-vt) terminal spike | DONE | PR #75, 1a2497a | Decisions TERM-CORE-001, TERM-BIN-001 recorded |
| M1-35 | Sandbox OFF re-applied (revert of the revert) | DONE | PR #78, dd50ad8 (head 48ce293) | SBX-OFF-001 was on `main` by then; Vignesh and Yazhini re-approved the identical change |
| TERM-XC-001 | Decision: the libghostty-vt package link | DONE | PR #79, acce52b | |
| M1-17 (part 1) | Markdown parser in the product: `Packages/DocumentEngine` (cmark-gfm 0.29.0.gfm.14 vendored, C shim, position mapper), provenance and symbol checks in CI, CODEOWNERS for the parser files (DR-K8-PARSER-003 condition 5) | DONE | PR #80, 4ceab1b (head c21e20c; quality-gate, macos-build-and-test, gate-parity, review-gate green, run 50628150854) | Karthik; Vignesh and Yazhini approved. Owner approved the manifest (APPR-M1-17-PKG-01). 36 Swift tests on macos-26, corpus 257/257. Part 2 (Karthik, after PR #81): link into the app, `check-symbols.sh` on the final app binary (condition 2), M0-18-F2; the shim lock-scope comment (V-N1, Y-3) is in the part-2 branch |
| CORE-T2 | Terminal panel: libghostty-vt core, own PTY, AppKit view, tabs, menus, close and quit questions | DONE | PR #81, 37749db (head ce29f4f) | Vignesh and Yazhini approved. Mac CI run 50632354183. Follow-ups: N1 and N3 in PR #84; N2/Y-5 `SSH_AUTH_SOCK` answered by the owner (TERM-ENV-001, pass it); N4 (start off the main actor), N6 (write offset), Y-1 (no reply to title queries test), Y-2 (OSC 7 folder stays display-only), Y-3 (fd close above 65536), Y-4 (memset in the child) are DONE in PR #87 (6abbeb8); the TSan data race in `PTYIO.start` is fixed in PR #91; Yazhini's notes on PR #87 (quit while a shell is still forking, sure high-fd proof) are in PR #94 and PR #95 (e590f48). Y-6 (out-of-memory at Core-1 exit review) is open; N7 real-Mac checks (Tamil in Core Text and zsh, IME, VoiceOver, Cmd+W) with Iniya; SPK-TERM-02 N2 waits for PR #63 |

| BOARD-82 | Board and handoff: v0.3.0 and PRs 68 to 79 | DONE | PR #82, 129a0e1 | |
| CORE-T2-F | Terminal follow-ups: quit stops programs that ignore hang-up; no double start | DONE | PR #84, c4869d5 (head 3504680) | Decision TERM-ENV-001 (pass `SSH_AUTH_SOCK`) |
| M1-17 (part 2) | Parser linked into the app (`DocumentEngine`, product `MarkdownParser`; APPR-M1-17-XC-01, -02), one-cmark check on the built Debug and Release app (DR-K8-PARSER-003 condition 2), shim lock-scope comment | DONE | PR #83, 9e4597e (head c27e3c4; Mac CI run 50639563279: 192 app tests passed, one `cmark_parser_new` in each app) | Karthik; Vignesh approved. M0-18-F2 closed without change (the `Spec` exclusion skips the 65 gate fixtures). Conditions 1, 3, 4 are M1-18 |
| CORE-T2-Q | Terminal quit also stops a foreground job in its own process group | DONE | PR #85, 49f9841 (head 51cb3b5) | Aravind; Yazhini follow-up from PR #84 |
| M1-19 | Source-aware document model: `SourceModel` (bytes are the truth; BOM, line ending style, non-UTF-8 read only; tiling covers every byte once; no-op save gives the same bytes) in package `DocumentEngine`, read hook in `WorkspaceFiles.read` | IN REVIEW | PR (see handoff) | Karthik; needs Vignesh and Yazhini (file reading). Part of AC-DOC-007 and AC-IO-003; localized edits are M1-20 |

| BOARD-86 | Board and handoff: PRs 82 to 85 | DONE | PR #86, 8f71ca3; sync PRs #89 (ab10cb7), #90 (be46b9b) | |
| CORE-T2-S | Terminal small follow-ups (N4 start off the main actor, N6 write offset, Y-1 to Y-4) | DONE | PR #87, be856f6 (into `release/2026-12-21`) | Aravind |
| TSAN-91 | Fix data race in `PTYIO.start` found by the TSan job on v0.4.0 | DONE | PR #91, f35bb0e (into `release/2026-12-20`) | Aravind. `macos-tsan` green on the release head |
| DEC-92 | Decisions TERM-CORE-001, TERM-BIN-001, TERM-XC-001, TERM-ENV-001 on main first | DONE | PR #92, 47ad3e6 (into `main`, merged by the owner) | Needed so the approvals in the terminal PR pass V-SPC-003 |
| SYNC-93 | Main merged into `release/2026-12-20` (no file changes) | DONE | PR #93, ac09fbe | Release PR #88 head ac09fbe1: quality-gate, macos-build-and-test, gate-parity, macos-tsan green (run 50659277110, download `iyal-app-ac09fbe1`) |
| CORE-T2-Y | Terminal: close the quit-during-fork window, sure high-fd proof; leave the master open for a late shell | DONE | PR #94 (234d24f), PR #95 (e590f48) (into `release/2026-12-21`) | Yazhini notes |
| SYNC-96 | `release/2026-12-20` merged into `release/2026-12-21` (TSan fix, decisions) | DONE | PR #96, 8d0a566 | |

Open: the daily release PR #88 `release/2026-12-20` to `main` (v0.4.0) is open with all checks green; it waits for the owner to merge. The AC-DOC-010 question (offers recovery of unsaved work, against autosave into the file, AUTOSAVE-001) is still open with the owner in task M1-30. The editor ships with automatic text changes OFF until M1-33 merges (a temporary step against TEXTSUBST-001). The sandbox is OFF from the next release; the owner's Open Recent list starts empty once.

## Update — daily branch `release/2026-12-21`, parser runtime rules (Karthik, 2026-12-21)

| Task ID | Task | Owner; review | Status | PR | Follow-ups (not blocking) |
|---|---|---|---|---|---|
| M1-18 (part: condition 3) | Parser runtime rules `ParseService` (DR-K8-PARSER-003 condition 3): serial private queue, never the main thread, try-lock (busy answer, no queue), watchdog (stalled means tiling only), newest wins by request id | Karthik; Vignesh and Yazhini | IN REVIEW | branch `m0/parser-runtime-rules` | Still open in M1-18: the long fuzz campaign (condition 1) and memory monitoring (condition 4). Follow-ups of the 12-21 reviews (not yet tasks in a PR): M1-20-F4 rename test `saveIsNotABarrierAndDirtyFollowsTheBytes` and its catalogue name (dirty now follows the saved undo step); M1-20-F5 a test that forces a failure part way through an undo replay to prove the rollback; SourceModelTests-F1 the 50 MB test (`fiftyMegabyteFileOpensFast`) failed once at its 30 s wall-clock limit on a loaded Mac runner (PR #101 run 50716159374, passed on re-run): use CPU time or a growth check like GATE-SPEED-002 |

## Update — review follow-ups of 2026-12-21 (Karthik)

Not blocking; each one is a small task. Owner of all: Karthik unless stated.

| ID | Source | Follow-up |
|---|---|---|
| M1-18-F1 (service side DONE in this PR: `waitUntilIdle()`; the editor loop is M1-21) | Yazhini on PR #105, **matters most for M1-21** | Lost update: every `ParseService.analyze` request bumps `lastID`, also a refused (`.busy`) one. If the user types while a parse runs, the finished parse is "not newest" and is dropped, and nobody asks again, so the structure stays old until the next edit. The editor (M1-21, Aravind) must ask again after every outcome that is `.busy` or not newest, for example once more when the running parse ends. Add a caller-side test. A later service-side fix: remember that a newer request was refused and let the caller await an "idle" signal |
| M1-18-F2 (DONE: `stalledSince`) | Yazhini | A parse that never returns keeps `running` true, so every later request gets `.busy` for the rest of the run, and a thread is lost. Expose a stalled flag (`stalledSince`), log it once and show it in a debug indicator. Process isolation (XPC or helper) is the only real fix; note it in the risk list (no exploit detail, nothing for the security repo) |
| M1-18-F3 (DONE: cancelled caller returns at once) | Yazhini | A cancelled caller still waits up to `timeout`. Use `withTaskCancellationHandler` to return early |
| M1-18-F4 (DONE: test renamed; the main-thread test already asserts the thread) | Yazhini | Test `theRealParseMatchesTheDirectOneAndRunsOffTheCallersThread` does not check the thread (the next test does): rename or add the check |
| M1-18-F5 | Yazhini | `macos-tsan` is skipped on task PRs by policy: make sure it runs on the daily PR to `main` (thread code) |
| M1-20-F4 (DONE in PR for `m0/editor-tests-f4-f5`) | Vignesh on PR #104 | Rename test `saveIsNotABarrierAndDirtyFollowsTheBytes` and its catalogue name: dirty now follows the saved undo step, not the bytes. Tell M1-21 and the owner docs (typing a letter and deleting it stays dirty, like NSDocument) |
| M1-20-F5 (DONE in the same PR) | Vignesh on PR #104 | A test that forces a failure part way through an undo replay to prove the rollback |
| M1-19-F6 | CI | The 50 MB test failed at its 30 s wall-clock limit on the Mac runner (31.7 s): fixed in PR #106 (growth check, 90 s limit) |
| M1-19-F7 | Vignesh on PR #106 | The 50 MB growth check times a cold 10 MB run first; if it flakes, take the best of two runs. Also add a Release-build benchmark for the real "opens fast" number, and refresh the stale comment above `sample` |
| M1-21-N | Vignesh and Yazhini | M1-21 (editor, Aravind) task row: after every `ParseService` outcome that is `.busy` or not newest, the editor asks again (M1-18-F1) |

## Update — daily branch `release/2026-12-21` (Karthik, 2026-12-21)

Daily PR #101 (`release/2026-12-21` to `main`, label `release:minor`, v0.5.0) is open and waits for the owner.

| Task ID | Task | Owner; review | Status | PR | Follow-ups (not blocking) |
|---|---|---|---|---|---|
| M1-20 | Typed edits with preconditions and byte-exact undo/redo in `DocumentEditor` (package `DocumentEngine`, no manifest change). Version check, UTF-8/NUL/BOM/CRLF safety, line-break style kept, opt-in "localized" tile check, reload barrier, bounded history | Karthik; Vignesh and Yazhini | IN REVIEW | branch `m0/typed-edits-undo` | M1-20-F1: the tile scan is a full rescan, run only for `requireLocalized` and `snapshot()` (50 MB takes 8 s, so never per keystroke); an incremental retile is a later task. F2: the editor wrapper on the main actor and the NSUndoManager bridge belong to M1-21 (Aravind) |


## Update — M1-21 editor (Aravind, 2026-12-21)

| Task ID | Task | Owner; review | Status | PR | Follow-ups (not blocking) |
|---|---|---|---|---|---|
| M1-21 | TextKit 2 source editor in the window (`EditorTextView.swift`, `StructureTracker.swift`, `WorkspaceView.swift`): typing, selection, system undo and redo, Tamil input calls, Return and paste in the file's own line ending, marked text held until commit, no TextKit 1 fallback, tracker that asks the parser again after `.busy` or a stale result (M1-18-F1, M1-21-N). Automatic text changes ship OFF until M1-33 (a temporary step against TEXTSUBST-001) | Aravind; Vignesh | IN REVIEW | branch `m0/editor-ui` | M1-21-F1: undo is the text view's own `NSUndoManager`; the `DocumentEditor` bridge (bytes as truth, dirty by saved undo step, M1-20-F2/F4) moves to M1-22 with save through the engine. M1-21-F2: the model still holds the whole `String`, so each key copies the text (O(n)); M1-22 changes ownership. M1-21-F3: the editor reads files that are not UTF-8 as refused (read-only view is later). Owner tries by hand: real Tamil99 and Anjal typing, Japanese/Chinese/Korean, emoji picker, VoiceOver reading and caret movement, Cmd-Z grouping while typing, paste from a web page |

M1-21 round 1 (Vignesh): B1 fixed (marked text committed by `unmarkText()` and before save, close, quit and file switch). N1, N2, N4, N5 fixed. N3 goes to M1-21-F2: measure the keystroke cost with a 5 MB document before the owner opens big files (each key copies the text about twice). M1-21-F4: Writing Tools and inline prediction stay OFF until M1-33 decides.

## Update — SHIP-12 file operations in the sidebar (Aravind, 2026-12-26)

| Task ID | Task | Owner; review | Status | PR | Follow-ups (not blocking) |
|---|---|---|---|---|---|
| SHIP-12 (with M1-34, M1-02 contract) | New Folder, Rename (inline field, extension sheet R04), Move To... (clash sheet, Keep Both), Move to Trash (confirm sheet, links named, Cancel default), undo and redo of file actions, links to the item named before a change (simple pattern, 2 s limit), hidden direction characters refused in names. Files: `FileItemOperations.swift`, `WorkspaceModel+FileOperations.swift`, `SidebarView.swift`, `IYALApp.swift`, `WorkspaceView.swift`, `WorkspaceFiles.swift`, tests in `FileOperationsTests.swift` | Aravind; Vignesh and Yazhini (it renames, moves and trashes user files) | IN REVIEW | branch `m0/file-operations` | SHIP-12-F1 drag and drop to move (V01, V02, needs a real pointer). F2 several rows at once (T03; the sidebar selects one row). F3 Cmd+Z in the sidebar uses `onKeyPress`; check on a Mac that it fires, the Edit menu item is the sure path. F4 greyed "Can't Undo" is found when the item is used, not when the menu opens. F5 the link scan uses a simple pattern, not the parser (L05). F6 A02 focus back on the row after Rename and sheets |

## Update — SHIP-12 follow-up (Aravind, 2026-12-26)

PR 115 merged into `release/2026-12-26` (Vignesh and Yazhini approved 2c2e215a). The follow-up PR `m0/file-operations-followup` fixes two quick findings (PR 122 already made Move, Trash and undo wait for a running save; this PR adds the wait to New Folder).

| ID | Source | Follow-up | Status |
|---|---|---|---|
| SHIP-12-F7 | Vignesh 1, 2 | `WorkspaceLinks.targetsOf`: a line with only two fence marks, or an indented fence mark, counts as a fence; a `<...>` target with spaces is cut at the space (the sheet would still say complete) | OPEN |
| SHIP-12-F8 | Yazhini 2, Vignesh 3 | Undo and redo of a rename do not check the typed-name rules again | DONE in this PR |
| SHIP-12-F9 | Yazhini 3 | Trash uses the path read from the checked folder handle | DONE in this PR |
| SHIP-12-F10 | Yazhini 1 | Undo and redo of Trash, Move and folder Rename find the item by path only. Record device and inode when trashing or moving and check before restoring. DONE on `m0/karthik-undo-identity`: `ItemIdentity` (device and inode) is recorded with every entry and checked before each undo and redo; 5 Linux tests pass; Yazhini round 1 folded in: identity read again after each step, unreadable identity blocks (fails closed), check-then-act limit written in `ItemIdentity.swift`, swap tests for Move and Trash; Mac run and Yazhini re-check needed | DONE (PR 152, merged e6f56ce) |
| SHIP-12-F11 | Vignesh 4 | `performMove` uses the current root, not the root at the time of the request | OPEN |
| SHIP-12-F12 | Vignesh 5 | `restore` renames out of `~/.Trash` by path; check it again if the app is sandboxed | OPEN |
| SHIP-12-F13 | Yazhini 5 | Edits typed between the Trash sheet answer and the Trash are not in the "will be lost" warning; the undo history is not cleared when another folder opens | OPEN |
| SHIP-12-F14 | Yazhini 4 | A save already running before a change: done in PR 122 (Move, Trash, undo) and in this PR (New Folder) | DONE |

## Update — M1-18 finish (Karthik, 2026-12-21)

One PR holds the rest of the engine work for the parser and editor engine (owner rule: one PR per feature with its follow-ups): ParseService F1 to F4 (`waitUntilIdle`, `stalledSince`, cancel at once, test name), condition 4 as monitoring only (`peakResidentBytes`, `ProcessMemory`), and the saved M1-20-F4 and F5 commit. Still open in M1-18: condition 1 (long fuzz campaign and a non-required nightly workflow; workflow files need owner review) and M1-18-F5 (run `macos-tsan` on the daily PR to main).

**Hand-over for M1-21 (Aravind, editor):** `DocumentEditor` (M1-20) is the engine for typing: apply `ByteEdit` with `expectedVersion`, undo/redo from the engine, `isDirty` follows the saved undo step (like NSDocument), a reload is `reset(model:)`. Keep the engine's byte-level edits behind a main-actor wrapper and a NSUndoManager bridge. Run the parse only through `ParseService`; after a `.busy` or not-newest outcome call `waitUntilIdle()` and ask again with the newest model (M1-18-F1). Do not call `snapshot()` or `requireLocalized` per keystroke (full rescan, 8 s at 50 MB).

## Update — PR #110 follow-ups (Yazhini, non-blocking, 2026-12-21)

| ID | Follow-up |
|---|---|
| M1-18-F6 | `waitUntilIdle` ignores cancellation: with a parse that never returns, every call leaves a waiter that is never removed. Add `withTaskCancellationHandler` (remove the waiter and resume it) or one shared waiter list with a cap |
| M1-18-F7 | Small race in `markStalled`: the watchdog can fire after `finishRun` but before `timer.cancel()`; a newly accepted parse is then marked stalled by mistake for a short time. Pass the request id and check it under the lock |
| M1-18-F8 | A cancelled caller gets `.tilingOnly(.stalled)`, which is the wrong label. Add a separate `.cancelled` limit |
| M1-18-F9 | Read the memory size before taking the state lock (on Linux it reads a file); say "sampled" in the comment, because the value is the size at two points around the parse, not a true peak |
| M1-18-F10 | The comment in the new undo test (`"1ab2c"`) does not match the bytes: tidy it |

M1-21 round 2 (Vignesh): Cmd-Q now commits marked text in every window (test added). Break keys while marked text is active now commit the composition first, then insert (M1-21-F5: confirm with a real input method that Return during composition is handled by the input method and never reaches here).

## Update — M1-22 save through the engine, engine part (Karthik, 2026-12-21)

| Task ID | Task | Owner; review | Status | PR | Notes |
|---|---|---|---|---|---|
| M1-22 (engine part) | Save and reopen through the engine (AC-DOC-006, AC-WORK-013, FR-EXP-001). Engine: `saveTicket` (read-only gives none), `confirmSaved` (read-back must equal the ticket bytes and reopen the same; full reopen up to 2 MiB, UTF-8 check above), stale ticket after a reload, `adopt` bridge (window text to one typed edit on character and CRLF boundaries, line breaks kept as given). App: `WorkspaceFiles.open` and `save(_:to:expecting:)`; `SafeSave` reads the file back inside the coordinated block (step 7); `WorkspaceModel` keeps a `DocumentEditor` and saves through it; new error `notVerified` | Karthik; needs Vignesh and Yazhini (file saving) | IN REVIEW | branch `m0/save-engine` | For M1-21 (Aravind): send one typed edit per keystroke to `WorkspaceModel.document` and drop the `adopt` bridge; the Edited mark then follows `engineIsDirty`. Known: the BOM cannot be removed through the text box (the engine protects it); the displaced-file fingerprint of ADR-006 is still a follow-up |

Review rounds 1 and 2 on PR 112. Fixed in this PR: Vignesh B1 and B1b (typing at the start of a file with a byte order mark, or Select All and typing, now saves with exactly one mark first; the U+FEFF the caret moved is taken out of the text, a U+FEFF of the user elsewhere stays), N2 and N3 (comments for M1-21), Yazhini 1 in part (read-back opens with `O_NOFOLLOW` and needs an ordinary file) and 3 (own message when the disk holds the written bytes). Yazhini 4 is covered by `aReloadDuringTheSaveMakesTheTicketStale`.

| Follow-up | From | What |
|---|---|---|
| M1-22-F1 | Yazhini 1 | Read-back on the same file: compare the inode of the staged file with the file read back (needs a Mac check that `replaceItemAt` keeps the staged inode) |
| M1-22-F2 | Yazhini 2, Vignesh N4 | Run the save, the read-back and the full reopen check off the main actor when M1-21 lands; then drop the 2 MiB limit. AC-DOC-006 evidence: the full reopen check covers files up to 2 MiB |
| M1-22-F3 | Vignesh N1 | `WorkspaceModelTests` for the two `notVerified` branches (needs a `SafeSave` seam in the model) |
| M1-22-F4 | Vignesh N5 | Optional: a confirmed save after more edits stays dirty even with equal bytes (documented, conservative) |
| M1-22-F5 | Vignesh re-check on 44bc3a9 | In a file with a byte order mark, a U+FEFF the user pastes inside the changed region is taken as the file's mark (the first one there). M1-21 removes this: the editor text never holds the mark |

## Update — M1-21 medium step: styled Markdown source (Aravind, 2026-12-21)

| ID | Item | Owner | Status | Evidence | Notes |
|---|---|---|---|---|---|
| M1-21-STYLE | Style the Markdown source while typing (owner's "medium step"): headings sized, bold, italic, strike, inline code, links, quotes, list bullets, fenced code; the symbols stay visible. `MarkdownStyler.swift` (spans off the main thread from parser blocks plus a small inline scanner), applied by `EditorTextView.Coordinator.applyStructure` only when the view holds exactly the parsed bytes and no marked text; newest result wins; `StructureTracker.onResult` keeps the re-ask rule (M1-18-F1) | Aravind; Vignesh | IN REVIEW | branch `m0/styled-editor`; tests `MarkdownStylerTests` (APP-STYLE-001) | Attributes only: bytes and undo history never change. Not done on purpose: hidden symbols, tables and images drawn in place (word-processor mode). Styled only where the parser gave an exact top-level span; opaque blocks stay plain. Bold inside a heading keeps the heading size. Owner hand check: type Tamil inside a heading and a bold word, Cmd-Z, dark mode, a 1 MB file stays plain above 1,000,000 bytes |
| TESTBUILD-002 | Test download is one plain zip (`archive: false` in the upload step) | Aravind | IN REVIEW | same PR | The artifact is the zip itself, not a zip inside a zip |

M1-21-STYLE round 1 (Vignesh): B1 fixed (an opener looks for its closer only 300 bytes ahead (Mac Debug build measured 9 s with 2,000), so the scan is linear; the style task is cancelled by a newer request and checks cancellation between blocks; `maxBytes` lowered to 300,000; test with 99,000 repeats of each opener). N2 checked: a BOM first line already gets its heading (the parser's body starts after the BOM). N3 done: README says the artifact is `IYAL-<short sha>.zip`. N1 (measure the main-thread write on a Mac for a 300 KB file) and the full-storage reset stay open as M1-21-STYLE-F1: apply only the changed block range.
Owner hand check added: open a 300 KB Markdown file, type and hold a key in the middle, and tell us if typing stutters after you pause (M1-21-STYLE-F1).

| M1-30 | Autosave UX contract `ux/contracts/UXC-AUTOSAVE-01-AUTOSAVE.md` (pause 2 s, longest wait 10 s, banner states, Settings off switch) | Nila; Kaviya checks IDs | DONE (PR #117) | merged into `release/2026-12-26` | AC-DOC-010 question answered: option A (AC-DOC010-001). |
| AC-DOC010-WORDING | New AC-DOC-010 wording (autosave into the file; 10 s plus one save; no recovery screen); `spec/acceptance.toml` hash and wording approval `APPR-AC-DOC010-001-WORDING` | Kaviya; Vignesh | IN REVIEW | branch `m0/ac-doc-010-autosave` | Allowed only by owner decision AC-DOC010-001. Iniya must not change it. |
| M1-31 | Autosave safety note (Yazhini) | Yazhini; Vignesh | DONE (PR) | `implementation/audit/M1-31-AUTOSAVE-SAFETY.md` | Note written. M1-24a may start; it must close G1 to G3. |
| M1-36 | Contract fixes from the PR 117 review. One row each below (F1 to F6) | Nila; Kaviya checks IDs | DONE (PR #121) | `ux/contracts/UXC-AUTOSAVE-01-AUTOSAVE.md` | "App now" says what the M1-24a branch does. |
| M1-36-F1 | "At most 10 seconds lost" is 10 s plus one save | Kaviya | DONE | AC-DOC-010 wording, PR #119 | App now: the save starts at most 10 s after the first unsaved edit. |
| M1-36-F2 | T03: marked text at close or quit | Nila | DONE | PR #121 | App now: close, quit, switch and Cmd+S commit the text, then save. Timer, background, minimise and sleep saves wait. This follows Arul's ruling of 2026-12-26 and DIFFERS from check S05 of the M1-31 note as written; Yazhini judges it in the review. |
| M1-36-F3 | B01 and B05: which banner for a file that turns read-only | Nila | DONE | PR #121 | App now: the read-only banner wins and retries stop. |
| M1-36-F4 | B04: name the refusal text | Nila | DONE | PR #121 | App now: the text of UXC-FILEOPS-01-E05, as the contract says. |
| M1-36-F5 | Section 10: list E02, T02 and L03 as UNIT | Nila | DONE | PR #121 | Unit tests are in `AutosaveTests` and `AutosaveQuitTests`. |
| M1-36-F6 | E04: undo to the disk text while a save runs | Nila | DONE | PR #121 | App now: the save ends, the mark stays on, and one more autosave writes the undone text. |
| M1-24a / 24b | Autosave engine and model (Karthik) with the window part and Settings (Aravind scope), one feature in one PR | Karthik; Vignesh, Yazhini | IN REVIEW | branch `m0/autosave`; `AutosaveTests`, `AutosaveQuitTests` | For G1 to G3 of M1-31. AC-DOC-010, AC-NFR-004, FR-WS-005. |
| M1-24c | Autosave acceptance tests, with the kill-the-app tests (S17, S19) and UI checks | Iniya; Vignesh | BLOCKED | none yet | Waits for the M1-24a / 24b PR. |
| M1-24-F1 | A file with more than one hard link is split by the safe-save swap, and autosave makes that happen sooner: warn or refuse (M1-31 section 4). Owner decided WARN (HARDLINK-001). Done: `HardLinks` helper (engine, 3 tests, PR 146). Done on `m0/karthik-hardlink-hook`: the warning alert when such a file is opened, once per file per window (`WorkspaceModel+HardLinks.swift`); SafeSave itself is not changed, saving still works. Needs Vignesh and a Mac run (UI check M1-24-F1-UI: open a file that has a second hard link) | Karthik | IN REVIEW | none yet | Known limit of `SafeSave`, not new. |
| M1-24-F2 | With autosave on, two texts of file operations need a look: the Trash sheet can say "It has unsaved changes. They will be lost." although autosave saves them a moment later; and Undo Rename is refused after an autosave, because the file changed on disk since the rename (U01) | Nila | READY | none yet | Both are safe (nothing is lost). Seen when PR #115 and M1-24a met. |
## Update — M1-33 guard and editor typing through the engine (Karthik with Aravind, 2026-12-26)

| ID | Item | Owner | Status | Evidence | Notes |
|---|---|---|---|---|---|
| M1-33 | Automatic text changes ON (TEXTSUBST-001) with a guard: off in front matter, fenced code (Mermaid too), inline code, link and image destinations, reference definitions, open HTML tags. The user's choice in Edit > Substitutions is kept in app preferences. `AutomaticTextGuard.swift` reads text only | Aravind; Vignesh | DONE | PR #116, e056789 | Replaces the temporary OFF step of OWNER-1219. Not guarded yet: indented code blocks, HTML blocks longer than one line (follow-up M1-33-F1) |
| M1-22 (editor part) | Every change of the window text is one typed edit in the engine at once (`typeIntoEngine`); Save no longer does the first adopt | Karthik; Vignesh | DONE | PR #116, e056789 | The Edited mark still compares window text with the saved text, so undo back to the saved text clears it (the text box keeps its own system undo, one engine step per change). M1-22-F2 (save off the main actor, drop the 2 MiB limit) is NOT done: quit and the Save sheet need the save to finish first, so it needs its own change (M1-22-F2) |

## Update — M1-22-F2 save off the main actor (Karthik, 2026-12-26)

| ID | Item | Owner | Status | Evidence | Notes |
|---|---|---|---|---|---|
| M1-22-F2 | The write, the read-back and the full reopen check run on a background thread (AC-DOC-006, AC-WORK-006, AC-WORK-013). Typing goes on during a save and stays marked Edited. One save at a time. Close, Open Folder, file switch, New File and rename wait for a running save; quit waits with `.terminateLater` and is cancelled when a save fails. The 2 MiB limit of the full reopen check is gone | Karthik; Vignesh, Yazhini | IN REVIEW | branch `m0/save-off-main` | PR #115 (file operations): its rename, move and Trash tasks must `await waitForRunningSave()` before they touch the disk, as New File and rename do here |
| M1-22-F3 | Model tests for the `notVerified` branches (`makeSafeSave` seam). Fixed on the way: after a save that could not be confirmed, going back to the old text no longer clears the Edited mark | Karthik; Vignesh, Yazhini | IN REVIEW | same PR | |
| PR #116 follow-ups 1, 4 | The guard copies the text once, up to the caret's line, and looks only inside lines that can be a fence; a test types through the real view with key events | Karthik; Vignesh | IN REVIEW | same PR | A scan backward from the nearest fence would be wrong: whether a fence opens or closes depends on all fences above it. Items 2 and 3 of that review stay open |

## Update — Release 2026-12-26 follow-ups (Aravind, 2026-12-26)

| ID | Item | Owner | Status | Evidence | Notes |
|---|---|---|---|---|---|
| REL-1226-F1 | Quit or logout has no time limit if a save hangs: the app waits with `.terminateLater` for ever. Add a time limit, then ask the user what to do | Karthik; Vignesh, Yazhini | READY | none yet | From M1-22-F2 / M1-24a. Data is safe (the file is not touched until the swap); the user is stuck |
| REL-1226-F1a | UX contract for the hung-save quit alert: `ux/contracts/UXC-QUIT-01-HUNG-SAVE-ALERT.md` (2 alerts, 3 buttons, keys, data per button) | Nila | DONE (PR open; review by Vignesh) | `m0/nila-quit-alert` | Owner chose Save a Copy… (2026-12-30). Owner OK for the sheet: QUIT-ALERT-001 (2026-12-30). Karthik builds REL-1226-F1 from it |
| REL-1226-F2 | A save at sleep may not finish before the Mac sleeps. The UX contract needs one line that says what the app promises (autosave runs before sleep; if it did not finish, the next wake saves again and the Edited mark stays) | Nila; Kaviya checks IDs | READY | none yet | `ux/contracts/UXC-AUTOSAVE-01-AUTOSAVE.md` |
| REL-1226-F3 | A failed save cancels a logout, then the app asks again. Show the alerts in the same quit round, so the user answers once | Karthik / Aravind | READY | none yet | Related: M1-22-F2 round 1 (a save that fails during another window's quit alert cancels the quit) |
| REL-1226-F4a | Keep the `hold()` check when `ask()` changes | Karthik; Vignesh | READY | Vignesh note | Do not drop it in a later refactor of the quit path |
| REL-1226-F4b | Cmd+S that joins a running autosave must keep `onlyIfExists` | Karthik; Vignesh | READY | Vignesh note | Otherwise Cmd+S could put back a deleted file |
| REL-1226-F4c | `autosaveCheckTask` is not cancelled when a new check starts | Karthik; Vignesh | READY | Vignesh note | Cancel the old task first |
| REL-1226-F5 | Update check S05 of the M1-31 note: close, quit and switch commit the marked text first (Arul's ruling, UXC-AUTOSAVE-01 M1-36-F2). Timer, background, minimise and sleep saves still never force it | Yazhini | READY | `implementation/audit/M1-31-AUTOSAVE-SAFETY.md` S05 | Only Yazhini edits that note |
| AC-DOC010-001 | Owner decision is in `spec/decisions.toml` and `project/DECISION_LOG.md` on `release/2026-12-26` and reaches main with the release PR | Arul | DONE (with the release PR) | PR #119 | Rule: a decision counts when it is on main |

## Update — Quick Open (Kaviya pick, Aravind build, 2026-12-26)

| ID | Item | Owner; review | Status | Evidence | Notes |
|---|---|---|---|---|---|
| SHIP-13 | File > Open Quickly... (Cmd+P): type part of a file name, arrows choose, Return opens. Ranking: exact name, name prefix, name contains, path contains, letters in order; ignores case and accents; Tamil works; 50 rows at most. Opens through `select`, so the unsaved-edit question stays. P1 "Search filenames" (AC-IO-001, name part). Files: `QuickOpenMatcher.swift`, `QuickOpenView.swift`, small edits in `IYALApp.swift`, `WorkspaceView.swift`, `WorkspaceModel.swift`; tests `QuickOpenMatcherTests` | Aravind; Vignesh | IN REVIEW | branch `m0/quick-open` into `release/2026-12-26` | Matcher checked on Linux (4 cases). The sheet is written without a Mac build: the macOS CI on the head commit is the first compile. SHIP-13-F1 search inside document text (rest of AC-IO-001). F2 recent files first in an empty query. Needs UX contract check by Nila (no contract yet) |
## Update — FR-DOC-006 document outline (Aravind, 2026-12-26)

| ID | Item | Owner | Status | Evidence | Notes |
|---|---|---|---|---|---|
| OUTLINE-1 | Outline button in the toolbar (Opt+Cmd+O): a popover lists the headings of the open Markdown file, indented by level; a click or Return puts the caret there and focuses the editor. `DocumentOutline.swift` (reads text only, skips front matter and fenced code and Mermaid), `OutlineView.swift`; small hooks in `EditorTextView` and `WorkspaceView` | Aravind; Vignesh | IN REVIEW | branch `m0/document-outline`; `DocumentOutlineTests` (APP-OUTLINE-001) | Scanner checked on Linux (7 tests); the macOS CI on the head commit is the first compile of the views. Not done on purpose: underlined (setext) headings, headings inside quotes or lists, a mark for the current heading, a sidebar outline (M2). No new acceptance criterion exists for FR-DOC-006; Kaviya should write one. Owner hand check: open a file with headings, press Opt+Cmd+O, pick one |

## Update — FR-TERM-009 Open Terminal Here (Aravind, 2026-12-26)

| ID | Item | Owner | Status | Evidence | Notes |
|---|---|---|---|---|---|
| TERM-HERE-1 | Terminal > Open Terminal Here (AC-TERM-002): a new terminal starts in the folder of the open document. Only a folder inside the workspace (links resolved) is used; otherwise the item is greyed. `TerminalPanelModel.newSessionHere`, one menu item in `IYALApp.swift`, one line in `WorkspaceView.swift` | Aravind; Vignesh | IN REVIEW | branch `m0/terminal-open-here`; `TerminalOpenHereTests` (APP-TERM-002) | Not done: a sidebar context-menu item for a folder (needs `SidebarView.swift`, a hot file), a shortcut, the choice of start folder in Settings (rest of FR-TERM-009). Owner hand check: open a file in a subfolder, Terminal > Open Terminal Here, type `pwd` |

Follow-up rows from the outline (PR #130):

| ID | Item | Owner | Status | Notes |
|---|---|---|---|---|
| OUTLINE-F1 | FR-DOC-006 has no acceptance criterion. Write one (list of headings, caret moves, skips front matter and code). Needs the owner's approval, because acceptance criteria change only with it | Kaviya | READY | Iniya must not write it |
| OUTLINE-F2 | The outline list is rebuilt from the whole text on every redraw while open. Cache it by text version (or build it off the main actor) before big files | Aravind; Vignesh | READY | The scan is fast (huge-text test), but the redraw repeats it |
| OUTLINE-F3 | Owner hand check: open a file with headings, press Opt+Cmd+O, pick one; the caret and scroll go there and typing continues | Owner | READY | First compile and run is on the Mac CI build |
## Update — Find in Workspace (Aravind, 2026-12-26)

| ID | Item | Owner | Status | Evidence | Notes |
|---|---|---|---|---|---|
| FINDWS-1 | Edit > Find in Workspace... (Shift+Cmd+F): a sheet searches the text of every Markdown file in the workspace (case and accents ignored, plain text). Each hit shows the line, file and line number; Return or double-click opens the file with the caret on the match. Read only: no index file, nothing written. `WorkspaceSearch.swift`, `FindInWorkspaceView.swift`; small hooks in `WorkspaceModel`, `WorkspaceView`, `IYALApp` | Aravind; Vignesh | IN REVIEW | branch `m0/find-replace`; `WorkspaceSearchTests` (APP-SEARCH-002, 9 tests, run on Linux) | Covers AC-IO-001 (no new criterion). The macOS CI on the head commit is the first compile of the view. Not done on purpose: replace, regex, whole-word, other file types, index for big workspaces, highlight of all hits in the open file |


## Update — GitHub compatibility notice (Aravind, 2026-12-27)

| ID | Item | Owner; review | Status | Evidence | Notes |
|---|---|---|---|---|---|
| COMPAT-1 | Toolbar button "GitHub Compatibility" (Opt+Cmd+G; profile section 7 point 3, FR-EXP-005): a popover lists, with line numbers, what GitHub shows differently (wiki links, `%%` comments, `==mark==`, `:::` containers, definition lists, heading attributes, inline footnotes, script/iframe/style/form HTML). Choosing a row moves the caret. Text is never changed. Files: `CompatibilityScanner.swift`, `CompatibilityView.swift`, one line in `WorkspaceView.swift` | Aravind; Vignesh | IN REVIEW | branch `m0/compat-notice`; `CompatibilityScannerTests` (6 tests, run on Linux with Swift 6.3.1) | Not done: a count badge on the button, a View menu item, other findings (for example a link to a missing file) |

## Update — Daily release PR 2026-12-26, second PR (Aravind, 2026-12-26)

PR 126 (v0.7.0) merged at 11:03 UTC. The same branch `release/2026-12-26` then took four more features, so a second daily PR goes to main. Label `release:minor`, so the next version is `v0.8.0`. Only the owner merges it (merge commit, not squash).

| Feature | Task PR | Status |
|---|---|---|
| Quick Open (Cmd+P) | #129 | in release branch |
| Document outline (Opt+Cmd+O) | #130 | in release branch |
| Find in Workspace (Shift+Cmd+F) | #131 | in release branch |
| Open Terminal Here | #133 | in release branch |

Non-blocking follow-ups (none blocks the release):

| ID | Item | Owner | Status |
|---|---|---|---|
| SHIP-13-F3 | Quick Open uses Cmd+P. Decide Cmd+P or Cmd+Shift+O (Xcode and macOS habit) | Nila; owner | READY |
| SHIP-13-F4 | The Trash fallback in the file operations should throw, not carry on quietly | Aravind | READY |
| SHIP-13-F5 | Write the UX contract for Quick Open, and a UI test that opens the sheet | Nila; Iniya | READY |
| FINDWS-F1 | A new search must cancel the old one (old results must not appear later) | Aravind | READY |
| FINDWS-F2 | Check the file size before reading the whole file (the 2 MB limit is checked after the read today) | Aravind | READY |
| FINDWS-F3 | Use one parser model per file, not one shared object | Aravind | READY |
| FINDWS-F4 | The 100 ms delay before the caret moves after opening a hit is a timer guess; make it wait for the editor | Aravind | READY |
| TERM-HERE-F1 | Add a test with an odd folder name (spaces, Tamil, quotes, leading dash) | Aravind; Iniya | READY |
| TERM-HERE-F2 | A folder can change between the check and the chdir; check again at start or use the checked handle | Karthik; Yazhini | READY |
| OUTLINE-F1, F2, F3 | See the rows above. F1 (FR-DOC-006 acceptance criterion) needs the owner's approval; F2 list caching; F3 owner hand check Opt+Cmd+O | Kaviya; Aravind; owner | READY |

## Update — Markdown Preview pane (Aravind, 2026-12-27)

| ID | Item | Owner; review | Status | Evidence | Notes |
|---|---|---|---|---|---|
| PREVIEW-1 | Preview pane (toolbar button, Opt+Cmd+P): the open Markdown file as formatted blocks, with tables (AC-DOC-003) and local images (AC-DOC-004, first part). Read only. Remote images are never fetched; paths outside the open folder or through links that point out are refused; SVG waits for its sanitiser decision. Mermaid, HTML and front matter show as source. Files: `MarkdownPreviewModel.swift`, `MarkdownPreviewInline.swift`, `MarkdownPreviewView.swift`, one line in `WorkspaceView.swift` | Aravind; Vignesh | IN REVIEW | branch `m0/markdown-preview`; `MarkdownPreviewModelTests` (12 tests, run on Linux with Swift 6.3.1), `MarkdownPreviewInlineTests` (Mac only) | The SwiftUI views and the inline reader first compile on the Mac CI. Not done: View menu item, drawing Mermaid, SVG, click on a preview block to move the editor caret |
| PREVIEW-2 | File > Export as PDF... (Shift+Cmd+E; FR-EXP-003 first part): the formatted preview, with tables and local images, into a PDF the user names in the save panel. Real text in the PDF. Files: `PreviewPDFExporter.swift`, small edits in `MarkdownPreviewView.swift` and `IYALApp.swift` | Aravind; Vignesh | IN REVIEW | branch `m0/preview-pdf-export` (stacked on PREVIEW-1, PR #139); `PreviewPDFExporterTests` (Mac CI) | A page break can cut a line of text in half (follow-up PREVIEW-2-F1: break between blocks). Dark mode always exports in light colours. No headers, page numbers or print dialog yet |

Follow-ups from Vignesh's review of PR #139 (non-blocking):

| ID | Item | Owner | Status |
|---|---|---|---|
| PREVIEW-1-F1 | A bullet list right after a paragraph line (no blank line) should end the paragraph (CommonMark) | Aravind | READY |
| PREVIEW-1-F2 | Front matter: a `---` rule far above another `---` is read as front matter; add a limit or a key/value check | Aravind | READY |
| PREVIEW-1-F3 | Absolute paths like `/Users/me/a.png` are read as folder-relative; make the note say so | Aravind | READY |
| PREVIEW-1-F4 | Use `LazyVStack` for long documents; add a pixel limit for decoded images (ImageIO) | Aravind | READY |
| PREVIEW-1-F5 | Image check and read are two steps (small race if a link is swapped); open once and check the handle | Karthik; Yazhini | READY |

Follow-ups from Vignesh's review of PR #140 (non-blocking):

| ID | Item | Owner | Status |
|---|---|---|---|
| COMPAT-1-F1 | Cache the regexes (static) and compute the issues once when the popover opens, off the main thread; large files can lag today | Aravind | PART DONE: regexes compiled once (branch `m0/visual-2`); the popover still scans on the main thread |
| COMPAT-1-F2 | A line that ends with only CR (no LF) is read as one line | Aravind | DONE (branch `m0/visual-2`) |
| COMPAT-1-F3 | `previousBlank` is not updated after a closing fence or front matter, so `: text` after a code block can be flagged as a definition list | Aravind | DONE (branch `m0/visual-2`) |

| PREVIEW-3 | GitHub alerts (`> [!NOTE]`, TIP, IMPORTANT, WARNING, CAUTION) show as callouts in the preview and the PDF (FR-DOC-005 callouts). Also closes PREVIEW-1-F1 (a list can start right after a paragraph line) and PREVIEW-1-F2 (a `---` pair is front matter only when its first line is key/value text) | Aravind; Vignesh | IN REVIEW | branch `m0/preview-pdf-export` (integration branch for the day); 3 new model tests (15 on Linux) | Callout colours are named system colours; Mac look not checked |
| PREVIEW-1-F4 (done) | The preview builds blocks lazily (`LazyVStack`) and decodes images at 3,000 pixels at most (ImageIO), so a long document or a huge picture stays light. Small pictures keep their size (not enlarged) | Aravind; Vignesh | IN REVIEW | branch `m0/preview-pdf-export`; Mac CI only (no Linux test) | Small pictures are not enlarged, large ones scale down to the pane width |
## Update — Link integrity (Karthik, 2026-12-27)

| ID | Item | Owner | Status | Evidence | Notes |
|---|---|---|---|---|---|
| LINKS-1 | Edit > Check Links... (Shift+Cmd+L): a sheet lists links that point nowhere (missing file, missing heading, capital letters differ, leaves the workspace); choosing one opens the file at that line. Read only: no index, nothing written. Engine in `Packages/DocumentEngine/Sources/MarkdownParser/Links/` (`LinkScanner`, `LinkResolver` with GitHub heading anchors, `LinkChecker`). The "N documents link to this" scan of file operations (UXC-FILEOPS-01-L01, L05) now uses the same scanner, so links in code spans and front matter are no longer counted | Karthik; Vignesh | IN REVIEW | branch `m0/link-integrity`; `LinkCheckerTests` (ENGINE-LINK-001, 14 tests, run on Linux with Swift 6.2.1, warnings as errors), `WorkspaceLinkCheckTests` (APP-LINKS-001; the run logic was also run on Linux with stubs) | Covers AC-WORK-007 and FR-DOC-008 (no new criterion). Owner decision FILEOPS-LINKS-001 kept: links are listed, never rewritten. Not done on purpose: indented code blocks, bare URLs, HTML `href`, rewriting links. The sheet views are compiled first on the Mac CI |

## Update — Link check hardening (Karthik, 2026-12-27; follow-ups of PR 136, Vignesh)

| ID | Item | Status |
|---|---|---|
| LINKS-F1 | Only each document's links and heading anchors are kept, not its text (`DocumentLinks`) | DONE in this PR |
| LINKS-F2 | A work budget inside the scanner (16 steps per byte): 5 MB of `[` is scanned in bounded time; test added | DONE in this PR |
| LINKS-F3 | Links into hidden folders (`.github/...`) and into folders reached through a symbolic link are not called broken | DONE in this PR |
| LINKS-F4 | Heading anchors: underlined titles (`===`, `---`), headings in quotes and lists, `_emphasis_` marks dropped | DONE in this PR |
| LINKS-F5 | Names in another Unicode form (NFC or NFD, Tamil vowel signs) match as on APFS; test added | DONE in this PR |
| LINKS-F6 | Two equal links on one line have different list ids (byte offset in the id) | DONE in this PR |
| LINKS-F7 | The run stops when the sheet closes; unused variable removed. Not done: the 100 ms wait before the caret moves (same as FINDWS-F4, needs an editor event) | PARTLY DONE |
## Update — Git Changes (Karthik, 2026-12-27)

| ID | Item | Owner | Status | Evidence | Notes |
|---|---|---|---|---|---|
| GIT-1 | Edit > Git Changes... (Option+Shift+Cmd+G): a sheet shows the branch and the files Git sees as changed (M, A, D, R, ??, conflicts) for the open workspace, also when the workspace is a folder inside a bigger repository. Choosing a Markdown file opens it. Read only, FR-WS-008 first part. `git status --porcelain=v2 -z --no-optional-locks`, with the repository's own `core.fsmonitor` and hooks switched off and a clean environment, 10 s limit, 16 MB output limit. Files: `GitStatus.swift`, `GitChangesView.swift`, 3 small hooks | Karthik; Vignesh, Yazhini (runs an outside program) | IN REVIEW | branch `m0/git-changes`; `GitStatusTests` (APP-GIT-001, 9 tests run on Linux with real git 2.43) | No acceptance criterion exists for FR-WS-008 (M7): Kaviya to write one, owner to approve. Not done on purpose: stage, commit, diff view, badges in the sidebar (hot file), ignored files, submodules. Needs a UX contract by Nila. Mac CI is the first compile of the sheet |

| LINKS-2 | Edit > Linked From... (Option+Cmd+L): lists the documents that link to the open file, with line and link text; Return opens the document at the link. Same engine (`LinkChecker.backlinks`), read only. Files: `LinkedFromView.swift`, `WorkspaceLinkCheck.swift` (shared walk), 3 hook lines | Karthik; Vignesh | ON integration branch `m0/karthik-integration` | `BacklinkTests` (2), `WorkspaceLinkCheckTests` | Not done: a count in the sidebar, folders as targets in the UI (the engine handles them) |
## Update — Release 2026-12-27, editor writing tools (Aravind, 2026-12-27)

| ID | Item | Owner; review | Status | Evidence | Notes |
|---|---|---|---|---|---|
| WRITE-1 | Format menu (AC-DOC-002, AC-DOC-009): Bold Cmd+B, Italic Cmd+I, Strikethrough Shift+Cmd+X, Code Opt+Cmd+E, Link Shift+Cmd+K, Heading 1 to 3 Opt+Cmd+1..3, Body Text Opt+Cmd+0, Bulleted list, Numbered list, Quote. Each is a toggle and one typed edit with its own undo step; line endings stay. `MarkdownFormatter.swift` (pure) | Aravind; Vignesh | IN REVIEW | branch `m0/editor-writing-tools`; `MarkdownFormatterTests` (28, run on Linux) | Not done on purpose: bold or italic over several lines (beeps), word selection at a bare caret, fence check |
| WRITE-2 | Status bar under the editor: line and column, words and characters, selected words; View > Hide Status Bar (app setting). Counts run off the main thread after 150 ms. `DocumentStatistics.swift`, `EditorTools.swift` | Aravind; Vignesh | IN REVIEW | `DocumentStatisticsTests` (11, Linux), `EditorToolsTests` (Mac) | Files over 5 million units show no counts |
| WRITE-3 | Edit > Go to Line... (Cmd+L; also a click on the position in the status bar): `12` or `12:5` | Aravind; Vignesh | IN REVIEW | same tests | |
| SHIP-13-F3 | Quick Open stays Cmd+P | Arul; owner | DONE | `spec/decisions.toml`, `project/DECISION_LOG.md` | |
| OUTLINE-F1 | AC-DOC-011 for FR-DOC-006 (owner-approved); baseline entry for FR-DOC-006 removed | Kaviya; owner | DONE | `acceptance/ACCEPTANCE_SPECIFICATION.md` section N, `spec/acceptance.toml` | Outline tests now also cover AC-DOC-011 |

Owner hand check: open a file, select a word, Cmd+B, Cmd+Z; Opt+Cmd+2 on a line; Cmd+L, type 3; look at the status bar with a Tamil word.
| PREVIEW-4 (dropped) | A word count under the preview was dropped: the editor writing tools already show words, characters and lines in the status bar (`DocumentStatistics.swift`, FR-DOC-002) | Aravind | DROPPED | — | The shared front matter check `MarkdownPreviewModel.frontMatterEnd` stays for the preview |

Follow-ups from Vignesh's early review of the preview branch (non-blocking):

| ID | Item | Owner | Status |
|---|---|---|---|
| PREVIEW-1-F6 | Pictures within 3,000 pixels now go through `NSImage(data:)` and keep their own size and scale; only larger ones are scaled down. Check a small and a 2x picture on the Mac | Aravind | IN REVIEW (code done, Mac check open) |
| PREVIEW-1-F7 | Animated GIFs show the first frame only | Aravind | READY |


| LINKS-3 | Edit > Insert Link to File... (Option+Cmd+K): pick a file by name (same ranking as Quick Open); a Markdown link with a relative, portable path is typed at the caret (selected text becomes the link text; Undo takes it back). Engine `LinkBuilder` (relative path, encoding only where Markdown needs it; test reads each built link back to the same file). Files: `InsertLinkView.swift`, 3 hook lines | Karthik; Vignesh | ON integration branch | `LinkBuilderTests` (3, Linux) | Brackets in the label are dropped (line breaks become a space). Not done: link to a heading, images and other assets in the picker (the picker lists Markdown files only), Tamil file-name ranking by transliteration |

Follow-ups from the reviews of the integration branch (none blocks):

| ID | Item | Owner | Status |
|---|---|---|---|
| GIT-F1 | On timeout git is stopped with SIGTERM only: use kill after a short wait and wait for exit; count the output cap over both pipes together; stop splitting all 16 MB into strings before the 5,000 cap (Yazhini N4) | Karthik; Yazhini | DONE on `m0/karthik-integration-2` (SIGKILL after 1 s, one cap over both pipes, parse stops at the cut; 2 new tests, 16 pass on Linux with real git); needs Yazhini review |
| GIT-F1-N | Yazhini, non-blocking: git's own child processes are not killed on timeout. DONE on `m0/karthik-git-group`: git starts in its own process group and a stop ends the whole group; test added (17 tests pass on Linux; Mac run needed) | Karthik | IN REVIEW |
| GIT-F2 | `GIT_CEILING_DIRECTORIES`: a workspace without its own repository can show a parent repository such as one in the home folder (shows only own-folder entries; Yazhini N5) | Karthik | READY |
| LINKS-F8 | (lookup scan: DONE on `m0/karthik-integration-2`, documents are keyed by NFC spelling once) two-line setext titles; move the FR-WS-008 comment; replace the 100 ms wait before the caret moves in the sheets with an editor event (Vignesh, non-blocking) | Karthik | READY |
| LINKS-F9 | FR-DOC-008 and FR-WS-008 have no acceptance criterion and no UX contract (Check Links, Linked From, Insert Link, Git Changes): Kaviya to write criteria for the owner's approval, Nila the contracts | Kaviya; Nila | READY |
| WRITE-4 | Smart lists (AC-DOC-009): Return continues a bullet, number, task box or quote; Return on an empty item ends the list; Tab and Shift+Tab (also Cmd+] and Cmd+[) indent and outdent list items. Opt+Return is a plain break. `ListEditor.swift` (pure) | Aravind; Vignesh | IN REVIEW | branch `m0/smart-lists` (stacked on PR 137); `ListEditorTests` (16, Linux) | Later numbers are not renumbered; no change in front matter or fenced code |
| WRITE-5 | Insert menu (AC-DOC-009): Code Block, Mermaid Diagram, Table, Horizontal Rule at the caret with blank lines around; selected lines go inside a fence. Plain Markdown only. `MarkdownInserter.swift` (pure) | Aravind; Vignesh | IN REVIEW | branch `m0/insert-menu` (stacked on `m0/smart-lists`); `MarkdownInserterTests` (11, Linux) | No shortcuts yet; no check for the caret inside code |

Follow-ups from Vignesh on PR 137 (non-blocking): WRITE-F1 italic around a `*` that is part of the text (`2*3*4`) counts as already italic; WRITE-F2 a heading on a line indented 4 or more spaces drops the indent; WRITE-F3 cache the status-bar setting and avoid the full string copy every 150 ms if big files feel slow. Items 1 (owner words), 2 (blank selection) and 5 (type, Bold, undo test) are done in the smart-lists and Insert menu PR.
| WRITE-6 | Format > Lines (AC-DOC-009): Move Line Up/Down (Ctrl+Cmd+Up/Down), Duplicate Line (Shift+Cmd+D), Delete Line (Ctrl+Shift+K). Keeps line endings; the end of the file keeps its own state. `LineEditor.swift` (pure) | Aravind; Vignesh | IN REVIEW | branch `m0/insert-menu` (combined PR); `LineEditorTests` (11, Linux) | |
| WRITE-7 | Format > Toggle Task (Opt+Cmd+X): task boxes of list items; open boxes get checked, all checked get cleared, plain items get a box. In `ListEditor.swift` | Aravind; Vignesh | IN REVIEW | branch `m0/insert-menu`; 4 more `ListEditorTests` | |

Follow-ups from Vignesh on PR 141 (non-blocking): WRITE-F4 `ListEditor.parse` treats `* * *` (a rule) as a bullet. WRITE-F1 to F3 as above. Blocking items 1 and 2 (CRLF cut by Characters instead of UTF-16 units) are fixed with CRLF tests; item 3 (outdent of a quoted item) is fixed too.

Follow-ups from Vignesh on PR 141 (non-blocking): WRITE-F4 `ListEditor.parse` treats `* * *` (a rule) as a bullet. Blocking items 1 and 2 (CRLF cut by Characters instead of UTF-16 units) are fixed with CRLF tests, and item 3 (outdent of a quoted item) too.

## Update — DOCX export, engine (Karthik, 2026-12-27)

| ID | What | Owner | Status | Notes |
|---|---|---|---|---|
| DOCX-1 | DOCX export at structure level F1 (TD018-DOCX-001), engine only: `ZipWriter`, `MarkdownStructure` + `MarkdownInlines` (small reader; Arul chose it over a cmark shim change; can be replaced later), `DocxExport` (headings, lists, tasks, quotes, code, tables, web links, local PNG/JPEG/GIF, Tamil text), `ExportReport` | Karthik; Vignesh | IN REVIEW | branch `m0/karthik-integration-2`. 24 + 5 Linux tests; the file opens in pandoc and LibreOffice (checked by hand once). No menu item yet. |
| DOCX-F1 | File > Export > Word Document...: save panel, image loader that stays inside the workspace, report sheet, UX contract from Nila | Aravind; Nila | READY | needs the engine PR first |
| DOCX-F2 | Open the sample file in Word on a Mac (Tamil font, lists, table) | owner or Iniya | READY | not possible on Linux |
| DOCX-F4 | DOCX: reference-style links and images (`[text][id]`, `[id]`, picture form) with `[id]: address "title"` lines, taken out of the text; first definition wins; not in code fences or after a paragraph line; bounded. Branch `m0/karthik-docx-refs`; 6 new Linux tests (177 pass) | Karthik | IN REVIEW | needs Vignesh (parser files) |
| DOCX-F3 | Replace the small reader by one that walks the cmark tree when the shim reports levels, links and cells | Karthik | LATER | parser files need both reviewers |

## Update — pinned documents, first UI (Karthik, 2026-12-27)

| ID | What | Owner | Status | Notes |
|---|---|---|---|---|
| PIN-1 | Pinned documents (PINNED-001, AC-WORK-017): `PinnedDocuments` and `PinnedLibrary` (engine, 13 tests), `PinnedStore` (app storage file, never in the workspace, never written over when unreadable), File > Pin Document / Unpin Document (Ctrl+Cmd+P; Opt+Cmd+P is the preview toggle), Open Quickly lists pins first with a pin mark, missing pins shown with Remove Pin, pins follow app renames and moves (`retarget`) | Karthik; Vignesh | IN REVIEW | branch `m0/karthik-integration-2`. Linux: engine tests, matcher tests and store tests run in a harness. The SwiftUI parts (QuickOpenView, menu item, model hooks) compile only on the Mac run. |
| PIN-F1 | Mac UI check: Open Quickly with pins and a missing pin; Pin Document menu text; rename of a pinned file keeps the pin | Iniya | READY | needs the Mac run |
| PIN-F2 | Pins in the sidebar (a section at the top) | Aravind with Nila contract | LATER | Quick Open is the first UI (owner proposal) |


| PREVIEW-5 | Links in the preview (FR-DOC-008, internal document links): a relative link to a Markdown file in the open folder opens that file (through the normal select, so unsaved edits still get the question); web links open in the browser; `#section`, other schemes and paths outside the folder stay plain text | Aravind; Vignesh | IN REVIEW | branch `m0/preview-pdf-export`; `testLinkTargets` (Linux), `testRelativeLinksToFilesInTheFolderBecomeFileLinks` (Mac CI) | `#section` jumps and links to non-Markdown files are not followed yet |
| PREVIEW-6 | `[text](#section)` links in the preview scroll to the heading (GitHub style anchors, repeated titles get `-1`, `-2`; Tamil titles work). Part of FR-DOC-008 | Aravind; Vignesh | IN REVIEW | branch `m0/preview-pdf-export`; `testHeadingAnchorsFollowGitHub` (Linux), `testSectionLinksCarryTheirSlug` (Mac CI) | Only top level headings; headings inside quotes are not targets |

Follow-ups from Vignesh's review of PREVIEW-5 (non-blocking):

| ID | Item | Owner | Status |
|---|---|---|---|
| PREVIEW-5-F1 | A link to a folder or to a file that is not in the Markdown list does nothing and gives no hint; show a short note (for example "This file is not a Markdown file in the list") | Aravind | DONE (branch `m0/visual-2`: a short notice in the title bar) |
| PREVIEW-5-F2 | Test for a link inside the folder that points to another file inside it (added: `testALinkInsideTheFolderThatPointsToAnotherFileInsideIsFollowed`) | Aravind | DONE |

| PREVIEW-7 | Footnotes in the preview (FR-DOC-005): `[^id]: text` definitions move to a numbered list at the end; `[^id]` shows as a raised number; a reference without a definition stays as typed. The file is not changed | Aravind; Vignesh | IN REVIEW | branch `m0/preview-pdf-export`; `testFootnotesMoveToTheEndWithNumbers` (Linux) | The number is not a link to the note yet |
| PREVIEW-6-F1 | Check on the Mac that scrolling far down in a long document works with `#section` links (lazy blocks) | Owner or Aravind | READY (no Mac for a week; CI cannot see it) |

Follow-ups from Vignesh's review of PREVIEW-7 (non-blocking):

| ID | Item | Owner | Status |
|---|---|---|---|
| PREVIEW-7-F1 | Number notes in the order they are first used (as GitHub does), not the order they are defined | Aravind | DONE (branch `m0/visual-2`) |
| PREVIEW-7-F2 | `[^a]` inside inline code is replaced too; skip code spans | Aravind | DONE (branch `m0/visual-2`) |
| PREVIEW-7-F3 | A footnote body with a line break shows the break; join lines with a space in the footnote view | Aravind | DONE (branch `m0/visual-2`) |
| PREVIEW-7-F4 | Definitions inside quotes or lists, and notes with several paragraphs, are not moved | Aravind | READY |

| PREVIEW-8 | Colours for fenced code in the preview and the PDF: comments, strings, numbers and keywords for Swift, C family, JS/TS, Java/Kotlin/Go/Rust, Python, shell, YAML/TOML and JSON; other languages stay plain. Text is never changed. `CodeHighlighter.swift` (+ view hook) | Aravind; Vignesh | IN REVIEW | branch `m0/visual-2`; `CodeHighlighterTests` (5 tests, Linux) | A scanner, not a parser: raw strings, heredocs and nested comments are approximate. Colours are system colours; contrast not checked on a Mac |

Follow-ups from Vignesh's review of PREVIEW-8 (non-blocking):

| ID | Item | Owner | Status |
|---|---|---|---|
| PREVIEW-8-F1 | Colours are rebuilt on every redraw for big code blocks; cache the styled text by (code, language) | Aravind | READY |
| PREVIEW-8-F2 | Check contrast of the code colours in dark mode and with Increase Contrast on a Mac (no Mac for a week) | Owner or Aravind | READY |

| WRITE-8 | Insert > Align Table (Ctrl+Opt+Cmd+A): lines up the columns of the pipe table at the caret; keeps alignment marks, escaped pipes, code spans and line endings; Tamil and wide characters counted as seen. `TableFormatter.swift` (pure) | Aravind; Vignesh | IN REVIEW | branch `m0/editor-next`; `TableFormatterTests` (10, Linux) | Waits for a free Mac slot |
| WRITE-9 | Typing `*`, `_`, backtick, `~`, `[`, `(` over a one-line selection wraps it; pasting one web address over selected text makes `[text](address)` (never fetched); Edit > Next/Previous Heading (Opt+Cmd+Down/Up). `SmartTyping.swift` (pure) | Aravind; Vignesh | IN REVIEW | branch `m0/editor-next`; `SmartTypingTests` (5, Linux) | |
| WRITE-10 | Format > Lines > Sort Lines and Join Lines (Ctrl+J). In `LineEditor.swift` | Aravind; Vignesh | IN REVIEW | branch `m0/editor-next`; 3 more `LineEditorTests` | Sort uses the system's language order |
Vignesh e30d2e6 follow-ups done: no wrap or paste-link inside code, Mermaid or front matter; paste link skips text with brackets and bare schemes. Previous Heading from inside a heading line goes to the start of that heading (kept, tested).
| PREVIEW-9 | File > Export as HTML... (FR-EXP-003): the formatted preview as one self contained HTML page. All text escaped; no script, no remote file; a Content-Security-Policy tag blocks everything but inline style. Only web, mail and `#section` links are kept; pictures become their alt text; headings get GitHub style anchors; dark mode follows the reader's setting. Files: `PreviewHTMLExporter.swift` (Linux tested), `PreviewHTMLExport+Mac.swift`, small menu line in `IYALApp.swift` | Aravind; Vignesh | IN REVIEW | branch `m0/visual-3`; `PreviewHTMLExporterTests` (5 tests, Linux) | Links to other files and picture data are not exported yet. Page look not checked in a browser by a person |
| PREVIEW-9-F1 | Vignesh: inline scans can grow with the square of the text; a work budget was added (text over 3,000 characters in one block is written plain, escaped) | Aravind | DONE (branch `m0/visual-3`) |
| PREVIEW-10 | Emoji shortcodes (`:tada:`, `:+1:`, about 100 names) show as emoji in the preview and the HTML export. Display only; code spans, unknown names, times like 10:30:45 and `\:` stay as typed. Files: `EmojiShortcodes.swift` (Linux tested), one line each in `MarkdownPreviewInline.swift` and `PreviewHTMLExporter.swift` | Aravind; Vignesh | IN REVIEW | branch `m0/visual-3`; `EmojiShortcodesTests` (3 tests, Linux) | Not in the PDF look check on a Mac; shortcodes inside link addresses are also replaced |
| PREVIEW-9-F2 | Vignesh: the 3,000 character cap was too small; replaced by a step counter (400,000 steps per text, normal paragraphs never reach it) and a 2,000 character window for the `<...>` autolink search | Aravind | DONE (branch `m0/visual-3`) |
| PREVIEW-10-F1 | Vignesh: emoji replacement no longer touches link addresses `](...)` or autolinks `<...>` | Aravind | DONE (branch `m0/visual-3`) |
| PREVIEW-9-F3 | Vignesh: the real length of each `<` scan is charged to the work budget | Aravind | DONE (branch `m0/visual-3`) |

WRITE-F1 to F4 (branch `m0/editor-polish`): F4 done (`* * *` is a rule, not a bullet). F2 done (a heading mark leaves a line indented 4+ columns alone, because it is a code line). F1 closed as not a bug: `2*3*4` is italic in CommonMark, so Italic takes it off; stars with blanks around them are plain text (test added). F3 (cache the status-bar setting) is next.
Also on `m0/editor-polish`: Join Lines drops the list marker, task box or quote mark of the joined line (`- a` + `- b` gives `- a b`); Sort Lines keeps a stable order for lines the language order calls equal. WRITE-F3 stays open (status-bar setting cache and string copy): it needs profiling on a Mac, so it waits for a Mac slot.
| WRITE-11 | Edit > Toggle Comment (Cmd+/): wraps each selected non-blank line in `<!-- -->` or takes the marks away; not in code, Mermaid or front matter; lines with `--` or `-->` are refused. `CommentToggler.swift` (pure) | Aravind; Vignesh | IN REVIEW | branch `m0/editor-polish`; 7 `CommentTogglerTests` | Join fix from Vignesh (80103ba) also here |
| WRITE-12 | Format > Promote Heading (Ctrl+Cmd+Left) and Demote Heading (Ctrl+Cmd+Right): every heading line in the selection moves one level (1 to 6); other lines, code and front matter are not touched. `HeadingShifter.swift` (pure) | Aravind; Vignesh | IN REVIEW | branch `m0/editor-polish`; 5 `HeadingShifterTests` | |
WRITE-12 fix (Vignesh 325a468, blocking): HeadingShifter finds code and front matter in one pass (`AutomaticTextGuard.blockGuardedLineStarts`), not one guard scan per line; a 30,000-heading test covers it. Follow-ups from Vignesh on WRITE-11 and WRITE-12 (non-blocking): WRITE-F5 Toggle Comment checks the fence guard on the first line only (a fence that opens inside the selection is not seen); WRITE-F6 trailing blanks (a hard break of two spaces) are dropped when a line is commented; WRITE-F7 `-->` inside a multi-line comment is not seen.
WRITE-F5 and WRITE-F6 done (Toggle Comment: any line of the selection in code or front matter blocks it; trailing blanks stay after the comment). WRITE-F7 (`-->` inside a multi-line comment) stays open.
| WRITE-13 | Insert > Convert Selection to Table: selected tab or comma separated lines (spreadsheet paste, CSV) become an aligned pipe table; quoted cells, pipes escaped, blank lines skipped, not in code or front matter. `TableConverter.swift` (pure, reuses `TableFormatter`) | Aravind; Vignesh | IN REVIEW | branch `m0/editor-more` (from `m0/editor-polish`); 7 `TableConverterTests` | |
| WRITE-14 | Insert > Table Row Below (Opt+Cmd+Return): an empty row with the table's number of cells under the caret's row (under the delimiter row from the header); caret in its first cell; Align Table tidies the widths. In `TableFormatter.swift` | Aravind; Vignesh | IN REVIEW | branch `m0/editor-more`; 4 more `TableFormatterTests` | Convert to Table follow-up (blanks after a closing quote) done in 783379b |
| PIN-F3 | Keyboard way to remove a missing pin in Open Quickly (the Remove Pin button is mouse and VoiceOver only) | Karthik; Nila | READY | Vignesh, later |
| PIN-F3 | Keyboard way to remove a missing pin in Open Quickly: Command-Delete on the chosen missing row; arrow keys also reach missing rows; Return on a missing row opens nothing | Karthik; Vignesh | IN REVIEW | branch `m0/karthik-pins-f3` (stacked on PR 148); Mac run needed (SwiftUI) |
| PREVIEW-11 | Bare web addresses (`https://...`, `www....`) become links in the preview and the HTML export, as on GitHub. Display only; code spans, existing links, link addresses, autolinks, mid-word text and `\` escapes stay as typed; trailing `.`, `,` and an unbalanced `)` are not part of the address. Files: `AutolinkLiterals.swift` (Linux tested), one line each in `MarkdownPreviewInline.swift` and `PreviewHTMLExporter.swift` | Aravind; Vignesh | IN REVIEW | branch `m0/visual-4`; `AutolinkLiteralsTests` (4 tests, Linux) | Only http and https; no bare email addresses yet. Mac look not checked |
| PREVIEW-11-F1 | Vignesh: autolink pass limited to 20,000 characters; brackets counted once; `www.` addresses use the `<https://...>` form so no mark in the address can open a link; trailing `]` is cut when no `[` | Aravind | DONE (branch `m0/visual-4`) |

## Update — AI edits, AI policy and link updates on rename (Karthik, 2026-12-27 and 2026-12-28)

| ID | What | Owner | Status | Notes |
|---|---|---|---|---|
| NEXT-01 | AI edit proposals (`AIEdits`): strict JSON, the find text must occur once, no overlap, no hidden or bidi characters, no cut inside a character; applied as one editor step | Karthik; Vignesh, Yazhini | DONE | PR 158, merged 847e321; Linux tests in EditProposalTests |
| NEXT-02 | AI routing and tool permissions (`AIPolicy`): a send ticket bound to provider, endpoint, scope, size and turn; local never falls back to remote; tool grants, one-use approvals, sensitive folders; 33 tests | Karthik; Yazhini | DONE | PR 158 |
| LINKS-REWRITE | Link rewrite engine (FILEOPS-LINKS-002): plan, apply, undo; code, front matter and escapes left alone; caps on moves, edits and bytes; 29 tests | Karthik; Vignesh | DONE | PR 158 |
| LINKS-WRITE | Safe writer for link updates: backups outside the workspace, one atomic step, rollback, crash recovery, case-only rename, one undo; 28 tests | Karthik; Yazhini, Vignesh | DONE | PR 158; Mac run needed fixes in tests only (realpath of the temp folder, CPU-time limits, case-blind order) |
| LINKS-UPDATE | `LinkUpdateSession`: prepare, preview, commit, undo; names every folder and file that was not checked; size and total limits before reading; folder move busy check; 12 tests | Karthik; Vignesh, Yazhini | DONE | PR 171, PR 173 |
| FILEOPS-LINKS-002 | Owner decision: ask first, preview, then update links; one undo | Karthik | DONE | PR 164 |
| SHIP-12-F10 | Undo identity (device and inode) | Karthik | DONE | PR 152 |
| LINKS-UI | The preview sheet and the rename and move flow that uses `LinkUpdateSession` | Nila, then Aravind | CONTRACT DONE; build READY | Contract: UXC-FILEOPS-01 section 8 (L01 to L21, branch `m0/ux-links-ui`). Aravind builds from it |
| LINKS-UI-F1 | For the wiring: a folder move must treat any open file inside as busy, also files that were not read; undo must ask about open files inside a moved item | Aravind | READY | Vignesh and Yazhini notes on PR 173 |
| LINKS-UI-F2 | Core: `LinkUpdateSession.commit` must treat open files inside a moved folder as busy, also files it did not read (L14). Aravind passes them in until this lands | Karthik | READY | Vignesh on PR 184 |
| LINKS-UI-F3 | Contract follow-ups (Vignesh, PR 184): no-change sheet buttons Continue and Cancel (L02, L06); how the Trash link count is made (L01, L04); prepare errors `documentChanged` and `cancelled`, reason text for `notRead` (L13); Undo stack, lifetime and one-receipt rule (L17) | Nila | READY | Small; may go with Aravind's build PR |
| TABS-0 | Native window tabs contract `ux/contracts/UXC-TABS-01-WINDOW-TABS.md` (T, C, F, R, A items; TABS-WINDOW-001) | Nila | PR open (branch `m0/ux-tabs`) | Then TABS-1: Karthik model, Aravind windows; runs alone (WorkspaceModel.swift, WorkspaceView.swift) |
| LINKS-F10 | Writer: atomic swap rename, backup retention, other deferred review points | Karthik | LATER | |
| TEST-TIME-1 | Wall-time limits in tests fail on a loaded runner: the big-document tests now count thread CPU time (same limits) | Karthik | DONE | PR 158; other timing tests (ParseServiceTests) were fixed in PRs 156 and 160 |

## Update — backlog refill (Kaviya, 2026-12-29)

New items in `implementation/BACKLOG_REFILL_2026-12-29.md` (PROPOSED, 10 tasks, split by thread so files do not overlap). UI: FINDWS-2, FINDWS-3, QOPEN-2. Visual: MMD-1, MMD-2, PREVIEW-12, PREVIEW-7-F4. Workspace: GIT-1, DOC-STATE-1, STATUS-ENC. Six owner questions (tabs, Mermaid drawing, SVG safety, Git commit, Replace in Workspace, first AI provider) are in section 3 of that file.

## Update — workspace and documents work of 2026-12-29 and 2026-12-30 (Karthik)

| ID | What | Owner | Status | Notes |
|---|---|---|---|---|
| NEXT-3-PR183 | Git ceiling at the home folder (GIT-F2); autosave check cancelled by a newer one (REL-1226-F4c); Cmd+S that joins a running save does not put a deleted file back (REL-1226-F4b) | Karthik; Vignesh, Yazhini | DONE | PR 183, merged 3025e0d. The Mac run found two bugs in my new test (not product code); both fixed in the PR |
| REL-1226-F4a | Closing while saving | Karthik | DONE, no code | Covered by the existing close-while-saving test in `AutosaveTests` |
| GIT-1 | Git Changes: choose a file and see what changed, read only (`UnifiedDiff` reader with limits, `GitDiff`, diff pane); shared safety checks of `GitStatus` moved into `prepare` | Karthik; Yazhini, Vignesh | DONE | PR 188, merged ca785ea |
| STATUS-ENC | Status bar shows encoding and line ending ("UTF-8, LF", "UTF-8 with BOM, CRLF", "Read only: not UTF-8") | Karthik; Vignesh | DONE | PR 188 |
| MMD-1 | Mermaid flowchart model, parser (limits, no regex) and writer; unknown lines kept; unchanged block written back byte for byte | Karthik; Vignesh, Yazhini | DONE | PR 188 |
| MMD-2 | Typed edits on the flowchart model (add node, rename, text, shape, connect, label edge, delete, direction), exact undo, name clash refused | Karthik; Vignesh | DONE | PR 188 (review fixed delete, reserved ids in any case) |
| PREVIEW-1-F5 | Preview pictures opened once and checked on the open handle (no link followed, inside folder, size limit) | Karthik; Yazhini | DONE | PR 188 (Mac run found a /private/var spelling bug in the loader; fixed with C realpath) |
| LINKS-F8 | A heading title of several lines over `===` or `---` is one anchor | Karthik | DONE | PR 188. Remaining of LINKS-F8: move the FR-WS-008 comment; replace the 100 ms wait before the caret moves |
| TABS-1 (model) | Pure tab model `TabSet`: open once per file, order, selected tab, neighbour on close, rename follow, tab keys, titles of equal names, restore list | Karthik | DONE | Branch `m0/karthik-tabs1`; the window part is the UI thread's PR 187 |
| DOC-STATE-1 | Reopen a file where you were. Store `DocumentViewStateStore` (app storage, cap 500, changed file starts at top, clamp) is DONE on `m0/karthik-docstate`; the hook in `WorkspaceModel.swift` is READY after PR 187 merges | Karthik; Yazhini | STORE DONE, WIRING READY | |
| TERM-HERE-F2 | Open Terminal Here: open the folder with O_DIRECTORY and O_NOFOLLOW and `fchdir` in the child (C code) | Opus thread | READY FOR OPUS | Plan in `/mnt/project-files/karthik/TERM-HERE-F2-ready-note.md` |
| GIT-1-F1 | `loadDiff` uses `Task.detached`, which does not stop an old git run; fix the comment and show a loading state | Karthik | READY | Vignesh on PR 188, non-blocking |
| GIT-1-F2 | `git diff HEAD` fails in a repository with no commits; a diff over 16 MB gives no partial view | Karthik | READY | Vignesh on PR 188 |
| GIT-1-F3 | The single `read()` of an untracked file can be short and is then not marked as cut | Karthik | READY | Vignesh on PR 188 |
| MMD-F1 | A quote in a node label becomes `#quot;` when read again; `setDirection` writes `flowchart` for a file that began with `graph` | Karthik | READY | Vignesh on PR 188 |
| PREVIEW-1-F6 | `readRegularFile` compares the folder prefix case-sensitively (case-insensitive disks) | Karthik | READY | Vignesh on PR 188 |

## Update — backlog refill (Kaviya, 2026-12-30)

The refill of 2026-12-29 is done or in open PRs. New file `implementation/BACKLOG_REFILL_2026-12-30.md` (PROPOSED): 9 build items and 3 contracts, split by thread. UI: GITMARK-1, ZOOM-1, GIT-GUTTER-2. Visual: DIAG-LAYOUT-1, DIAG-EDITOR-1, PREVIEW-7-F4. Workspace: AI-1, WSINDEX-1, GIT-GUTTER-1. Nila contracts: AI-0, TERM-2, SVG-0. Four owner questions (local AI engine, pictures in HTML export, Git history, SVG editing or a second Mermaid type) are in section 4 of that file.


## Update — Karthik, 2026-12-30 evening (status of my PRs and new follow-ups)

Merged into the release branch today: PR 183 (GIT-F2, REL-1226-F4b, F4c), PR 188, PR 190, PR 191 (GIT-1-F1, F2, F3, MMD-F1, PREVIEW-1-F6, LINKS-UI-F2) and PR 194 (DOC-STATE-1). Open and waiting for the Mac run: PR 201 (REL-1226-F1), 203 (AI-1), 206 (small follow-ups and flowchart edit engine), 207 (GIT-GUTTER-1), 208 (WSINDEX-1). These rows replace the READY rows of the same IDs above where they say DONE.

| ID | What | Owner | Status | Source / note |
|---|---|---|---|---|
| GIT-1-F1, GIT-1-F2 (no commit), GIT-1-F3, MMD-F1, PREVIEW-1-F6, LINKS-UI-F2 | See the READY rows above | Karthik | DONE | PR 191. GIT-1-F2 part "diff over 16 MB gives no partial view" stays open |
| REL-1226-F4b, REL-1226-F4c, GIT-F2 | See the READY rows above | Karthik | DONE | PR 183 |
| DOC-STATE-1 | A file opens where you left it (caret and scroll), kept in app storage | Karthik; Vignesh | DONE | PR 194 |
| WSINDEX-1 | Per-file link cache in app storage for Check Links and Linked From (7+3 Linux tests, 3 Mac tests) | Karthik; Yazhini, Vignesh | IN REVIEW | PR 208 |
| WSINDEX-F1 | Privacy note: the cache holds link targets, heading anchors and the workspace path; call `WorkspaceIndexStore.delete(root:)` when a workspace is forgotten; keep the 64 MiB cap or lower it | Karthik | READY | Yazhini on PR 208, non-blocking |
| WSINDEX-F2 | Find in Workspace has no text index; decide if one is wanted | Kaviya | LATER | PR 208 notes |
| MMD-F2 | Label text that itself holds `#quot;` is read back as a quote | Karthik; Vignesh | IN REVIEW | PR 206 (Vignesh on PR 191) |
| GIT-1-F4 | In a repository without a commit, unstaged edits of a staged file are not shown (only the staged state is compared with nothing) | Karthik | READY | Vignesh on PR 191, non-blocking |
| DOC-STATE-1-F1 | Closing a window without quitting keeps the place of its file (one line in `windowWillClose`) | Karthik; Vignesh | IN REVIEW | PR 206 (Vignesh on PR 194) |
| DOC-STATE-1-F2 | If two selects happen before the editor refreshes, the place of the old file could be saved under the new file (small harm: hint only) | Karthik | READY | Vignesh on PR 194, non-blocking |
| DOC-STATE-1-F3 | A caret inside an emoji moves to its start when a place is shown (`clamped(to:)`, Linux test) | Karthik; Vignesh | IN REVIEW | PR 206 |
| DIAG-N05, DIAG-N06, DIAG-N09 | Flowchart edit engine: edge style edit, fresh node ids (A, B, C …), duplicate nodes with their inner edges; each with exact undo (no screen yet) | Karthik; Vignesh | IN REVIEW | PR 206. `styleEdge` with the same style returns changedNothing: on `m0/karthik-mmd4`, after PR 206 |
| REL-1226-F1 | Quit with a hanging save asks after a time limit (UXC-QUIT-01): logic `QuitWait` (14 Linux tests), wiring in `IYALApp.swift`, 5 Mac tests | Karthik; Vignesh, Yazhini | IN REVIEW | PR 201 (build fix pushed, waiting for the Mac run) |
| REL-1226-F1-F1 | Leftover temporary files of a save that was dropped by Quit Anyway are cleaned on the next launch, in app storage rules, never in the workspace (UXC-QUIT-01 D03). Needed before release | Karthik; Yazhini | READY | PR 201 notes; coordinator |
| QUIT-F2 | The quit sheet is closed and shown again when alert 1 becomes alert 2 (AppKit cannot change buttons in place); check the look on the Mac | Aravind; Nila | READY | PR 201 notes |
| AI-1 | Local model request path (engine only): `LocalModelRunner`, `FakeAIProvider`, local only, bounded output | Karthik; Yazhini, Vignesh | IN REVIEW | PR 203 |
| AI-1-F1..F4 | Output limit clamped to 1 MiB; total and idle time limits; piece size checked before it is copied; fixed error texts (no raw model text shown) | Karthik | DONE on `m0/karthik-ai1-f` | PR after PR 203 merges |
| AI-1-F5 | Setup screen warning for a loopback address: a program there can itself forward to the internet (AI-2) | Aravind; Nila | LATER | Yazhini on PR 203 |
| GIT-GUTTER-1 | Line change map against Git HEAD, kept in step while typing (`LineChangeMap`), `GitDiff.lineChanges`; 13 Linux tests with a real git repository | Karthik; Yazhini, Vignesh | IN REVIEW | PR 207. GIT-GUTTER-2 (UI) uses it: throttle, off the main thread |


| REFILL-UI-2 | 7 more UI items (OUTLINE-F2, TAMIL-FOLD-1, MENU-AUDIT-1, SIDEBAR-NAV-1, A11Y-1, QUICKOPEN-KEY-1, TAMIL-EDIT-1) in `implementation/BACKLOG_REFILL_2026-12-30-UI.md`; owner questions Q1 to Q3 there | Kaviya; Vignesh | IN REVIEW | branch `m0/kaviya-ui-refill` | Docs only; no requirement or acceptance change |
## Update — AI-0 assistant panel contract (Nila, 2026-12-30)

| ID | What | Owner | Status | Notes |
|---|---|---|---|---|
| AI-0 | `ux/contracts/UXC-AI-01-ASSISTANT-PANEL.md`: right-side Assistant panel, scope picker, "On this Mac · local model" label, what is sent, review sheet (apply, select some, reject, one undo step), error and busy states, keyboard, accessibility, Tamil. Terminal stays separate | Nila; one reviewer | IN REVIEW (docs only) | Unblocks AI-2 (Aravind-ui). Q-keep answered 2026-12-31: SAVE on this Mac (AI-CHAT-SAVE-001; contract AI-P09, AI-P11). Technical gap for Karthik: engine has no plain text answer type yet (Q-engine) |

## Update — Backlog refill, round six (Kaviya, 2026-12-31)

Full table with files and tests: `implementation/BACKLOG_REFILL_6.md` (PROPOSED). All items are inside approved requirements; none needs an owner card. New files only; menu wiring is a follow-up after the open PRs merge.

| ID | Item | Owner; review | Status |
|---|---|---|---|
| R6-01 | Sort Lines | Aravind; Vignesh | READY |
| R6-02 | Remove duplicate lines, trim trailing spaces | Aravind; Vignesh | READY |
| R6-03 | Convert Quotes (opt-in) | Aravind; Vignesh | READY |
| R6-04 | Hard Wrap and Unwrap paragraphs | Aravind; Vignesh | READY |
| R6-05 | Move line or list item up and down | Aravind; Vignesh | READY |
| R6-06 | Expand and Shrink Selection | Aravind; Vignesh | READY |
| R6-07 | Table: sort, add or delete row and column | Aravind; Vignesh | READY |
| R6-08 | Images with no alt text list | Aravind; Vignesh | READY |
| R6-09 | Open tasks across the workspace | Karthik; Vignesh | READY |
| R6-10 | Heading checker (duplicates, level jumps) | Karthik; Vignesh | READY |
| R6-11 | Front matter reader (read only) | Karthik; Vignesh | READY |
| R6-12 | Tag index (after R6-11) | Karthik; Vignesh | READY |
| R6-13 | Find and Replace planner for the open file | Karthik; Vignesh | READY |
| R6-14 | Word goal for a document | Aravind; Vignesh | READY |
| R6-15 | Export as plain text | Aravind; Vignesh | READY |
| R6-16 | Mermaid sequence and pie readers | Karthik; Vignesh | READY |
| R6-17 | SVG shapes list (after R3-VIS-5) | Aravind; Vignesh | READY |

Start first: R6-09, R6-01, R6-15. Then R6-11 (R6-12 waits for it), R6-10, R6-04, R6-07.

## Update — Backlog refill, round seven (Kaviya, 2026-12-31)

Full table with files and tests: `implementation/BACKLOG_REFILL_7.md` (PROPOSED). All items are inside approved requirements; none needs an owner card. New files only; menu wiring is a follow-up after the open PRs merge.

| ID | Item | Owner; review | Status |
|---|---|---|---|
| R7-01 | Convert list type and renumber | Aravind; Vignesh | READY |
| R7-02 | Links: inline to reference style and back | Aravind; Vignesh | READY |
| R7-03 | Copy table as CSV or TSV | Aravind; Vignesh | READY |
| R7-04 | Tidy Document (preview, applies only on choice) | Aravind; Vignesh | READY |
| R7-05 | Reading time and counts | Aravind; Vignesh | READY |
| R7-06 | Paste rich text as Markdown | Aravind; Vignesh, Yazhini (untrusted HTML) | READY |
| R7-07 | Footnote checker | Karthik; Vignesh | READY |
| R7-08 | Link statistics | Karthik; Vignesh | READY |
| R7-09 | Recent menu titles that tell files apart | Karthik; Vignesh | READY |
| R7-10 | Window frame restore (safe on missing screens) | Karthik; Vignesh | READY |
| R7-11 | Folder as one document (plan) | Karthik; Vignesh | READY |
| R7-12 | Folder facts | Karthik; Vignesh | READY |
| R7-13 | Mermaid diagram type detector | Karthik; Vignesh | READY |
| R7-14 | Mermaid state diagram reader | Karthik; Vignesh | READY |
| R7-15 | Mermaid mind map reader | Karthik; Vignesh | READY |
| R7-16 | Mermaid ER diagram reader | Karthik; Vignesh | READY |

Start first: R7-13, R7-07, R7-01. Then R7-14, R7-06, R7-09, R7-10. The round six PR also adds a section at the end of this file; keep both on merge.

## EXPORT-2 (2026-12-31)

| ID | Item | Owner; reviewer | State | Branch | Evidence |
|---|---|---|---|---|---|
| EXPORT-2 | HTML export writes local pictures into the page as data (decision EXPORT-IMG-001, owner 2026-12-31; the decision text is in PR 297). Types: png, jpeg, gif, webp, svg (svg only after SvgSanitizer). Limits proposed here: 2 MB per picture, 8 MB in all, 50 pictures; over a limit the picture stays as its alt text and the page says so once. No web, data or file source is read. The page rule gets `img-src data:` only when a picture is in the page. FR-EXP-003, AC-DOC-003, AC-DOC-004, SVG-ALLOW-001 | Karthik; Yazhini | IN REVIEW | `m0/export-pictures` into `release/2026-12-31` | `HTMLPictureEmbedderTests` 12 of 12 and the existing `PreviewHTMLExporterTests` 12 of 12 pass on Linux. The Mac glue (`PreviewHTMLExport+Mac.swift`) compiles first on the Mac CI. Owner: confirm the limits |

## Update — owner answers recorded (Kaviya, 2026-12-31)

AI-CHAT-SAVE-001, SEARCH-ZW-001 and ALIGN-SYLLABLE-001 are ACCEPTED (see `project/DECISION_LOG.md`). New backlog item AI-HIST-1 (Karthik; Yazhini and Vignesh review, because it stores user text): local store for the saved AI chat in OS application storage (never in a workspace), a Clear AI History action, no secrets saved, size cap and file protection. Depends on AI-2 panel. TAMIL-FOLD-1 and TAMIL-EDIT-1 (Align Table) are unblocked.
Also ACCEPTED 2026-12-31: AI-ENGINE-001 (Apple on-device model first; AI-1b and AI-2 unblocked), EXPORT-IMG-001 (EXPORT-2 READY, Yazhini reviews), GIT-NOHISTORY-001 (no Git history items), NEXT-SVG-001 (SVG-0 contract is first in the backlog).
## TAMIL-FOLD-1 (2026-12-31)

| ID | Item | Owner; reviewer | State | Branch | Evidence |
|---|---|---|---|---|---|
| TAMIL-FOLD-1 | Search ignores the invisible joiners ZWJ/ZWNJ and treats the two spellings of a Tamil syllable as equal (owner answer to Q1). New `TextFold.swift` (`fold`, and `foldedWithMap` to map a hit back to the original text); `QuickOpenMatcher.fold` now calls it. FR-WS-007, FR-DOC-006, AC-IO-001, AC-WORK-017, AC-DOC-011 | Karthik; Vignesh | IN REVIEW | `m0/search-tamil-joiners` into `release/2026-12-31` | `TextFoldTests` 12 of 12 pass on Linux (Swift 6.1.2). Mac CI is the first compile of the app target |
| TAMIL-FOLD-1-F1 | Find in Workspace uses `TextFold` (one-time edit of `WorkspaceSearch.swift` approved by Arul); hits map back to the original text. The outline filter is still open (OUTLINE-F2 owner) | Karthik; Vignesh | IN REVIEW | `m0/search-tamil-fold-f1` stacked on `m0/search-tamil-joiners` | `WorkspaceSearchFoldTests` 9 of 9 pass on Linux |
## TAMIL-EDIT-1 (2026-12-31)

| ID | Item | Owner; reviewer | State | Branch | Evidence |
|---|---|---|---|---|---|
| TAMIL-EDIT-1 | Tamil editing tests: Align Table pads by characters on screen (owner answer Q2, grapheme clusters), list Return, indent, Toggle Comment round trip and Convert to Table keep Tamil text whole, 5,000-row table in budget. FR-DOC-001, FR-DOC-002, AC-DOC-003, AC-DOC-008, AC-DOC-009. The new tests found no bug: the existing code already counts characters, so no production code changed | Karthik; Vignesh | IN REVIEW | `m0/tamil-edit-tests` into `release/2026-12-31` | `TamilEditingTests` 12 of 12 pass on Linux (Swift 6.1.2) |
