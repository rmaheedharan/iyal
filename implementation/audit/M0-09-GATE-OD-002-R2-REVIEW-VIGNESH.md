# M0-09 GATE-OD-002 round 2 re-review (Vignesh)

_Recorded by Arul (team lead) word for word from Vignesh's report; his reviewer tools are read-only._

**Scope:** commit ac03915 on `m0/gate-od-002`, on top of 210d25a. Diff reviewed: `git diff 210d25a..ac03915`, in worktree `/home/user/iyal-karthik-od2`.
**IDs:** ENG-BOOT-004, ENG-BOOT-007, GATE-NEG-XCODE-014, XC-REAL-001.
**Inputs:** my round-1 findings (F-1, F-2, F-3, T-1), Yazhini's OD2-1, and `implementation/audit/GATE-OD-002-PLAN.md` section 8.

## Verdict: APPROVE WITH NOTES

All round-1 findings and OD2-1 are fixed, and each fix is proven by a test that fails when the fix is removed. The renamed older test is sound. `spec/tests.toml` is consistent. I have one new Minor, non-blocking note (N2-1).

## Evidence

- These tests pass in the worktree:
  - `test_neg_xcode_round12`
  - `test_meta`
  - `test_neg_xcode_inputs.TestEntitlementFiles`
  - `test_neg_xcode_round7`, `test_neg_xcode_round8` and `test_neg_xcode_round11` (rounds 7 and 8 include the 17-finding real-project fixture of XC-REAL-001)
  - `test_neg_xcode_approvals`
- I did not run the full `Tests/Gate` suite this round. The full-suite count still has to come from the gate run.
- The worktree is clean (`git status` is empty). I did not edit it. All mutations ran on a scratch copy made with `git archive ac03915`, at `/tmp/claude-0/s/254805954062/scratchpad/r2`.
- `spec/approvals.toml` and `spec/decisions.toml` are not in the diff, so no approval digest changes.

### Mutation results (test_neg_xcode_round12 on the scratch copy)

| Mutation | Result |
|---|---|
| A: `_ent_dict` reads binary plists again (`plistlib.loads(raw)`) | 7 failures (`TestBinaryEntitlementsAreRefused`: 6 subtests and the weakening-key test) |
| B: Unicode-space rule switched off | 5 failures (`test_a_unicode_space_at_the_end_of_a_value_is_S_XC_000`) |
| C: `xcc_trim` uses `rstrip()` again | 5 failures (the trim test and 4 Unicode-space subtests) |
| D: `_XCC_SETTING` ends in `\s*$` again | 1 failure (the `SWIFT_VERSION = 5.0<NBSP>` case without `;`) |
| E: my round-1 M4 (change-set lines use `xcc_trim`) | 1 failure (`TestChangeSetKeepsOriginalText`) |

## Round-1 findings: status

- **F-1: resolved.**
  - `xcc_trim` (`tooling/spec/xcode_checks.py:1768`) uses `rstrip(" \t")`, and `_XCC_SETTING` (`:1760`) ends in `[ \t]*$`.
  - A value that still ends in a non-ASCII space after the trim is S-XC-000 (`:1876-1880`).
  - Checked by hand: `SDKROOT = macosx<NBSP>;`, `SDKROOT = macosx<NBSP> ;`, `PRODUCT_NAME = Demo <NBSP>` and `X_NOTE = a<NBSP> // c` all give S-XC-000.
  - `Demo<NBSP>;;` gives S-XC-001 (not clean). `Demo<U+200B>;` gives S-XC-001, because U+200B is not a space. That case is Yazhini's separate hardening note.
- **F-2: resolved.** Plan section 5 no longer asks the owner about read-write. It says read-write is approved under XC-REAL-001 and asks Aravind a clarity question. My section-6 points are in the proposal: `--xml`, compare against source plus an allow-list, release candidate only in trusted `release` mode, ad-hoc signing is never evidence, and the inject-base experiment needs a new approval.
- **F-3: resolved.** The new "GATE-OD-002" section in `GATE-OD-001-XCODE-CHECK.md` (`:628-640`) records:
  - R11-1 answered;
  - the space-and-tab trim and the S-XC-000 rule;
  - tracked-line selection uses the trimmed value, while line text and digests keep the original;
  - binary entitlements files are refused;
  - the timers.
- **T-1: resolved.** `TestChangeSetKeepsOriginalText` fails under M4 (mutation E).

## Yazhini OD2-1 (binary entitlements): resolved

