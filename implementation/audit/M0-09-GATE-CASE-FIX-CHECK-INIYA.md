# Case-only test fix check (Iniya)

- Checker: Iniya (independent test verification)
- Branch: m0/gate-case-fix 6850ca9 (Karthik), based on m0/quality-gate 5d34981
- Date: 2026-12-12

## Why
The first CI run on the GitHub-hosted macos-26 runner (run 48291029317, attempt 2, m0/xcode-ci-g 284a054) blocked on one test: GATE-NEG-XCODE-003, `test_two_paths_that_differ_only_by_case_are_refused` (`codes=[]`). The test wrote `App/a.txt` and `App/A.txt` through the file system. macOS APFS ignores case by default, so the second file overwrote the first. In the same run, the build, the tests, TSan, the code-owner check and every other gate test passed, and the 17 owner-approved Xcode findings (XC-REAL-001) were accepted.

## Fix
The test now builds both paths in the git index (`git hash-object -w --stdin`, then `git update-index --add --cacheinfo`) and commits with hooks off. The assertions are unchanged (S-XC-000 and "differs only by case").

## Verdict: ACCEPT
1. **Scope:** one file changed, `Tests/Gate/test_neg_xcode_inputs.py` (+13/−3). No skip, no platform guard, no gate code change.
2. **Mutation check:** with the case check in `path_findings` (`tooling/spec/xcode_checks.py`) disabled, the test fails with `codes=[]`. With the real code, it passes.
3. **Case-insensitive file system:** a test on one was not possible here (no loop mount, no `mkfs.vfat`). The test never writes the two paths to the working tree, so a case-insensitive disk cannot merge them. The macos-26 CI run is the final proof.
4. **Other collision risks:** none. Every file path the gate tests write, by literal or in a loop, was checked. No other pair differs only by case.
5. **Full runs at 6850ca9, one after the other:** 825 tests OK (742.6 s), with no skips. `scripts/quality-gate commit` gave ALLOW_LOCAL_DEFERRED, exit 0, with 0 blocking findings.
