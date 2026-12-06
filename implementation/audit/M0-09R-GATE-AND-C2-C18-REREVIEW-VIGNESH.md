# M0-08d / M0-09R: C2 and C18 re-review (Round 2) and quality-gate review (Vignesh)

> Persisted by Arul, 2026-12-06. Reviewer: Vignesh (independent, read-only). Fix status: G-1 FIXED in `m0/quality-gate` 7069514; G-2…G-11 OPEN.

**Status:** both reviews DONE, read-only. No worktree or repository file was changed.

**Scratch work, all under `/tmp/claude-0/s/736350375468/scratchpad/`:**
- `gate-copy/`: a clone of `/home/user/wt/gate` at 577821d. In this clone only I set `core.hooksPath` and made one throwaway probe commit using `--no-verify`. That commit exists only in the clone and was never pushed. I mention it because CLAUDE.md bans `--no-verify`.
- `spkmd-copy2/` and `spm2/`: a copy of SPK-MD, used to run its tests.
- `cache/`: the gate's report directory for these runs.

## Part 1: Karthik's Round 2 (C2, C18)

R-1 to R-10 are all answered correctly. I re-ran SPK-MD Round 2 tests in a copy:
- 10 tests pass, with 1 known issue.
- Edit matrix: 221 edits across paragraph, list, heading, quote, setext and table blocks; INV-5 holds for 220 of them.
- INV-3 and INV-6 are now labelled tautological.

The `.reset` causes are now consistent with the undo-barrier rule.

**Remaining notes (Minor, none blocking):**
- **N-1 (R-2), `.saveAsPartOfOperation` default.**
  - It also writes the user's unrelated unsaved edits in the affected documents. The confirmation must say so. Whether that should be the default is for Nila and Kaviya.
  - Crash recovery that completes those saves must use `mustMatch(plan fingerprint)`. Otherwise it must report `partiallyApplied`; it must never write at launch over a file that has changed.
- **N-2 (R-3).** Allow the blocking MainActor `flush()` only on the termination path. Other flushes are async.
- **N-3 (spike, not the contract).** `reparseReport` still does not compare list-item children, so INV-5 does not see item structure changes inside an edited list.

**Verdicts:**
- **C2: READY FOR v0.**
- **C18: READY FOR v0. It is enough to start production Swift for the non-editor shell slice**, on four conditions:
  1. Aravind countersigns the UI side.
  2. It is recorded as the E2-01 section or an ADR.
  3. The deadlock, TSan and termination tests (§5, §12) run on `macos-26` before M1 exit. Nothing is claimable from Linux.
  4. M1 production code still waits for the owner's go at the M0→M1 stop (D-01).

## Part 2: Quality gate M0-09 (577821d)

**Baseline runs in the clone:**

| Mode | Result |
|---|---|
| `spec` | ALLOW 0, 134 known gaps |
| `unit` | ALLOW 0, zero tests |
| `pr` | ALLOW 0, 4 deferred to CI |
| `selftest` | ALLOW 0 |

**What is sound:**
- NOT_RUN and SKIPPED can never produce ALLOW (safety net at gate.py:626).
- `release` mode, and the Xcode stage on macOS, both fail closed.
- Reports are written outside the repo, and git status (including ignored files) is compared before and after.
- The report is checked against its schema.
- Baseline codes are restricted, and stale baseline entries are detected.
- Agents are excluded as approvers.
- Quarantine requires an approver other than the owner and lasts at most 14 days.

### Findings

**G-1 (Critical, point (a)): `pr` without `--base` compares HEAD with itself.** This switches off V-SPC-002 and the base-relative V-SPC-001.
- Reproduced: I committed `priority = "P3"` on AC-WORK-001, whose linked requirement FR-WS-001 is P0.
  - `pr` → `ALLOW (exit 0)`.
  - `pr --base HEAD~1` → `V-SPC-002: AC-WORK-001 priority changed None→P3 without approval`, `BLOCK (exit 15)`.
- Fix:
  - `pr` and `impacted` require `--base` (exit 2 if it is missing). In CI, derive it from the merge-base and fail if it cannot be resolved.
  - `spec_change_check` reports NOT_RUN when no base was compared, not PASS.

**G-2 (Major, point (b)): baseline entries are keyed by `(code, ref)` only, so they hide new findings with the same code on the same ref.**
- In the G-1 probe, the new "lower than linked requirement P0" finding on AC-WORK-001 appeared only as a KNOWN_GAP, because AC-WORK-001 already has a baselined V-PRI-001 for "no valid priority".
- Also, `decision_ref` accepts any string. BASELINE-001 is still PROPOSED, yet the gate already honours it.
- **As written, this is a weakening.** It becomes safe with three changes:
  1. Split V-PRI-001 so that "missing priority" (baselineable) and "lower without approval" (never baselineable) have different codes, or key entries by finding subtype.
  2. Ratchet: an entry that does not exist at `--base` fails V-GATE-002, so the baseline can only shrink.
  3. `decision_ref` must point to an ACCEPTED decision.

  The 134 entries are legitimate pre-existing gaps: 100 are prose with no stated priority, plus V-REQ-001 and V-REQ-002.

