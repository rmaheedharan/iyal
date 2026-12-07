# GATE-OD-001 round 5 review (Vignesh)

- Reviewer: Vignesh (independent, read-only)
- Branch: m0/gate-od-001 at 522cc5296f739082dec25561d6f92addec54a39e, compared with 8c56393
- Date: 2026-12-07
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R5-PRIVATE-VIGNESH.md` (DOC-SEC-001)

**Test evidence:** `test_neg_xcode*.py` ran 290 tests, all OK. `test_meta.py` ran 5 tests, all OK. I also ran my own probes against the scan functions and against the real project file from origin/m0/xcode-ci-f. I ran code only in a temporary worktree, which I have removed.

## Verdict: CHANGES REQUIRED

Most of the round-5 claims hold. N1 is not fully closed. The allowed Mach-O path tokens (`@rpath/`, `@executable_path/`, `@loader_path/`) can still be a way to load a response file. This happens in two places: inside the comma-list exception, and through ordinary path settings that the gate does not check. There is one blocking finding (F1).

## Status of each claim

| # | Claim | Status |
|---|---|---|
| 1 | `@` and `--config` rules, plus the rpath exception | PARTLY. `--config` is closed. Plain `@` words and comma parts are closed. Case changes, spaces, separate `-Xlinker` words and empty comma parts fail closed. The exception itself is unsafe: see F1. |
| 2 | Tool-path settings; setting SRCROOT/PROJECT_DIR gives S-XC-000 | PARTLY. There is a second way to change what these variables mean: see F2. |
| 3 | Per-file flags outside buildSettings | VERIFIED. Lists of dictionaries are not walked; no known Xcode format puts flags there today. |
| 4 | Substring matching, quotes stripped | VERIFIED. No false positives on a normal project. |
| 5 | xcconfig order | VERIFIED. N3 is closed. |
| 6 | Status allow-list | VERIFIED for the text after ACCEPTED. The parenthesised note is still checked against a banned-word list: see F4. |
| 7 | Absolute or `~` baseConfigurationReference | VERIFIED |
| 8 | Escaping non-printable characters | VERIFIED |
| 9 | `_toml_quote` surrogates; parent map built once | VERIFIED |
| 10 | CODEOWNERS tests; CODEOWNERS-004 | VERIFIED. The decision-log rows are only on m0/readiness-audit (fails closed; see F5). |

## Findings

**F1. MAJOR, blocking. The allowed Mach-O path tokens can still load a response file.** (xcode_checks.py: `_MACHO_OPTS` / `_MACHO_TOKEN`, the exception in `checked_problems`, `is_checked_key`; XC-EXC-001, round-4 N1)

- (a) The exception checks only the text of the comma part before the token, not whether that part is really in an option position. Some comma lists leave the token as a standalone linker argument. Also, response-file expansion in LLVM-style tools does not depend on position. The exception is only safe if Apple's `ld` never expands `@file`, and that is not confirmed.
- (b) Ordinary runpath and install-name settings normally hold these tokens. Xcode passes them to the clang driver as separate arguments, and the driver expands an `@` argument when a file of that name exists. These settings are not checked keys, so the gate reports nothing while a repository file supplies options.

Required fix:
- In every build setting, treat a word, list element or comma part that starts with `@` as S-XC-000, except the three Mach-O tokens.
- Allow those tokens only when no directory named `rpath`, `executable_path` or `loader_path` exists under any project or xcconfig directory (otherwise S-XC-000). Or drop the comma-list exception entirely.
- Add tests for the private bypass forms in pbxproj and xcconfig.
- Confirm on the GitHub-hosted macOS runner with a planted file and `clang -###` or a real link step.

**F2. MINOR. `projectDirPath` / `projectRoot` in PBXProject are not checked.** They change what SRCROOT/PROJECT_DIR mean, and where entitlements and base configurations are resolved. Fix: S-XC-000 unless both are empty (or at least a change finding plus value rules). Add a test.

**F3. MINOR (noise). `SDKROOT` is change-detected.** `SDKROOT = macosx` in an xcconfig needs a standing approval, and every new project gets an S-XC-001 finding. Consider allowing plain SDK names.

**F4. MINOR. The Status note is a banned-word list, not an allow-list.** Some notes that describe a reversal still count as ACCEPTED. The log is code-owned, so the risk is low. Option: allow only owner/date notes, or extend the banned list.

**F5. NOTE.** CODEOWNERS-002/003/004 log rows must land on the base before this branch's approvals can cite them (fails closed).

**F6. NOTE.** The "to confirm on the runner" list should name clang driver `@` expansion after `-Xlinker`, not only `-Wl,`.

## What is not broken

The changed tests are stricter, not weaker. No false positives on a normal Xcode project (`$(inherited)`, `-ObjC`, `-D DEBUG`, runpath settings, bundle IDs).