- `_ent_dict` (`xcode_checks.py:1705-1709`) raises `ParseError` for a `bplist00` header, also after leading white space. `scan_entitlements` turns that into S-XC-000.
- An XML file with the same content is still read (`test_an_xml_file_with_the_same_content_is_still_read`).
- The hand-made binary plists are checked with `plistlib.loads` to be real binary plists, so the test is not just refusing garbage.
- **Base side:** if the base file is binary, the "sandbox entitlement removed" comparison cannot read it, and its `except` skips the comparison (`:1749-1755`). This does not matter in practice: a binary base file can no longer pass the gate, and no binary entitlements file exists in the repository.

## Question 1: is the renamed `test_neg_xcode_inputs.TestEntitlementFiles` test sound?

**Yes. It is a strengthening, not a weakening.**

- The old test `test_binary_plist_with_a_weakening_entitlement_is_raised` expected S-XC-004 for a binary file holding `get-task-allow`. It is now `test_binary_plist_entitlements_file_is_refused`, expecting S-XC-000 (`Tests/Gate/test_neg_xcode_inputs.py:476-481`).
- S-XC-004 is an approvable code. S-XC-000 can never be approved: `tooling/spec/gate.py:804` sets `aid = None if f.code == "S-XC-000"`, and line 810 also skips S-XC-000. So the file was blocking before and is still blocking, but the owner can no longer approve it.
- The old test only proved that binary content reached the weakening-key rule. That path no longer exists, because every binary file is refused before any key is read.
- Weakening-key detection for XML files is still covered by `test_more_weakening_entitlements_are_raised` and the round-12 tests.
- The new `test_the_refusal_is_the_only_finding_even_for_a_weakening_key` pins the new behaviour directly.
- The test still runs through the full gate (`sb.run(["static", ...])`) and passes.
- The change is recorded in plan section 8 and in an in-test comment.
- No acceptance criterion is involved: this is a gate test expectation, and the rule became stricter.

## Question 2: is spec/tests.toml still consistent?

**Yes.**

- I loaded both test modules and compared them with their `spec/tests.toml` entries:
  - `test_neg_xcode_round12`: no case missing, none extra, no duplicates.
  - `test_neg_xcode_inputs`: no case missing, none extra, no duplicates. The renamed case replaces the old one on the same line (`spec/tests.toml:559`).
- The 9 new round-12 cases match the 9 new test methods.
- `test_meta` passes.
- Only `cases` lists changed.

## New note

### N2-1 (Minor, non-blocking): Unicode space at the start of a value, or between the key and `=`, is still removed silently

- **Where:** `tooling/spec/xcode_checks.py:1760`, `_XCC_SETTING`. These parts still use `\s*`: `^\s*`, `\s*` before the condition and `=`, and `=\s*`.
- **Evidence:**
  - `SDKROOT = <NBSP>macosx` gives no finding.
  - `PRODUCT_NAME = <NBSP>Demo` gives no finding.
  - `PRODUCT_NAME<NBSP>= Demo` gives no finding.
  - If Xcode trims only space and tab, it would read `<NBSP>macosx` (a broken SDK name) or fail to read the line.
- **Impact:** low. Only white-space-like characters are removed, and every danger rule still reads the rest of the value. `= <NBSP>-Xzz` is still blocked. Xcode would also not see `<NBSP>-Xzz` as an option, because the first word does not start with `-`. So nothing dangerous gets through. The only problem is that this does not match the new end-of-value rule.
- **Suggested correction (later round):** use `[ \t]*` in those places, or apply the same S-XC-000 rule to a value that starts with a non-ASCII space. Add `SDKROOT = <NBSP>macosx` to the same runner probe as `PRODUCT_NAME = Demo<NBSP>`.

### Minor observations (no action needed)

- `TestProjectFileSurrogateEscapes` accepts S-XC-001 or S-XC-000. A valid surrogate pair (`\UD83D\UDE00`) decodes to an emoji, and S-XC-001 (approvable) is a reasonable result for that. The test proves the escapes are never clean and never crash, which is what it claims.
- Plan section 3 still says the entitlements reader accepts "XML or binary". The round-2 sentence added right after it corrects this, so it is acceptable.

## Summary for the developer and Arul

- **Ready to merge once the canonical gate run passes** and the full-suite count is recorded.
- **Optional for a later round:** N2-1.

**Relevant files:**
- `/home/user/iyal-karthik-od2/tooling/spec/xcode_checks.py`
- `/home/user/iyal-karthik-od2/tooling/spec/gate.py`
- `/home/user/iyal-karthik-od2/Tests/Gate/test_neg_xcode_round12.py`
- `/home/user/iyal-karthik-od2/Tests/Gate/test_neg_xcode_inputs.py`
- `/home/user/iyal-karthik-od2/spec/tests.toml`
- `/home/user/iyal-karthik-od2/implementation/audit/GATE-OD-002-PLAN.md`
- `/home/user/iyal-karthik-od2/implementation/audit/GATE-OD-001-XCODE-CHECK.md`