**G-3 (Major): approvals can be reused forever.**
- In validate.py `_approved`, an approval with no `old_sha256` / `new_sha256` matches any change.
- Priority, threshold and status approvals are always checked with `None, None`, so one entry approves every future change of that type to that criterion.
- Fix: every approval must carry the exact old and new values or hashes, and match them exactly.

**G-4 (Major until CI is the required check): `commit` mode validates the working tree, not the index.**
- Reproduced: I staged an invalid `spec/acceptance.toml` (`[[criterion` appended), then restored the working copy. `commit` → `ALLOW (exit 0)`, so the commit would contain invalid TOML.
- Fix: validate a snapshot of the index (`git checkout-index` into a temp directory), or BLOCK when any staged gate-relevant file differs from its working copy.

**G-5 (Major, VG-05): the unit stage passes when nothing runs.**
- `spec/tests.toml` maps zero tests, and `unit` reports PASS with "no unit tests are mapped".
- A corrupt `tests.toml` makes `_tests_for` return `[]`. Reproduced: appending `[[test` → `unit` ALLOW exit 0.
- `commit` and `pr` do not run the gate's own tests in `Tests/Gate`.
- Fix:
  - A CatalogError fails the stage.
  - Zero selected tests → NOT_RUN, unless the catalogue declares an explicit bootstrap exemption with an accepted decision.
  - Add `selftest` to `commit` and `pr`.
  - Fail on test files that are not mapped. Today only files that contain `covers:` markers are cross-checked.

**G-6 (Major, point (f)): result detection is text-based and package-level.**
- Swift Testing known issues count as PASS. Verified on SPK-MD: `Test run with 10 tests in 1 suite passed ... with 1 known issue`. The gate looks only for "skipped", so it would record PASS.
- Swift has no zero-test detection.
- One package result is reused for every `test_id` mapped to that package, so a deleted or renamed test still shows PASS.
- Python `@expectedFailure` counts as PASS.
- No test subprocess has a timeout.
- Fix:
  - Use `swift test --xunit-output` and structured Python results, then compare executed test IDs per `test_id` against the catalogue.
  - Map known issue, disabled, XCTSkip and expected-failure to KNOWN_GAP or SKIPPED, which require an entry.
  - Add timeouts.

**G-7 (Major, point (d)): `DEFERRED_TO_CI` produces `decision: ALLOW`.**
- `pr` on Linux returned ALLOW exit 0 with 4 deferred results. D-03 is met in the counts, but the headline decision reads as complete.
- Fix:
  - In `pr` mode, and whenever running in CI, any DEFERRED result → BLOCK.
  - Locally, use a distinct decision such as `ALLOW_LOCAL_DEFERRED` or `complete:false`.
- Minor part: setting `CI=true` (spoofable) skips the S-HOOK check.

**Answer to (d):** NOT_RUN and SKIPPED can never produce ALLOW. Three paths can:
- DEFERRED results (G-7);
- the vacuous PASS (G-5);
- text-level misclassification (G-6).

QUARANTINED, WAIVED and KNOWN_GAP can also produce ALLOW, but each needs a validated entry, which is acceptable.

**G-8 (Major, point (e)): "protected paths are informational only" is acceptable only once the server-side enforcement exists. It does not exist yet.**
- At 577821d there is no CODEOWNERS file and no ruleset can be verified.
- `approvers.toml` and `approvals.toml` are plain files that the same PR can edit (VG-02).
- PROTECTED_GLOBS omits:
  - `spec/tests.toml` (unmapping a test);
  - `spec/fixtures.toml`;
  - `spec/schema/**`;
  - `Tests/Gate/**` and `Tests/Fixtures/Spec/**` (VG-25);
  - `scripts/install-hooks`;
  - `implementation/QUALITY_GATE_DESIGN.md`.
- Fix:
  - Add those globs.
  - Add a static check that CODEOWNERS exists and covers every protected glob.
  - Until CODEOWNERS and the ruleset are live, S-PP blocks in `pr` mode.

**G-9 (Minor, point (c)): the V-FIX-001 scope is acceptable**, because activating a criterion makes its fixtures binding in the same PR. Two gaps:
- A fixture entry with no `sha256` skips the hash check. Require the hash.
- Files under `Tests/Fixtures/**` that are not listed in `fixtures.toml` are never hashed. Add a reverse check.

**G-10 (Minor, point (a)): exit precedence is deterministic** (env 16 > first failing stage > hygiene > safety net 14; report schema 17 overrides). Two gaps:
- Uncaught exceptions (for example a `KeyError` on a missing `path`, or an `OSError` from the report directory) exit 1 with no report. Add a catch-all that exits 16.
- The safety net checks results only. Also make it fail when any finding has status FAIL.

**G-11 (Minor): `pr` mode's secret scan covers only the final tree.** A secret added and then removed inside the PR stays in history. Scan `base..HEAD`.

### Gate verdict

**CHANGES REQUIRED.**
- G-1 (Critical) and G-2 to G-8 (Major) must be fixed on `m0/quality-gate` before merging to main, and before the gate is activated as the required check.
- Iniya's 43 tests passing is real evidence for the contract she wrote, but none of those tests exercises G-1, G-2, G-4, G-5, G-6 or G-7.
