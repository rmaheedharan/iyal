# Session Handoff

**Last updated:** 2026-12-06
**Session:** cloud session 3 (M0 Wave 1). Arul led; the seven named teammates ran as background agents in this session. None runs after it ends.
**Milestone:** M0. D-01: stop again at the M0→M1 boundary. M0 is not finished.

## Branches on GitHub (`main` untouched; no pull request opened)

| Branch | Head | Content |
|---|---|---|
| `m0/quality-gate` | 028d977 | Gate with all G-2…G-11, B2–B5, R2, R4, R7, NEW-1/2, R2-1…R2-8 fixes and S-WF-016; `.githooks/pre-push`, `pre-merge-commit`; `.github/CODEOWNERS`; `spec/decisions.toml`; 215 gate tests |
| `m0/readiness-audit` | see `git log` | Docs, board, decision log, this handoff, M0-09F contract, M0-17 plan, M0-24, M0-25 |
| `spike/md-01` | d5db3ee | SPK-MD N-3 fix, N-2 note, SPK-MD-03/04, MD-R1…R3 fixes, ADR7-C1…C9 condition list |
| `spike/tool-01` | 38f5c05 | unchanged (repeat run done via rerun) |
| `m0/ux-specs` | 0b5ab40 | unchanged |

Local-only branches `m0/gate-static-fixes` and `m0/gate-negative-tests` are fully contained in `m0/quality-gate` and need not be pushed.

## Completed, with evidence

1. **Environment.** Setup script failed (`apt-get install` without `apt-get update`, exit 100). Fixed in the `iyal` environment (ENV-003); unproven until a fresh session.
2. **Gate fixes (M0-09).** Contract: `implementation/audit/M0-09F-GATE-FIX-PLAN.md` (+ round-1 and round-2 amendments). Evidence on 4bb26d7/028d977: `./scripts/quality-gate commit` → `ALLOW_LOCAL_DEFERRED (exit 0); blocking 0, known gaps 134, deferred 2`; `push` → ALLOW; Linux `pr` → BLOCK exit 16 by design (V-GATE-008). Each commit went through the hook (except merge ab2c71e, see PROC-INC-001).
3. **Gate tests (M0-09T, Iniya).** 215 tests OK, 0 skipped, ~90 s. 55 fail on 7069514 and the NEW-1/NEW-2 tests fail on 20fe1e4, as expected. Every test entry lists its `cases`; a completeness test keeps them in step.
4. **Reviews — gate APPROVED WITH NON-BLOCKING NOTES.** Vignesh round 3 at 4bb26d7: G-2…G-11 and R2-1…R2-8 FIXED (R2-6 accepted residual; G-8 server side open). Yazhini final at 4318b57: 103/103 harness cases OK; her one pre-M0-17 note is implemented as S-WF-016 (028d977). Decision GATE-REVIEW-002.
5. **SPK-TOOL-01 repeat** passed with identical results (TOOL-002).
6. **SPK-MD-03/04** (Karthik): after Vignesh's MD-R1…R3 fixes, 18 tests passed, 1 known issue (existing); 237 intents applied, inverse 237/237, real git diff 237/237; 1 MB edit p50 5 ms (Linux). Vignesh agrees ADR-007 accepted-with-conditions (ADR-007-REC).
7. **M0-17 plan + C18 countersign with conditions** (Aravind). **M0-24 AC priorities** (Kaviya). **N-1 UX and product views** (Nila, Kaviya).

## Owner decisions (answered at session end, 2026-12-06)

All answered with the question-with-choices method (DEC-METHOD-001); all chose the team's recommendation. Recorded in `project/DECISION_LOG.md`: AC-PRI-001 (approve all 100 priorities), N1-SAVE (Cancel is default), CODEOWNERS-001 (approved with fixtures narrowing), GATE-OD-001 (gate check for pbxproj/xcscheme), ADR-007 (accepted with conditions C1…C9), DR-K8 (parser decided after an audit), hardened runtime ON with ad-hoc signing.

**Rule for every session:** ask owner-reserved decisions as a question with choices, recommended choice first (DEC-METHOD-001).

## Session 4 status (2026-12-07 → 2026-12-08, in progress — update at close)

