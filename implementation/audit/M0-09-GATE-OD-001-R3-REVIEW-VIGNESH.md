# GATE-OD-001 round-3 re-review — Vignesh

- Branch: m0/gate-od-001, commit 93ab356 (diff against 72934e8)
- Date: 2026-12-07
- Reviewer: Vignesh (independent, read-only)
- Evidence: `python3 -B -m unittest discover -s Tests/Gate` 556 tests OK; `./scripts/quality-gate commit` ALLOW_LOCAL_DEFERRED (0 blocking, 24 known gaps, 2 deferred to CI).
- Private details: kept in the private security repository (DOC-SEC-001).

## Verdict: CHANGES REQUIRED

Most claimed fixes are real and tested. Two new defects break accepted decisions (A breaks XC-EXC-001, B breaks PKG-APPR-001). Some Xcode variable and quoting forms may reopen old finding 1 and need macOS confirmation.

## Claimed fixes

| Item | Status |
|---|---|
| New 1: flags via variables, `-fuse-ld` | PARTLY (see A and private notes) |
| New 2: include of a non-xcconfig file | VERIFIED |
| New 3: code outside manifest vocabulary | VERIFIED for that case (see B) |
| Minor 4: entitlements path | VERIFIED |
| Minor 5: sandbox value | VERIFIED |
| Minor 6: deleted files | VERIFIED |
| Minor 7: native target without productType | VERIFIED |
| Minor 8: `_ACCEPTED` global | VERIFIED (`_USED_APPROVAL_IDS` remains; optional cleanup) |
| Minor 9: decision log last row wins, read at base | VERIFIED |
| Old 10: merge order | RESOLVED |
| Yazhini N1 | VERIFIED (Linux side; Apple reader to confirm on macOS) |
| N2 | VERIFIED |
| N3 | VERIFIED |
| N4 | PARTLY, as documented (before main) |
| N5 | VERIFIED |
| N6 | PARTLY (see C) |
| CODEOWNERS-002 | VERIFIED |
| V-TST-009 | VERIFIED |
| Approval line format | VERIFIED |
| Closed Status rule / TD-019 | VERIFIED (same accepted sets as before on all branches) |

## New findings

**A. MAJOR, blocking.** A state approval stays valid when a variable changes the hardened-runtime or sandbox value. `ENABLE_HARDENED_RUNTIME`, `ENABLE_APP_SANDBOX` and `RUNTIME_EXCEPTION_*` are not covered by the foreign-variable S-XC-000 rule (tooling/spec/xcode_checks.py:524, ~:662, ~:758). Breaks XC-EXC-001. Fix: apply the rule to these keys (ideally every key the state checks read); tests in pbxproj and xcconfig.

**B. MAJOR, blocking.** A manifest using only vocabulary words can change a dependency with no finding (xcode_checks.py ~:846-857, ~:1000-1060). Breaks PKG-APPR-001. Fix: treat every top-level declaration other than `let package = Package(` as outside the vocabulary, or make bare identifiers used as values inside risky regions unclassifiable; add tests.

**C. MINOR (completes N6).** Reordering xcconfig includes, or moving an include relative to settings, is not seen (~:810-822 compares sets). Fix: compare the ordered list of directive and setting lines.

**D. MINOR.** False positives from substring flag matching on every value (for example a bundle id containing `-plugins`). Fix: match whole tokens after splitting into words.

**E. MINOR.** Decision-log Status edge cases: negative free text after ACCEPTED still counts; a later table without a Status column cancels an earlier acceptance (fails closed). Fix: document, or extend the withdrawing words.

**F. MINOR.** Approval line does not quote `file=`; non-printable characters become `?`. Fix: print a ready-to-paste TOML snippet with quoted values.

**G. OPTIONAL.** macOS xcresult entry with no `cases` gives V-SKP-001 (others give V-TST-009); deleting a `Package@swift-*.swift` file is not a finding; possible extra tool-path flags (clang `--prefix`, linker `-lto_library`); CODEOWNERS case sensitivity (still open).

## Tests
New tests prove the claimed fixes. Changed existing tests were checked; none weakened. No test covers A–C.
