# GATE-OD-001 round 12 security check (Yazhini)

- Reviewer: Yazhini (independent, read-only; security, data integrity, performance)
- Branch: m0/gate-od-001 at 03d385db8a4dc8de01eab5aa65698268633c127c, compared with bb5bb60
- Date: 2026-12-08
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R12-PRIVATE-YAZHINI.md` (DOC-SEC-001)

## Verdict: APPROVE

There are 3 non-blocking notes. None can be exploited, and none is new in round 12.

## What changed (`tooling/spec/xcode_checks.py`)
- `checked_problems` reports any list value for PRODUCT_NAME or TARGET_NAME as S-XC-000. This includes keys with a condition.
- `scan_xcconfig` builds a trimmed value: one trailing `;` and the white space before it are removed. `checked_problems` and the entitlements-path check use the trimmed value. The state code checks both forms. Digests and the change lines still use the original value.

## Findings
1. **R11-1 (a list value in a project file): CLOSED.** Every reviewer string gives S-XC-000, and so do the extra forms. Plain string names are still clean. Lists for other settings are not newly blocked.
2. **R11-2 (trailing `;` in an xcconfig): CLOSED.** Every reviewer string gives S-XC-000, with or without a setting that uses it. This includes CRLF line ends. A double `;` is not trimmed twice, which matches Xcode.
3. **Trim order, checked against the gate code:**
   1. The `//` comment is cut first.
   2. Trailing white space is removed.
   3. One `;` is removed, then the white space before it.

   `;` inside quotes: only the last character is looked at, as in Xcode's xcconfig reader, which does not know about quotes. A lone CR is already rejected. `/* */` is not a comment in an xcconfig, and the gate fails closed on it.
4. **Xcode behaviour, assumed and not confirmed here.** Xcode removes trailing white space and then one `;`. If Xcode keeps the white space before the `;`, the gate's rule is the stricter one, so either way it fails closed. This goes to the runner question list.
5. **False positives:** none new. Normal values ending in `;` stay clean. Watched keys keep the same state code. One finding changed: a quoted SDKROOT value ending in `;` moves from S-XC-000 to an S-XC-001 state finding. That matches what the gate already gives for the same value without `;`, and it still needs approval.
6. **Digests:** they keep the original text, so old approvals stay valid.
7. **Performance:** no change. An xcconfig with 20,000 lines took 1.52 s at R11 and 1.57 s at R12. Very long white-space or `;` lines take 0.15 s or less.
8. **Tests:** `test_neg_xcode_round12` passed 11 of 11. All `test_neg_xcode_round*` modules passed 319 tests. The full `Tests/Gate` discover run exited 0.

## Non-blocking notes
- **N1 (assumed; existed before round 12):** the gate counts Unicode spaces (for example NBSP) as white space. Xcode most likely counts only space and tab. The values this lets through can differ only by NBSP and `;`. They cannot make an option, a path or an empty name, and a new line still gets an S-XC-001 change finding.
- **N2 (confirmed; false positive; existed before):** `SDKROOT = macosx;` gets an S-XC-001 state finding on every run, while the same value without `;` gets none. It fails closed and can be approved by digest. Later, use only the trimmed value for the plain-SDK check. This is the same fix as Vignesh's N12-1 (b).
- **N3 (assumed):** it is not checked whether newer Xcode accepts a `\` line continuation in an xcconfig. The gate already fails closed on a trailing `\`.
