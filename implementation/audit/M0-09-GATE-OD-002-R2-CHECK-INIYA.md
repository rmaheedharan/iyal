# M0-09 GATE-OD-002 round 2 acceptance check (Iniya)

Verdict: **ACCEPT**

- Branch m0/gate-od-002, commit ac03915 (on 210d25a). Linux, python3 stdlib unittest, fresh scratch worktree. Skipped or quarantined tests: none. No test weakened by me.

## 1. Full suite
- Run 1: Ran 849 tests, 800 s, **3 errors**, all in test_neg_static.TestShallowClone (`git clone file:///tmp/iyal-gneg-*/repo` exited 128 inside the test set-up). Not a product failure: the class passes alone (3 tests OK), and the scratchpad is shared with other agents running at the same time.
- Run 2 (full, same commit): **Ran 849 tests in 764 s, OK**. Reported as 849 OK, with the transient clone error noted for honesty.

## 2. Mutations (scratch copy, round 12 file now 34 tests, all OK unmutated; copy restored from the commit after each)
| Mutation | Result |
|---|---|
| Binary entitlements accepted again (`plistlib.loads` in `_ent_dict`) | round12: 7 FAIL (TestBinaryEntitlementsAreRefused: 6 hand-made files in test_hand_made_files..., plus test_the_refusal_is_the_only_finding...). test_neg_xcode_inputs: 1 FAIL, the changed TestEntitlementFiles.test_binary_plist_entitlements_file_is_refused |
| Trim with plain `rstrip()` only | 5 FAIL: TestUnicodeSpaceBeforeSemicolon (4 lines in test_a_unicode_space_at_the_end..., and test_the_trim_removes_only_space_and_tab) |
| `rstrip()` + fail-closed Unicode-space check off + regex `\s*$` | 6 FAIL: same class, 5 lines + test_the_trim_removes_only_space_and_tab |
| Trim the change-set text (`xcc_trim` on `m.group(3)` in `_xcc_change_lines`, line 1827; also with the other copy at 1816) | 1 FAIL: TestChangeSetKeepsOriginalText.test_the_change_finding_and_digest_hold_the_value_as_written (both variants) |

## 3. XC-REAL-001 digests
Real-project fixture scanned with `xcode_checks.scan` at ac03915: 17 findings, output byte-identical to 210d25a (and so to 6850ca9). All 17 xcode_setting approvals in spec/approvals.toml of origin/m0/xcode-ci-g (APPR-XC-REAL-001-01..17) still match a finding digest. The commit does not touch spec/approvals.toml.

## 4. The changed older test (binary entitlements, S-XC-004 -> S-XC-000)
Not a weakening:
- The file is still blocked. A binary file with sandbox and get-task-allow gives exactly `['S-XC-000']` from `scan_entitlements`, and the full-gate test (`static --base`) still asserts a blocking S-XC code.
- S-XC-000 is stricter: gate.py never matches an approval for S-XC-000 (`aid = None if f.code == "S-XC-000"`), while S-XC-004 could be approved. So the file can no longer be waved through by an approval.
- The old binary-reader path had none of the XML checks (duplicate keys, odd characters). The new tests (valid hand-made binary plists, same key twice, NUL, trailing space, leading white space) all give S-XC-000, and an XML file with the same content is still read.
- The test was renamed and has a comment that says why. No expectation became more permissive. Karthik should say in the decision log that the code for this case changed (the criterion text did not).

## Notes
- Process note: I first copied the tree into a scratchpad folder `m2` that belonged to another agent, and ran two sed edits there. I restored it and checked that tooling/spec/xcode_checks.py in it is identical to 210d25a. Please tell the owner of `m2` if it matters (file mtime changed).
