# GATE-OD-001 round 6 review (Vignesh)

- Reviewer: Vignesh (independent, read-only)
- Branch: m0/gate-od-001 at 5505c3fca7a9ce799eb9ac6d44b0f53298acd2ef, compared with 522cc52
- Date: 2026-12-08
- Decision checked: XC-ALLOW-001
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R6-PRIVATE-VIGNESH.md` (DOC-SEC-001)

**Test evidence:** `test_neg_xcode*.py` 329 tests OK (508 s); `test_meta.py` 5 OK. Own probes on `scan()`, `_status_accepted` and the real project from origin/m0/xcode-ci-f. Read the Swift Build xcspec files from the local toolchain and checked response-file expansion with local `swiftc -###` and `clang -###`.

## Verdict: CHANGES REQUIRED

The allow-list is the right design and most of the round is good. F1 is still open in two ways: the token-directory guard can be bypassed with a symlink, and some allow-listed settings pass their value as a separate compiler argument, so a build-setting operator can make an allow-listed value name a response file with no finding.

## Status of round-5 findings

| # | Status |
|---|---|
| F1a | PARTLY. Option-as-value and empty-part forms are always S-XC-000; other token forms depend on the directory guard (R6-2). |
| F1b | PARTLY. Runpath/install-name settings are S-XC-001 when changed and S-XC-000 when a token directory exists; an unchanged template value plus a planted symlink gives zero findings (R6-2). |
| F2 | CLOSED |
| F3 | CLOSED |
| F4 | CLOSED (a future date is accepted; R6-6) |
| F5 | Note; fails closed |
| F6 | CLOSED |

## Karthik's choices
- CODE_SIGN_STYLE / CODE_SIGN_IDENTITY off the list: agreed.
- ALWAYS_SEARCH_USER_PATHS off the list: agreed.
- Foreign-variable rule not applied to every setting: acceptable for non-listed names (they show the value as S-XC-001); not acceptable for allow-listed names (R6-1).
- Apostrophe is S-XC-000 everywhere: minor defect (R6-4).
- Real project: 14 approvable findings vs empty base, 0 vs itself: verified.

## Matching robustness (verified)
Case-insensitive names; conditions in both file types; space before `[` is a finding; duplicate pbxproj keys S-XC-000; unusual xcconfig syntax S-XC-000; same-name xcconfig duplicates reported.

## Findings

**R6-1. MAJOR, blocking. Allow-listed settings that reach the compiler as their own argument can load a response file with no finding.** (`ALLOWED_SETTINGS`, `needs_change`, `checked_problems`, `is_checked_key`; XC-ALLOW-001, F1)
- The module name and the Swift optimization level reach the swift driver as separate arguments; the optimization level passes unknown values through as raw values. The swift driver expands `@file` in any position.
- The `@` rule looks only at word starts, and a build-setting operator can produce an `@` word after the check. The optimization level also accepts single search-path options with no finding.
- Required fix: (a) S-XC-000 for any `@` that is not the first character of an allowed Mach-O token at a word start (or for value-producing operators); (b) a value shape per allow-listed name (versions digits and dots, switches YES/NO or fixed enums, optimization level a fixed set, module name an identifier); otherwise S-XC-001 or S-XC-000; (c) in allow-listed values allow only `$(inherited)`, `$(TARGET_NAME)`, `$(PRODUCT_NAME)` with no operator; (d) tests, and correct runner item 5.

**R6-2. MAJOR, blocking. A symlink bypasses the Mach-O directory guard.** (`macho_dir_present`) Git stores a symlink as a leaf path, so a token-named symlink is not seen as a directory, and an unchanged template runpath value then loads a planted file. Fix: block any path segment with a token name, leaf included (or at least symlinks). Add tests with a symlink in the git tree, through the whole gate.

**R6-3. MINOR. Signing-selection names are on the allow-list** (team and provisioning profile). Fix: move them to change-watch with S-XC-003, like the other signing settings.

**R6-4. MINOR. An apostrophe makes free-text allow-listed values unapprovable** (copyright, display name, product name). Fix: allow `'` in the Info.plist text names once they have a value shape, or document the typographic apostrophe as the workaround.

**R6-5. MINOR. Name settings accept paths** (`/`, `..`). Fix: covered by R6-1(b).

**R6-6. NOTE.** A future date in the `owner, YYYY-MM-DD` note is accepted. Optional: reject dates after the commit date.

## Not broken
The round-4 `MYSETTING` expectation change is stricter, not weaker. No false positives on the real project or the template beyond the 5 expected names. Tool, flag and signing codes kept. xcconfig order check linear again; size cap works; unknown XCBuildConfiguration keys and the anchor form handled as specified.
