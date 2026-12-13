# GATE-OD-001 round 9 security review (Yazhini)

- Reviewer: Yazhini (independent, read-only)
- Branch: m0/gate-od-001 at bbb1c2a08a2fec7c56262988f3b238df49cec42a, compared with c5bda6b
- Date: 2026-12-08
- IDs: GATE-OD-001, XC-ALLOW-001, GATE-NEG-XCODE-011
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R9-PRIVATE-YAZHINI.md` (DOC-SEC-001)

## Verdict: APPROVE (with non-blocking notes)

All four of my round-8 items now give the results I asked for. None of my bypass attempts on the new rules gave zero findings on input Xcode would accept. Finding R9-1 should be fixed before merge but does not block.

## Evidence
- `test_neg_xcode_round9`, `test_neg_xcode_round8`, `test_meta`: 65 tests, OK. Full-suite count: take from Iniya or CI.
- Direct `scan()` probes on both file types.
- The changed round-8 test checks the changed, new and unchanged cases; it is not weaker. GATE-NEG-XCODE-011 lists all 25 cases.

## Status of round-8 items

| Item | Status |
|---|---|
| R8-1 `isa` checks | CLOSED |
| R8-2 data literal | CLOSED |
| R8-3 Cc/Zl/Zp | CLOSED |
| R8-4 name settings | CLOSED for plain values; gap in R9-1 |
| Vignesh R8-1 | CLOSED |
| Vignesh R8-2 | CLOSED |

## Bypass attempts that held
- Objects reached from other places (odd configuration lists, `buildSettings` in unusual objects, escaped `isa`, old target kinds, targets missing from the `targets` list): S-XC-000 or an existing finding. Configurations are found by their `isa` wherever referenced.
- TAB, LF, CR: S-XC-000 in target names, name settings and enum settings; shape miss in shaped names; split values are checked word by word; xcconfig lone CR and continuation lines are S-XC-000; messages show `\n`.
- New/changed-only rule: no way to reuse an approval found.

## Performance
Unchanged: about 7 MiB in one value takes 0.1–2.2 s; 100,000 xcconfig lines take 2.7 s; new object-kind loops are linear.

## Findings

**R9-1 MINOR, fix before merge (not blocking). A name setting gets past the new danger rule when a reference comes right before the `-`.** (`name_value_danger`) References are replaced by a letter first, so an empty reference followed by an option word gives S-XC-001 only. Fix: also check the form with references removed (as `shape_danger` does); allow a leading reference only for known never-empty names (such as PRODUCT_NAME or TARGET_NAME, which are checked on their own), so `$(PRODUCT_NAME)-helper` stays clean. Tests. (Same as Vignesh R9-1.)

**R9-2 NOTE, hardening. The new `targets` check is skipped when `targets` is not a list, or the root object is not a PBXProject.** Xcode should refuse both. Fix: S-XC-000 in both cases; add to runner item 1.

**R9-3 NOTE, outside round-9 scope. Configuration `name` values are not checked.** `$(CONFIGURATION)` appears only as a path part in the specs and probably comes from the scheme, so this is likely not exploitable. Fix later: apply the target-name danger rule to configuration names and `defaultConfigurationName`. Runner question: does a configuration object name ever become `$(CONFIGURATION)`?

**R9-4 NOTE.** (a) LF and CR stay allowed in non-listed settings (for example path settings); they could split line-based file lists, but still need approval and messages show `\n`. Later: S-XC-000 everywhere except named free-text settings. (b) U+2028/U+2029 in a target name is only a shape miss; consider matching the value rule (same as Vignesh R9-2).

## Owner question (unchanged)
Bare `@rpath` in DYLIB_INSTALL_NAME_BASE: keep S-XC-000 until M1.
