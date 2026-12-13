# M0-09 GATE-OD-002 review (Vignesh)

_Recorded by Arul (team lead) word for word from Vignesh's report; his reviewer tools are read-only._

**Scope:** branch `m0/gate-od-002`, commit 210d25a, one commit on 6850ca9 (`git diff 6850ca9..210d25a`), in worktree `/home/user/iyal-karthik-od2`.
**Inputs read:** `implementation/audit/GATE-OD-002-PLAN.md`; the runner answers (`origin/m0/xcode-ci-g:implementation/audit/GATE-OD-001-RUNNER-ANSWERS.md`, P-1 to P-3 and X-1); Yazhini's section 5; my own R12 note N12-1.
**Requirement / acceptance IDs:** ENG-BOOT-004, ENG-BOOT-007, GATE-NEG-XCODE-014, XC-REAL-001, XC-ALLOW-001.

## Verdict: APPROVE WITH NOTES

I found no Blocker, Critical or Major defects. There are three Minor findings and two test-gap notes. None of them changes a gate decision in a way that weakens the gate.

## Evidence

- In the worktree, `test_neg_xcode_round12` passes (25 tests). `test_meta`, `test_gate_spec` (40 tests), `test_neg_xcode_round6`, `round7`, `round8`, `round11` and `test_neg_xcode_approvals` also pass. Rounds 7 and 8 include the 17-finding real-project fixture.
- `git status` in the worktree is clean. I did not edit it. All mutations ran on scratch copies made with `git archive 210d25a` under `/tmp/claude-0/s/254805954062/scratchpad/`.
- I started a full `unittest discover` of `Tests/Gate`, but it hit my 10-minute limit and I did not finish it. The full-suite count still has to come from the developer's own gate run.

## Check 1: the stage timers cannot change a decision; the `stage_timings` key is safe

**Confirmed.**
- `Run.timed` (`tooling/spec/gate.py:558-566`) only adds an entry to a list and writes one line to stderr, inside a `finally`. Exceptions still pass through.
- `stage_timings` is read in only two places: `write_report` (`gate.py:1322`) and `render_markdown` (`gate.py:1367-1368`). No decision code, exit code or finding reads it.
- I made a scratch mutation in which `timed` swallows exceptions (`except Exception: pass`). Three existing tests then fail: `test_exit_16_required_catalogue_missing`, `test_exit_16_unknown_base_ref`, and `test_fixtures_detect_their_code` for V-GATE-000. So if a timer ever hid an EnvMissing error, the tests would catch it. Unmutated, `test_gate_spec` passes on the same copy.
- `spec/schema/quality-report.schema.json` has no `additionalProperties`, so `schema_errors` accepts the extra key. The Markdown artifact hash is computed after rendering, so it is consistent.
- Exactly one static branch runs per mode, so a stage is never timed twice.
- Nothing parses the nested selftest's stderr in a way that the new `gate-stage-time` lines could break.
- Adding `stage_timings` to the schema later is an optional spec change. It is not needed now.

## Check 2: `xcc_trim()` matches Xcode; digests keep the original value; no approval digest changes

**Confirmed, with one Minor note (F-1).**
- `xcc_trim` (`tooling/spec/xcode_checks.py:1762-1766`) removes exactly one trailing `;` and then the white space before it. The table test covers `Demo;`, `Demo ;`, `Demo;;`, `Demo ; ;`, `;`, `;;` and the empty string. This matches the R11-1 runner probe.
- The trimmed value is used only in these places:
  - `_xcc_state_code`, for the plain-SDK check (`:1774`)
  - `_xcc_tracked`, for the allow-list shape (`:1789`)
  - `scan_xcconfig`, as `tval` (`:1873`). This is the same as round 12; only the function was factored out.
- The original value is still used in these places:
  - `dangerous_flag(val)` inside `_xcc_state_code`
  - the state digest line `ln = f"{key}{cond.strip()} = {val};"` (`:1884`)
  - `_xcc_change_lines` and `_xcc_value_lines` (`m.group(3)`)
  - the finding text
- `scan_xcconfig` still calls the state code on both the original and the trimmed value (`:1881`). It fails closed.
- The project-file (pbxproj) path does not call `xcc_trim` or `_xcc_*`.
- **Approvals:** `spec/approvals.toml` and `spec/decisions.toml` are not in the diff. Neither has any xcconfig approval, and the repository has no `.xcconfig` file. The 17 XC-REAL-001 digests are project-file digests, and `test_neg_xcode_round7` and `round8` still pass on the real-project fixture. **No approval digest changes.**
- **One side effect, acceptable:** `_xcc_tracked` now decides which lines are in the change sets and in the S-XC-003 order sequence. So a value like `PRODUCT_NAME = Demo;` drops out of `_xcc_sequence` and `_xcc_change_lines`, and an S-XC-001 or S-XC-003 *change* digest for an xcconfig that holds such a line would be computed differently than before. No such approval exists today, so nothing goes stale. This is what N12-1 option (b) asked for, but it should be written down (see F-3).

