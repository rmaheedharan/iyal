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

Check: the gate trim in the xcconfig scan was already exact (`val[:-1].rstrip()` when the value ends with `;`; round 2 narrowed this to space and tab, see section 8):
`Demo;` and `Demo ;` give `Demo`, `Demo;;` gives `Demo;`. The line regex also removes white space at the end of the
line before the trim (same as before; not covered by the probe).
Changed: `tooling/spec/xcode_checks.py`. New `xcc_trim()` is the one trim function. `_xcc_state_code` (plain SDK
check) and `_xcc_tracked` (allow-list shape) now read the trimmed value. Digests and finding text keep
the original text. State-finding digests do not change. Which lines are tracked (change sets and the order sequence of an
xcconfig) now uses the trimmed value, so change-set and order digests of an xcconfig can differ from before; this fails
closed, and no xcconfig approval exists today. A dangerous word is still looked for in the original and the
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
plist reader exists in the gate (schemes are XML via ElementTree). Round 2 (OD2-1): a binary entitlements file is now refused outright, so P-1 is closed only with section 8.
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

Proposal (needs an owner decision; nothing was implemented, and the artifact check is not built now):
1. Add a gate step for the macOS profile only: run `codesign -d --entitlements - --xml <path>` on the built product
   (no `:`; `--xml` is needed for plist output), parse stdout only (the `Executable=` line goes to stderr) with the
   same `_ent_dict` and `_ent_bad` code, and report S-XC-004 on the merged result. If the output cannot be parsed, the
   step fails closed (S-XC-000). Input is the artifact text, so it can be unit-tested on Linux with a fixture.
   Conditions from the reviews (Yazhini, Vignesh):
   - check every signed Mach-O and nested bundle (helpers, XPC services, frameworks), not only the main executable;
   - compare the signed set with the source entitlements plus a short reviewed allow-list of injected keys, so a new
     injected key is a finding (today `ENT_BAD` is only a deny-list);
   - keep the other `ENT_BAD` keys (library validation, dyld variables, unsigned executable memory, jit, debugger)
     and a missing sandbox blocking in PR builds; only `get-task-allow` may be information in an ad-hoc build;
   - decide "release candidate" only in the trusted `release` mode on the protected environment, never from a
     product name, label or workflow input a PR can set; there `get-task-allow` present with any value other than
     false blocks;
   - an ad-hoc (`-`) signature is never distribution evidence (notarization also rejects `get-task-allow` = true,
     as a second line of defence only).
2. What counts as distribution evidence touches release and security defaults; Arul takes it to the product owner.
3. `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO` is only a throw-away runner experiment (scratch branch or copy, ad-hoc
   signature, no signing secrets), run together with an artifact entitlements dump. Accept it only if the run shows
   `get-task-allow` gone, `app-sandbox` = true and the approved file entitlements still present, and the app
   launches. The same switch could also drop entitlements built from build settings. It needs a new owner approval
   before any merge. An alternative that does not change the project file (re-sign at release time with an explicit
   entitlements file) should be tested too.
Owner and reviewer: Aravind (workflow step and experiment), Yazhini (rule review), Arul (distribution evidence).

Clarity question for Aravind (not a permission question): `files.user-selected.read-write` is approved under
XC-REAL-001. The build setting `ENABLE_USER_SELECTED_FILES = readonly` does not narrow access, because the project's
entitlements file adds read-write, so the signed app holds both. Should the setting be removed or aligned with the
file, so the source does not suggest a narrower scope than the app has?

## 6. `-dry-run` wording

Changed `implementation/audit/GATE-OD-001-XCODE-CHECK.md` (the "To confirm on the GitHub-hosted macOS runner" item):
now says "a scratch build" and notes that `-dry-run` is removed in Xcode 26.6. Also changed the follow-up that used
`codesign -d --entitlements :-` to `--entitlements -`. `project/SESSION_HANDOFF.md` (lines 46 and 52) still names
`-dry-run`; that file belongs to the team lead, so I left it.

## 8. Round 2 (after the reviews of 210d25a)

- OD2-1 (P-1): `_ent_dict` refuses any `bplist00` entitlements file with S-XC-000 (Xcode writes XML). Tests:
  `TestBinaryEntitlementsAreRefused.*` (3 tests; the binary bytes are built by hand in the test, and the test checks
  that they are valid binary plists). P-1 is closed with this change.
  One older test changed its expected code: `TestEntitlementFiles.test_binary_plist_with_a_weakening_entitlement_is_raised`
  (expected S-XC-004) is now `test_binary_plist_entitlements_file_is_refused` (expects S-XC-000). The file is still blocked;
  reviewers should confirm this is not a weakening.
- OD2-3 / F-1: `xcc_trim` and `_XCC_SETTING` now trim only space and tab. A value that still ends in another Unicode
  space character is S-XC-000 (fail closed). Tests: `TestUnicodeSpaceBeforeSemicolon.*` (NBSP and U+3000 before `;`).
  A runner probe (`PRODUCT_NAME = Demo<NBSP>`) is still worth queueing for Aravind.
- T-1: `TestChangeSetKeepsOriginalText` (a mutation that trims the change-set text now fails).
- OD2-5: `TestNameSettingsAllReaders` (all four name settings, both readers, with and without the dash) and
  `TestProjectFileSurrogateEscapes` (lone and paired `\U` surrogates).
- OD2-4 / F-3: wording in section 2 corrected; GATE-OD-002 paragraph added to `GATE-OD-001-XCODE-CHECK.md`.
- OD2-2 / F-2: section 5 rewritten (`--xml`, reviewer conditions, the read-write question removed).

## Item 7 from the review (R6-3, R6-4, R6-5, R7-2, R7-4, R8-3, R9-3)

Not worked. They need hand-built projects or a re-run without the `TARGET_NAME` override on the runner (Aravind).

## Result

See the final report for the full-suite count. Items that need a decision: section 5 (all three points and the
`read-write` default), and whether the `stage_timings` report key should be added to the schema (spec change).
