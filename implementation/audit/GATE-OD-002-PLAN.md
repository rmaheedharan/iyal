# GATE-OD-002 plan and result (Karthik)

Source: Aravind's runner answers (`GATE-OD-001-RUNNER-ANSWERS.md` on `m0/xcode-ci-g`) and Yazhini's review
(`M0-09-XCODE-CI-G-WORKFLOW-REVIEW-YAZHINI.md`, section 5). Base: `m0/quality-gate` 6850ca9.
No approval, acceptance criterion or decision file was changed. `spec/tests.toml` got new `cases` entries only
(the same way earlier rounds did, because `test_meta` requires every test to be listed).

## 1. Per-stage timers

Changed: `tooling/spec/gate.py`. `Run.timed(name)` measures each stage with `time.monotonic()`. It prints
`gate-stage-time <stage>: <seconds> s` to stderr, adds a `stage_timings` list to the JSON report, and a
"Stage times" section to the Markdown report. Stages: spec, static, unit, selftest, xcode, acceptance. Inside the
unit stage every test file also gets a line (`unit:<test id>`), so we see which file takes the time.
No decision uses the numbers. The report schema was not changed (it has no `additionalProperties: false`, and
`spec/schema` is protected); `stage_timings` is an extra key.
Test: `test_gate_spec.TestHygiene.test_stage_times_are_reported_and_do_not_change_the_decision`.

## 2. Trailing `;` (R11-1, N12-1, N2)

Check: the gate trim in the xcconfig scan was already exact (`val[:-1].rstrip()` when the value ends with `;`):
`Demo;` and `Demo ;` give `Demo`, `Demo;;` gives `Demo;`. The line regex also removes white space at the end of the
line before the trim (same as before; not covered by the probe).
Changed: `tooling/spec/xcode_checks.py`. New `xcc_trim()` is the one trim function. `_xcc_state_code` (plain SDK
check) and `_xcc_tracked` (allow-list shape) now read the trimmed value. Digests, change sets and finding text keep
the original text, so old approvals stay valid. A dangerous word is still looked for in the original and the
trimmed value (fail closed).
Effect (measured before and after): `SDKROOT = macosx;`, `PRODUCT_NAME = Demo;`, `SWIFT_VERSION = 5.0;` gave an
S-XC-001 before and give none now. `Demo;;` still gives S-XC-001 (not the plain value).
Tests (`Tests/Gate/test_neg_xcode_round12.py`): `TestTrimMatchesXcode.test_xcc_trim_table`,
`...test_a_second_semicolon_is_not_removed_so_the_value_is_not_the_clean_one`,
`...test_an_option_word_behind_two_semicolons_is_still_blocked`,
`TestTrimmedValueForShapeAndSdk.*` (5 tests, including `test_the_digest_keeps_the_original_text`).

## 3. Plist escapes (P-1)

Check: the old-style project-file reader (`_Plist.string`) accepts only `\\ \" \n \t \r` and `\U` + exactly 4 hex
digits. A malformed or short `\U`, an unknown escape, octal, `\u`, `\x` and backslash-newline are `ParseError`
(S-XC-000). A valid `\U0000` (NUL) and other control characters are refused by the decoded-value rule. This was
already true; the only tests were for a few forms. The entitlements reader uses `plistlib` (XML or binary) after
an XML text check. Old-style text, raw NUL, `&#0;`, `&#1;` and a broken `bplist` are errors there (S-XC-000). No other
plist reader exists in the gate (schemes are XML via ElementTree).
Added tests: `TestPlistEscapesAreErrors.*` (4 tests): each bad form in a value and a key, NUL escapes, forms Xcode
writes still parse, entitlements reader errors. No code change was needed.
Not covered, as before: `.xcscheme` XML character references (ElementTree already refuses NUL).

## 4. Leading `-` behind an empty reference (R8-1)