## Check 3: N12-1 is resolved

**Yes.**
- Option (b) is implemented: the shape and plain-SDK checks read the trimmed value, and change sets and digests keep the original.
- `SDKROOT = macosx;`, `PRODUCT_NAME = Demo;` and `SWIFT_VERSION = 5.0;` are clean now.
- `Demo;;`, `macosx;;` and `5.0;;` are still S-XC-001.
- The round-12 sentence in the audit note ("BEFORE all value checks (shapes, …)") is now accurate for the shape check.

## Check 4: the new tests fail without the change

**Confirmed by scratch mutations.**

| Mutation | Result |
|---|---|
| Whole base `xcode_checks.py` (6850ca9) | 9 failures, 11 errors |
| M1: `_xcc_tracked` reads the untrimmed value | 9 failures (`test_a_trailing_semicolon_does_not_make_a_clean_value_a_finding` ×7, `test_a_changed_value_…`, `test_a_second_semicolon_…`) |
| M2: plain-SDK check reads the untrimmed value | 4 failures (the SDKROOT subtests) |
| M3: state digest uses `tval` | 2 failures (`test_the_digest_keeps_the_original_text`, `test_approval_digests_do_not_change`) |
| M5: trim removes every trailing `;` | 8 failures (`test_xcc_trim_table`, `test_only_one_semicolon_is_removed`, `test_a_second_semicolon_…`) |
| M6: state code reads only `tval` | 1 failure |
| M4: `_xcc_change_lines` uses `xcc_trim(m.group(3))` | **no failure**, see T-1 |

Notes on the other new tests:
- The plist-escape and leading-dash tests (sections 3 and 4) guard behaviour that was already there. The plan says no code changed for them. They are regression guards, not new-behaviour tests, which is fine.
- `test_stage_times_are_reported_and_do_not_change_the_decision` fails if the timers are removed (stderr pattern, report key, Markdown header).

## Check 5: spec/tests.toml cases are complete

**Complete.**
- I loaded `test_neg_xcode_round12` and compared it with its `spec/tests.toml` entry: no test is missing and there is no extra case.
- The new `TestHygiene` case is listed.
- `test_meta` passes.
- Only `cases` entries were added. No requirement, acceptance or approval file changed.

## Findings

### F-1 (Minor): `xcc_trim` uses Python `rstrip()`, which removes Unicode white space, not just space and tab
- **Where:** `tooling/spec/xcode_checks.py:1766`. The same applies to `_XCC_SETTING`'s `\s*$` at `:1758`.
- **Evidence:**
  - `xc.xcc_trim('a\u00a0;') == 'a'`.
  - `SDKROOT = macosx\u00a0;`, `SDKROOT = macosx\u3000;` and `PRODUCT_NAME = Demo\u00a0;` give no finding at 210d25a.
  - Before this commit, the `;` forms gave S-XC-001 (state finding for SDKROOT, change finding for PRODUCT_NAME).
  - I believe swift-build's xcconfig parser treats only space and tab as white space, so Xcode would read `macosx\u00a0`. That is not confirmed on a runner.
- **Impact:** low. Only trailing white-space-like characters are hidden, and every danger rule still reads the rest of the value. The worst case is a broken SDK name or a product name with an invisible character, not a tool or option injection. But it contradicts the claim that the trim "matches Xcode exactly". The no-`;` form `SDKROOT = macosx\u00a0` was already clean through the regex, so this is partly pre-existing.
- **Correction (can be done later):** trim only `" \t"` (`val[:-1].rstrip(" \t")`), use `[ \t]*$` in the regex, or fail closed on non-ASCII white space at the end of a value. Add the probe `PRODUCT_NAME = Demo\u00a0;` to the runner queue. This fits with Yazhini's recorded U+200B hardening note.

### F-2 (Minor): the plan's product-owner question about `files.user-selected.read-write` is already answered
- **Where:** `implementation/audit/GATE-OD-002-PLAN.md`, section 5, last paragraph.
- **Evidence:**
  - Runner answer P-3 says `read-write` comes from the project's own `IYAL.entitlements` (set as CODE_SIGN_ENTITLEMENTS) and "is owner-approved under XC-REAL-001".
  - `project/DECISION_LOG.md:143` (XC-REAL-001) lists "2 S-XC-004 (IYAL app CODE_SIGN_ENTITLEMENTS: App Sandbox ON, user-selected files read-write)".
  - The fixture `Tests/Gate/data/real-project/IYAL.entitlements.txt` holds `read-write` = true.
- **Impact:** the question, as written, would ask the owner something they have already decided.
- **Correction:** reword the question. read-write is approved (XC-REAL-001). The real open points are:
  - The `ENABLE_USER_SELECTED_FILES = readonly` setting does not narrow access, because the entitlements file adds read-write. The signed app holds both.
  - Should the build setting be removed, or aligned with the file, so the source does not suggest a narrower scope than the app really has? That is a clarity question for Aravind, not a new permission default.

