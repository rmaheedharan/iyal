# GATE-OD-001 round 6 security re-review (Yazhini)

- Reviewer: Yazhini (independent, read-only)
- Branch: m0/gate-od-001 at 5505c3fca7a9ce799eb9ac6d44b0f53298acd2ef, compared with 522cc52
- Date: 2026-12-08
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R6-PRIVATE-YAZHINI.md` (DOC-SEC-001)

**Evidence:** test_neg_xcode_round4/5/6 and test_meta (130 tests) pass in a temporary detached worktree, since removed. Scanner probes, Swift Build xcspec files, local `swiftc -###`.

## Verdict: CHANGES REQUIRED

The allow-list works for setting names: every R5-1 name now gives S-XC-001 in both file types, with conditions and in lower case. But the allow-list judges only the name, and the value rules can be avoided: a value that starts with a variable reference that expands to nothing hides an `@`, quote or `--config` word from the rules. At least two allow-listed settings reach the Swift compiler as a whole argument, so a project change can load a compiler plugin from a repository file with no finding. The token-directory rule can be bypassed with a symlink.

## Status of round-5 items

| Item | Status |
|---|---|
| R5-1 tool/library names | CLOSED for names; values of allowed names not limited (R6-1). |
| R5-2 anchor attributes, known-key rule | Mostly closed; outside paths via custom source trees or variables are only S-XC-003 (R6-3). |
| R5-3 `@` everywhere, token directories | PARTLY (R6-1, R6-2). Tracked-path basis is acceptable once symlinks count. |
| R5-4 performance, 8 MiB limit | xcconfig CLOSED; new quadratic path in base-configuration resolution (R6-5). |
| R5-5 | CLOSED |
| R5-6 | CLOSED |
| R5-7 | CLOSED |

## Fail-closed checks that hold
Duplicate pbxproj keys (also after escape decoding); xcconfig continuation; odd `#include` forms; repeated or reordered xcconfig lines; conditions with spaces; case-insensitive allow-list.

## Findings

**R6-1 HIGH, blocking. A variable reference avoids the S-XC-000 value rules; on some allow-listed settings this runs code at build time with no finding.** (`checked_problems`, `_word_problems`, `ALLOWED_SETTINGS`, `needs_change`)
- Word rules look at raw text; a word starting with a variable reference or operator is not checked. The foreign-variable rule does not cover allow-listed names.
- One allow-listed setting is a standalone swiftc argument for unknown values; another reaches swiftc as an option value. swift-driver expands `@file` in both positions.
- The first setting also accepts one free compiler argument (search path, library, VFS and similar).
- Required fix: (1) a value rule for every allow-listed name (enumeration, version pattern, identifier pattern, or a short list of variable forms); otherwise not allow-listed or S-XC-000; (2) in every setting, apply `@`/quote/`--config` rules as if any reference could be empty; a non-leading `@` (other than a leading Mach-O token) and any variable operator form are S-XC-000; (3) tests in both file types; (4) runner confirmation.

**R6-2 MEDIUM-HIGH, blocking. The token-directory rule misses a tracked symlink.** (`macho_dir_present`) Fix: count every segment including the last; allow Mach-O tokens only in the settings that need them (runpath, install name, install-name base, OTHER_LDFLAGS); tests.

**R6-3 MEDIUM, blocking. A base configuration outside the repository is S-XC-003, not S-XC-000.** (`_resolve_base_config`) Source-tree names with digits or variables, and `$(...)` in group or relative paths, slip through. Fix: accept only `<group>` and `SOURCE_ROOT` on the chain; `$` in any path part is S-XC-000; preferably S-XC-000 when the resolved path is not a tracked `.xcconfig`; apply to both reference forms.

**R6-4 MEDIUM, blocking (or owner decision). Two signing settings are on the allow-list** (team and provisioning profile). Fix: remove them and give S-XC-003, like CODE_SIGN_IDENTITY and CODE_SIGN_STYLE.

**R6-5 LOW, fix before merge. Base-configuration path resolution is quadratic** (deep group chain × many configurations: minutes; tens of minutes near 8 MiB). Fix: cache `resolve_path` per object or limit chain depth (S-XC-000 beyond e.g. 64); timing test.

**R6-6 LOW, hardening.** (a) pbxproj setting keys are not shape-checked; text after a condition still counts as the allowed name. Fix: S-XC-000 for keys not matching `^[A-Za-z_][A-Za-z0-9_]*(\[[^\]\n]*\])*$`. (b) pbxproj state checks for runtime exceptions and sandbox are case-sensitive while xcconfig is not; make both the same.

**Note.** Cross-project references to an `.xcodeproj` outside the repository are not checked. Consider S-XC-001 for new references and S-XC-000 for outside paths.

## On the foreign-variable rule
Applying it to every setting would block normal values. The middle path in R6-1 (value rules for allowed names; word rules that assume any reference may be empty) keeps normal projects clean and closes the gap.

## Process
- XC-ALLOW-001 and CODEOWNERS-004 log rows are only on m0/readiness-audit (fails closed until merged).
- Runner list should add swift-driver `@file` expansion of a whole argument from a build setting, and base-configuration resolution with custom source trees.