Owner rules: AUTO-RUN-001, NEW-SESSION-001. Owner decisions this session: SWF-RW-001, APPROVERS-001, REQGAP-001..005, AC-NEW-001/002, XC-EXC-001, C18-QUIT-001/002/003, DR-K8-PARSER-001/002/003 (parser ACCEPTED with M1 conditions), PKG-APPR-001, CODEOWNERS-002/003/004, PARSER-MEM-001/002, M0-10-P1 (done), XC-ALLOW-001 (allow-list of Xcode setting names). Team: M0-17-Q1B, ADR7-C5-ORACLE.

Branches:
- `m0/quality-gate` 2f02b22: gate ALLOW_LOCAL_DEFERRED, known gaps 24.
- `m0/gate-od-001` 03d385d (round 12, 825 tests OK, gate ALLOW). Rounds 4–12 reviews in `implementation/audit/M0-09-GATE-OD-001-R*-REVIEW-*.md`; private parts in iyal-security `m0/security-notes`. Round 11: Iniya ACCEPT; Vignesh R11-1 and Yazhini R11-2 fixed in round 12. NEXT: round-12 checks by Iniya, Vignesh, Yazhini; when all three approve, merge `m0/readiness-audit` (decision-log rows) then `m0/gate-od-001` into `m0/quality-gate` (no file overlap), then Karthik adds DR-K8-PARSER-003 to `spec/decisions.toml`.
- `spike/md-01` dd3efc3: parser spike final; DR-K8-PARSER-003 ACCEPTED; M1 conditions 1–5 in `Spikes/SPK-MD/PARSER-AUDIT.md`.
- `m0/xcode-ci-f` fe0fec4 / `m0/xcode-project` e91208b: macOS build/test/TSan green.
- Private notes: `rmaheedharan/iyal-security` `m0/security-notes`.

Gate later-round scope (recorded in `implementation/audit/GATE-OD-001-XCODE-CHECK.md`): scheme fields (BuildableName, BlueprintName, CommandLineArgument, customLLDBInitFile), productReference, configuration names, target kind in the link digest (owner decides when; invalidates link approvals), LF/CR in non-listed settings, leading `_` in names, invisible characters, PRODUCT_NAME set to a reference whose value is an option word. Runner questions are listed there for Aravind's `xcodebuild -dry-run` job on the GitHub-hosted macOS runner.

Owner question for M1 (not yet asked): bare `@rpath` in DYLIB_INSTALL_NAME_BASE for framework targets. Both reviewers recommend allowing exactly `@rpath` there only, still S-XC-001 on change.

## Not finished (next session, in order)

1. Iniya: add tests for S-WF-016 (local action outside `.github/actions/`; `..` escape; reusable workflow under `.github/workflows/` is currently also flagged — decide whether to allow it). Karthik: add Mac correctness to ADR7-C5.
2. Kaviya + Iniya: apply AC-PRI-001 to `spec/acceptance.toml` (with approval entries) and shrink `spec/baseline.toml`. Karthik: parser audit (DR-K8); gate check for pbxproj/xcscheme (GATE-OD-001).
3. **M0-17 (Aravind):** hardened runtime ON, ad-hoc signed; Xcode project + `.github/workflows/quality.yml` from the plan; gate job on `macos-26` (M0-17-Q1); `fetch-depth: 0`; a read-only CI check that "Require review from Code Owners" is ON (G-8 server side).
4. **M0-10:** owner sets the ruleset; CODEOWNERS on `main` first; required checks `quality-gate`, `macos-build-and-test`.
5. Karthik: answer Aravind's C18 objections O-1 (timeouts) and O-4 (UI types in the isolation table); INV-5 label table; structural intents.
6. Iniya: Swift known-issue test (cold `swift test` ~26 s, needs a budget decision); DECISION_LOG row rule test.
7. SEC-CTRL-002 user-level agent-control files; D-04 agent controls PR; M0-18 fixtures; SPK-AI-01; SPK-SVG-01.

## Notes

- **Private notes:** Yazhini's M0-09 private notes, repro harness, workflow probes, run logs and the CODEOWNERS proposal are pushed to `rmaheedharan/iyal-security`, branch `m0/security-notes`, commit 28af3d6, folder `m0/M0-09/` (DOC-SEC-001). No real secrets are stored there.
- Reviewer harnesses (scratchpad, may be cleared): `yz-gate-repro/repro.py`, `wfprobe/p.py`, `vg-rereview/run_all.sh`.
- `project/MAC_RUNNER_QUEUE.md`: no new entries; GitHub-hosted runners covered all Mac work.
- Incidents: PROC-INC-001 in the decision log.