### F-3 (Minor, documentation): the audit note has no GATE-OD-002 entry
- **Where:** `implementation/audit/GATE-OD-001-XCODE-CHECK.md:592-630`.
- **Problem:**
  - Round 12 still lists the trailing-`;` "Runner question" as open, although R11-1 answered it.
  - The note does not say that tracked-line selection (change sets and order sequence) now uses the trimmed value, while the line text and digests keep the original.
  - The plan file records this, but the audit note is the rule document reviewers read.
- **Correction:** add a short "GATE-OD-002" paragraph:
  - R11-1 is answered.
  - The shape and plain-SDK checks read `xcc_trim`.
  - Change-set and order-sequence membership use the trimmed value; the line text and digests keep the original.
  - The F-1 limit.

### T-1 (test gap, non-blocking): no test pins "change sets keep the original text"
- **Evidence:** mutation M4 (`_xcc_change_lines` adds `xcc_trim(m.group(3))`) passes every round-12 test.
- **Impact:** the plan claims this property, but no test enforces it. A later edit could change the S-XC-001 change-set digests of xcconfig approvals without any test failing.
- **Correction:** add one test where a tracked line's change finding message or digest keeps the `;`. For example, with base `X_UNKNOWN = a` and head `X_UNKNOWN = a;`, assert that a change finding exists and that its message contains `a;;`.

### T-2 (note): the plist and leading-dash tests are regression guards only
They pass on the base code too, by design. This is acceptable and correctly described in the plan.

## Check 6: my view on the get-task-allow proposal (plan section 5)

I agree with the direction. Some corrections:

1. **Artifact entitlements check (point 1): agree.** It is the open follow-up 1 and the only way to see entitlements that Xcode injects at signing.
   - **Output format:** on current macOS, `codesign -d --entitlements -` without `:` may print a human-readable `[Dict]` format rather than XML. Runner P-2 confirmed XML only for the `:-` form. Use `codesign -d --entitlements - --xml` (confirm on the GitHub-hosted runner) so that `_ent_dict` and plistlib can read it. Otherwise the step must fail closed on an unparseable result (S-XC-000), never pass.
   - **What to compare:** compare the signed set with the entitlements declared in source, not only with the forbidden list. Any key in the product that is not in the source files and not in a short reviewed allow-list of injected keys (for example `com.apple.application-identifier` and `com.apple.developer.team-identifier` under Developer ID) should be a finding. This catches surprises like the build-setting-generated keys in P-3.
2. **Distribution evidence (point 2): agree that an ad-hoc (`-`) build must never count.**
   - "Named as a release candidate" must come from a trusted source: the gate's `release` mode on the protected macOS environment (`gate.py` already restricts and fails closed there), not an artifact or branch name that a PR controls.
   - In PR/CI mode, recording `get-task-allow` = true as information is fine only if the report says clearly that the artifact is not distribution evidence.
   - Notarization also rejects `get-task-allow` = true. That is a second line of defence, not a replacement for the gate rule.
3. **`CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO` for Release (point 3): plausible, but not runner-tested.**
   - It is a watched-key change on the project file covered by XC-REAL-001, so it creates a new finding that needs a new owner approval (XC-EXC-001).
   - Re-signing the release product with the Developer ID identity and an explicit `--entitlements` file at release time is an alternative that does not change the project file. Aravind should test both on the runner before choosing.
4. **Owners as proposed:** Aravind (workflow step), Yazhini (rule review), Arul (what counts as distribution evidence). The policy on what counts as distribution evidence touches release and security defaults, so I recommend Arul takes it to the product owner rather than deciding alone.

## Summary for the developer and Arul
- **Can merge after the gate passes:** checks 1 to 5 hold, the timers are decision-neutral, and no approval digest changes.
- **Follow-ups:**
  - F-1: tighten the trim to space and tab, or fail closed, and queue a runner probe.
  - F-2: reword the product-owner question in the plan.
  - F-3: add a GATE-OD-002 paragraph to the audit note.
  - T-1: add one change-set digest test.
  - Section 5: use `--xml`, compare against the source entitlements, and decide release candidates only in trusted `release` mode.

**Relevant files:**
- `/home/user/iyal-karthik-od2/tooling/spec/gate.py`
- `/home/user/iyal-karthik-od2/tooling/spec/xcode_checks.py`
- `/home/user/iyal-karthik-od2/Tests/Gate/test_neg_xcode_round12.py`
- `/home/user/iyal-karthik-od2/Tests/Gate/test_gate_spec.py`
- `/home/user/iyal-karthik-od2/spec/tests.toml`
- `/home/user/iyal-karthik-od2/implementation/audit/GATE-OD-002-PLAN.md`
- `/home/user/iyal-karthik-od2/implementation/audit/GATE-OD-001-XCODE-CHECK.md`
- `/home/user/iyal-karthik-od2/project/DECISION_LOG.md`
