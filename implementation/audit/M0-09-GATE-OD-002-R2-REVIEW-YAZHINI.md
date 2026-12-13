# M0-09 GATE-OD-002 round 2 review (Yazhini)

_Recorded by Arul (team lead) word for word from Yazhini's report; her reviewer tools are read-only._

Reviewed: commit ac03915 on `m0/gate-od-002` (on top of 210d25a), worktree /home/user/iyal-karthik-od2, `git diff 210d25a..ac03915`.
How I checked:
- Read the full diff.
- Ran small read-only probes against the scan functions.
- Ran `Tests/Gate/test_neg_xcode_round12.py`: OK.
- Ran `python3 -m unittest -k TestEntitlementFiles test_neg_xcode_inputs`: OK.

The working tree is still clean.

## Verdict: APPROVED WITH NON-BLOCKING NOTES

All of my round-1 findings are fixed. P-1 can now be closed. Nothing in this round is private. In iyal-security, private note GATE-OD-002-P1 can now be marked "fixed in ac03915".

## Fix check

| Round-1 item | Status | Evidence |
|---|---|---|
| OD2-1 binary entitlements (P-1) | Fixed | `tooling/spec/xcode_checks.py:1706-1709`: a file starting with `bplist00` now raises `ParseError`, which gives S-XC-000. Other binary versions (`bplist01`, `bplist15`) and a BOM before `bplist00` also give S-XC-000, because they fall into the XML path and fail there. The tests at `Tests/Gate/test_neg_xcode_round12.py:231-283` build real binary plists by hand and check that `plistlib` can read them. They cover a duplicate key in both orders, a NUL in a key, a trailing space in a key, leading white space before the file, and a weakening key. An XML file with the same content is still read. |
| OD2-2 codesign `--xml` | Fixed | `GATE-OD-002-PLAN.md` section 5 point 1 and `GATE-OD-001-XCODE-CHECK.md:664` now use `--entitlements - --xml`, read stdout only, and fail closed. My six conditions are recorded accurately. The plan also keeps the `CODE_SIGN_INJECT_BASE_ENTITLEMENTS` experiment throw-away and needing approval before any merge. |
| OD2-3 Unicode space at the end of a value | Fixed | `xcode_checks.py:1760` (`[ \t]*$`), `:1768` (`rstrip(" \t")`) and `:1876-1880`: a value that still ends in a non-ASCII space after the trim is S-XC-000. Probes: NBSP before `;`, NBSP after `;`, NBSP then space then `;` then TAB, U+3000 at line end, and U+0085 all give S-XC-000. U+200B is not white space to either side, so both read it the same way (it stays an S-XC-001 shape finding). |
| OD2-4 digest wording | Fixed | The section 2 wording is corrected. `TestChangeSetKeepsOriginalText` (`test_neg_xcode_round12.py:306-316`) checks that change-set text and digests keep the value as written. |
| OD2-5 test gaps | Fixed | `TestNameSettingsAllReaders` (`:319-325`) covers all four name settings, in both readers, with and without the dash. `TestProjectFileSurrogateEscapes` (`:328-335`) covers a lone high surrogate, a lone low surrogate and a pair, in a key and in a value. |

## The changed older test: not a weakening

`Tests/Gate/test_neg_xcode_inputs.py:476-481`: `test_binary_plist_with_a_weakening_entitlement_is_raised` (expected S-XC-004) became `test_binary_plist_entitlements_file_is_refused` (expects S-XC-000). This makes the gate stricter, for three reasons:
1. The test still uses `assertXC`, which requires the run to block (exit 11) with the given code (`test_neg_xcode.py:169-170`).
2. S-XC-004 can be approved by owner digest. S-XC-000 can never be approved: `tooling/spec/gate.py:804` skips approval lookup for S-XC-000. So the same file used to be approvable and now can never pass.
3. The scenario the old test covered (a weakening key inside a binary file) is still tested: `TestBinaryEntitlementsAreRefused.test_the_refusal_is_the_only_finding_even_for_a_weakening_key`. Weakening keys in XML files are still tested by `TestEntitlementFiles.test_more_weakening_entitlements_are_raised`.

The rename in `spec/tests.toml:559` matches. No acceptance criterion was changed.

## Non-blocking notes

- **R2-1 (Low, hardening; same kind as OD2-3).** Non-ASCII spaces are still removed silently in three places: before the key, between the key and `=`, and right after `=` (`_XCC_SETTING`, `xcode_checks.py:1760`, which uses `^\s*`, `\s*` and `=\s*`). Probes `SDKROOT =<NBSP>macosx`, `SDKROOT<NBSP>= macosx` and `<NBSP>SDKROOT = macosx` give no finding. Xcode most likely keeps the NBSP or refuses the line. Either way the result is an unknown SDK name, a build error or an ignored line, not an option or a path. Dash and flag words behind the NBSP are still caught (`PRODUCT_NAME =<NBSP>-Xzz` gives S-XC-000). Suggested fix: use `[ \t]` in all three places, or give S-XC-000 for any non-ASCII Zs character outside a value. Add this to the runner probe already planned for Aravind (`PRODUCT_NAME = Demo<NBSP>`).
- **R2-2 (Info).** With binary entitlements refused, the "sandbox entitlement removed" comparison (`xcode_checks.py:1747-1755`) quietly skips a base file it cannot parse. That now includes a binary base file. It is safe today: the only tracked entitlements-like file is the fixture `Tests/Gate/data/real-project/IYAL.entitlements.txt`, and any binary file would have been S-XC-000 already. Keep in mind if a binary file ever shows up on main.
- **R2-3 (Info, doc).** Plan section 3 still says the entitlements reader uses `plistlib` "(XML or binary)" and that "No code change was needed". The note added at the end of that section points to section 8, but rewording the first sentence would avoid confusion.

## Files
- /home/user/iyal-karthik-od2/tooling/spec/xcode_checks.py (1706-1709, 1747-1755, 1760, 1768, 1876-1880)
- /home/user/iyal-karthik-od2/tooling/spec/gate.py (804)
- /home/user/iyal-karthik-od2/Tests/Gate/test_neg_xcode_round12.py (231-335)
- /home/user/iyal-karthik-od2/Tests/Gate/test_neg_xcode_inputs.py (476-481)
- /home/user/iyal-karthik-od2/implementation/audit/GATE-OD-002-PLAN.md (sections 2, 3, 5, 8)
- /home/user/iyal-karthik-od2/implementation/audit/GATE-OD-001-XCODE-CHECK.md (628-640, 664)
