# GATE-OD-001 round 12 check (Vignesh)

- Reviewer: Vignesh (independent, read-only)
- Branch: m0/gate-od-001 at 03d385db8a4dc8de01eab5aa65698268633c127c, compared with bb5bb60
- Date: 2026-12-08
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R12-PRIVATE-VIGNESH.md` (DOC-SEC-001)

## Verdict: APPROVE

R11-1 and R11-2 are closed for every string in both private notes. The trim does not let a value be judged on one form and approved on another. No new false positives; the real-project fixture is unchanged. One minor documentation note.

**What I ran:** temporary worktrees at 03d385d and bb5bb60 (removed). Rounds 4, 6, 10, 11, 12, `test_neg_xcode`, `test_neg_xcode_approvals`, `test_meta`: 192 tests OK. Rounds 7 and 8 (including the real-project test): 85 tests OK.

## Findings
1. **R11-1 (list value for PRODUCT_NAME/TARGET_NAME): CLOSED**, including condition and lower-case keys. Lists for other settings are still clean.
2. **R11-2 (trailing `;` in xcconfig): CLOSED.** A double `;` still gives S-XC-001 only, which matches Xcode removing one.
3. **Trim consistency: no new mismatch.** The trimmed value is derived only from the original; the digest uses the original line, so an approval of the original also fixes the trimmed form. The state code checks both forms; if they disagree the result is a finding. Change tracking uses the original form; no allowed shape accepts `;`. Danger uses the trimmed form, change uses the stricter original — they can only disagree in the safe direction. Digests for a set of existing values are byte-identical between bb5bb60 and 03d385d, so no existing approval changes. The only changed result: an entitlements path ending in `;` moves from S-XC-000 to S-XC-004 (approval needed), which matches Xcode; entitlements files are scanned by file name.
4. **False positives:** none new.
5. **Real-project fixture:** no diff; 17 vs empty, 0 vs itself.

## Minor, non-blocking
**N12-1 (documentation accuracy; pre-existing behaviour).** The audit note says the `;` is removed before all value checks, but the allow-list shape check in change tracking and the plain-SDK check still read the original value. So a few normal values ending in `;` give an approvable S-XC-001 where the same value without `;` is clean. Fail-closed, not a regression. Fix: (a) correct the wording now, or (b) later use the trimmed value for the shape and plain-SDK checks only, keeping the original for change sets and digests.

The runner question (does Xcode remove exactly one `;` and the white space before it?) is the right check and does not block this round.