Check: `test_neg_xcode_round8` already tests `$(X)-fuse-ld=lld`, `$(NOPE)-Xfrontend`, `${NOPE}-load-plugin-executable`
(dangerous words; xcode_checks.py `dangerous_flag`) and round 12 tests `$(PRODUCT_NAME)-Xfoo`. The exact probe string
`$(NOPE)-Xzz` for name settings had no test.
Added: `TestLeadingOptionBehindEmptyReference.*` (2 tests): `EXECUTABLE_NAME`, `WRAPPER_NAME`, `PRODUCT_NAME`,
`TARGET_NAME` with `$(NOPE)-Xzz`, `${NOPE}-Xzz`, double reference and a word before it are S-XC-000 in xcconfig and
project file; `$(NOPE)Xzz` and `Demo-App` stay clean. No code change needed.

## 5. get-task-allow (P-3) and S-XC-004: findings and proposal (no rule changed)

What the gate does today:
- S-XC-004 is a source-level state check. It reads entitlements files and the build settings
  `ENABLE_APP_SANDBOX`, `RUNTIME_EXCEPTION_*`, `CODE_SIGN_ENTITLEMENTS` and related. `get-task-allow` with any value
  other than false in an entitlements file is an S-XC-004 finding on every run (test
  `test_dangerous_entitlement_already_at_base_still_fails`).
- It never sees the entitlements Xcode adds at signing time. The runner showed that a Release build signed ad hoc
  carries `get-task-allow` = true even though no source file sets it, and that `ENABLE_USER_SELECTED_FILES = readonly`
  produced both `read-only` and `read-write`. So the signed product can hold entitlements the source check never reports.
- This branch has no workflow and no signed-artifact check (`.github/` is not on `m0/quality-gate`). The follow-up
  in `GATE-OD-001-XCODE-CHECK.md` ("Follow-ups", item 1) is still open.

Proposal (needs an owner decision; nothing was implemented):
1. Add a gate step for the macOS profile only: read `codesign -d --entitlements -` from the built product (no `:`),
   parse it with the same `_ent_dict` and `_ent_bad` code, and report S-XC-004 on the merged result. Input is the
   artifact text, so it can be unit-tested on Linux with a fixture.
2. Decide what "distribution evidence" means. A CI build signed ad hoc (`-`) must never count as distribution
   evidence; only a Release build signed with a Developer ID identity, with `get-task-allow` absent or false, would.
   Proposed rule: `get-task-allow` = true on a product named as a release candidate is a blocking finding; in a
   Debug or ad-hoc CI build it is recorded as information. This changes behaviour only for the new step.
3. Possible cause to remove (not tested on a runner): set `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO` for Release in the project so Xcode does not add
   `get-task-allow`. That is a project-file change (Aravind) and S-XC-004 already watches that key.
Owner and reviewer: Aravind (workflow step), Yazhini (rule review), Arul (what counts as distribution evidence).

Product-owner question: is `files.user-selected.read-write` an approved default? The answers say it appeared with
`readonly` set. File access scope is a permission default reserved for the product owner. I did not find an approval
for it in the files I read; please confirm.

## 6. `-dry-run` wording

Changed `implementation/audit/GATE-OD-001-XCODE-CHECK.md` (the "To confirm on the GitHub-hosted macOS runner" item):
now says "a scratch build" and notes that `-dry-run` is removed in Xcode 26.6. Also changed the follow-up that used
`codesign -d --entitlements :-` to `--entitlements -`. `project/SESSION_HANDOFF.md` (lines 46 and 52) still names
`-dry-run`; that file belongs to the team lead, so I left it.

## Item 7 from the review (R6-3, R6-4, R6-5, R7-2, R7-4, R8-3, R9-3)

Not worked. They need hand-built projects or a re-run without the `TARGET_NAME` override on the runner (Aravind).

## Result

See the final report for the full-suite count. Items that need a decision: section 5 (all three points and the
`read-write` default), and whether the `stage_timings` report key should be added to the schema (spec change).
