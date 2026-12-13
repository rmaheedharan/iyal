# GATE-OD-001 round 8 security review (Yazhini)

- Reviewer: Yazhini (independent, read-only)
- Branch: m0/gate-od-001 at c5bda6be60b845aee76dc31faf2b9b66bbed9d57, compared with 6141c2e
- Date: 2026-12-08
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R8-PRIVATE-YAZHINI.md` (DOC-SEC-001)

## Verdict: APPROVE

No item is blocking. R8-1 should be fixed before merge. The other items are hardening or notes. Nothing here is an exploit I could show.

## Evidence
- Full suite (canonical runner): 767 tests, OK (820 s). `test_neg_xcode_round8` + `test_meta`: 40 tests, OK.
- Direct `scan()` probes in both file types, on the real-project fixture, and the Swift Build xcspec files.
- Real project: 17 findings vs empty base (7 S-XC-001, 8 S-XC-003, 2 S-XC-004), none S-XC-000; none vs itself; a hostile target name gives S-XC-000 + S-XC-001.
- Older test changes are stricter, not weaker.

## Status of round-7 items

| Item | Status |
|---|---|
| R7-1 | CLOSED |
| R7-2 | CLOSED (all strings S-XC-000 in 7 settings, both file types) |
| R7-3 | CLOSED (linear) |
| R7-4 (a)(b)(c) | CLOSED |
| R7-5 runner questions | On the runner list |
| Vignesh R7-3/4/5 | CLOSED |

## Performance (inputs just under 8 MiB, both file types)
Nested or unclosed references about 1 s; closers, `$` runs, plain text 1–2 s; space-separated words 3–6 s; many lines at the 256-reference or depth-8 limit 11–12 s (slowest, under the 15 s test bound); 40,000 targets 2–3 s. Limits are exact (256 clean, 257 S-XC-000; depth 8 clean, depth 9 S-XC-000).

## Bypass attempts that held
Escaped or odd-space target names; control characters; non-string names; legacy and aggregate targets (name checked, code-object changes S-XC-001); operator forms; decoded escapes in pbxproj values; empty, odd-root, non-dictionary, duplicate-key, over-deep and oversized files (all S-XC-000); log output is escaped by `_printable()`.

## Findings

**R8-1 MINOR, fix before merge. An object whose `isa` is missing, not a string, or misspelled is skipped with no finding.** (`Model.__init__`, `target_names`, `link_records`) A configuration with such an `isa` loses all its setting checks; a target loses its name and link checks. Old code; probably not exploitable because Xcode should refuse unknown classes, but not confirmed. Fix: S-XC-000 when any object lacks a string `isa`, a configuration-list id is not an XCBuildConfiguration, a project `targets` id is not one of the three target types, or any object holding `buildSettings` is not an XCBuildConfiguration. Tests; add to the runner list.

**R8-2 MINOR, hardening. A hex data literal `<...>` is read as ordinary text** (at most S-XC-001). Xcode does not write data literals in project files. Make it S-XC-000.

**R8-3 MINOR, hardening. The control-character rule for decoded pbxproj values covers only C0 and DEL.** Treat every `Cc`, `Zl` and `Zp` character in a decoded value as S-XC-000, matching xcconfig.

**R8-4 NOTE, hardening. Overriding built-in name settings with an option word gives only S-XC-001** (target name, executable and wrapper names, prefixes and suffixes). Suggested: apply the target-name danger rule at least to `TARGET_NAME`, which reaches the asset catalog compiler as a separate argument. (Same as Vignesh R8-3.)

**R8-5 NOTE, scope.** Scheme buildable/blueprint names and the product reference path are not checked; scheme command-line arguments and custom LLDB init files are not tracked. As far as the xcspec files show, the names do not reach a tool command line. Add to runner item 3 and review in a later round.

## Owner question (unchanged)
Bare `@rpath` in DYLIB_INSTALL_NAME_BASE: keep S-XC-000 until M1.
