# GATE-OD-001 runner answers

Source: workflow `runner-questions` (`.github/workflows/runner-questions.yml`), not a required check. Runs on `macos-26`,
Xcode 26.6 (build 17F113), `permissions: contents: read`, no secrets, probe inputs and build output in the runner temp dir.
Run 48979073852 on commit 90aa03b (earlier runs 48976486058 and 48977767329 gave the same results for the probes that
did not change). Raw lines carry the prefix `RQ-` in the job log. One line per question:
question | command | observed output | answer.
R6-1b was re-run in run 48984131528 (commit 384f073).

Removal note: `runner-questions.yml` is a temporary probe workflow. It, or at least its `push` trigger, must be removed before
branch m0/xcode-ci-g merges to main, so no dormant macOS job stays (decision: Kaviya/Arul).

Result words: ANSWERED, PARTLY (observed, but not a full proof), NOT TESTED (no command on the runner can show it; reason given).

## Round 6 list (Round 5/6 "To confirm")

- R6-0 Does Xcode honour tool and linker settings, `@file` and `--config` in `-Wl,`? | `xcodebuild -showBuildSettings` and a real scratch build with `-xcconfig` | the settings are read and expanded as text; `-dry-run` is gone (see "Plan item" below) | PARTLY: use a real scratch build, not `-dry-run`.
- R6-1a Does the clang driver expand `@file` after `-Xlinker`? | `clang -### t.c -o a.out -Xlinker @rsp.txt` (rsp.txt holds `-bogus_flag_zzz`) | the `ld` command line contains `-bogus_flag_zzz` (RQ-CLANG-XLINKER: 1 line) | ANSWERED: yes, the clang driver expands `@file` after `-Xlinker`.
- R6-1b Same inside `-Wl,`? | `clang -### t.c -o a.out -Wl,@rsp.txt` | the `ld` line does not contain the expanded flag (RQ-CLANG-WL: 0 lines, run 48984131528, 384f073) | ANSWERED: no. The clang driver does not expand `@file` inside `-Wl,`; it passes `@rsp.txt` on to `ld` (inferred, not logged), and `ld` expands it itself (R6-2). The earlier log line was cut off and showed no marker, so it is not used. The gate must still reject `@` there.
- R6-2 Does Apple `ld` itself expand `@file`? | `ld -r t.o @rsp.txt -o o.o` | `ld: unknown options: -bogus_flag_zzz` (RQ-LD) | ANSWERED: yes, `ld` reads the response file.
- R6-3 Anchor attributes `baseConfigurationReferenceAnchor` and `baseConfigurationReferenceRelativePath`: Xcode versions, resolution | none | not run | NOT TESTED: needs projects written by several Xcode versions; one runner has one Xcode (26.6).
- R6-4 What do `projectDirPath` and `projectRoot` change in Xcode 26? | none | not run | NOT TESTED: needs a hand-built project with different values; no stand-in was made.
- R6-5 Do allow-listed names hold only shaped values; compare with the `.xcspec` files | none | not run | NOT TESTED: a reading task over the Xcode `.xcspec` files, not a runner command.

## Round 7 list

- R7-1 Which allow-listed names reach swiftc as a whole argument and does swiftc expand `@file`? | `swiftc -typecheck m.swift -module-name @srsp.txt`; `swiftc -emit-module ... -module-name bad-name` | `@srsp.txt` as module name: exit 0, no message (RQ-SWIFT-MODULE). `bad-name`: exit 1, `module name "bad-name" is not a valid identifier` (RQ-SWIFT-MODULE-BADNAME). | PARTLY: the `@file` argument was not rejected as a bad identifier while a plain bad name was. The two probes used different modes (`-typecheck` and `-emit-module`), so this does not show whether swiftc expanded the `@file`; not proven. For clang and ld see R6-1 and R6-2. Not tested for actool and codesign.
- R7-2 Base-configuration resolution with custom source trees | none | not run | NOT TESTED: needs a hand-built project.
- R7-3 Are `rfc1034identifier` and `c99extidentifier` the only operator forms needed? | `-showBuildSettings -xcconfig` with `PRODUCT_NAME = a_b__c` | `$(PRODUCT_NAME:rfc1034identifier)` = `a-b--c`; `$(PRODUCT_NAME:c99extidentifier)` = `a_b__c` | PARTLY: both operators work as written; whether a standard new project needs others is not shown.
- R7-4 Does the `.xcspec` default of each allow-listed name match its shape? | none | not run | NOT TESTED: reading task.

## Round 8 list

- R8-1 Does Swift Build split a list setting into words before references are read? | xcconfig `QA = p q`, `QB = $(QA)r $(NOPE)s`, `QLEAD = $(NOPE)-Xzz`, `QEMPTY = $(NOPE)` ; `-showBuildSettings` | `QB = p qr s`, `QLEAD = -Xzz`, an undefined reference expands to nothing; settings that end up empty are not listed | PARTLY: the printed value shows the words after expansion; it does not show the tool argument list. A reference to an undefined or empty name does leave a leading `-Xzz` (so the leading-`-` rule matters).
- R8-2 Does the module name reach swiftc, and is a non-identifier rejected before? | scratch build with `PRODUCT_MODULE_NAME = Mod_x` | build log has `-module-name Mod_x` (RQ-DRY-MODULE); `swiftc` itself rejects `bad-name` (R7-1) | PARTLY: the module name goes to swiftc as a whole argument; rejection of a bad name is done by swiftc, not tested for Xcode's own check.
- R8-3 Does the target name reach actool as `--target-name`? | scratch build with `TARGET_NAME = TargetZed` | no `--target-name` text in the build log (RQ-DRY-TARGETNAME is empty) | PARTLY: not in this project's build (it has no asset catalog step); not shown for a project with one.
- R8-4 Does `rfc1034identifier` turn `_` into `-` and never give an empty part? | `$(PRODUCT_NAME:rfc1034identifier)` with `a_b__c` | `a-b--c` | PARTLY: `_` becomes `-`; two `_` give two `-` (parts are not merged); an empty input (`$(NOPE:rfc1034identifier)`, `$(NOPE)`) gave an empty value that `-showBuildSettings` does not list at all, so the output for empty input was not observed directly.

## Round 9 list

- R9-1 Do tools take a project object with an unknown or missing `isa`? | copy of the project with the first `isa = PBXFileReference;` changed to `isa = PBXUnknownThing;`, then with it removed; `xcodebuild -showBuildSettings` | `unknown class name PBXUnknownThing` exit 74; `missing required key 'isa'` exit 74 (RQ-ISA-UNKNOWN, RQ-ISA-MISSING) | ANSWERED: Xcode refuses both.
- R9-2 Can a build setting override `TARGET_NAME`, and where does it reach a command line? | xcconfig `TARGET_NAME = TargetZed`, scratch build | `TARGET_NAME = TargetZed` is shown by `-showBuildSettings`; the built app became `TargetZed.app` (RQ-TARGETNAME, build tail) | PARTLY: yes, it can be overridden and changes the product path; `--target-name` not seen (see R8-3).
- R9-3 Do scheme names, product reference path, scheme arguments or `customLLDBInitFile` reach a tool command line as text? | scratch build log search for `IYAL.app` / `IYALTests.xctest` | 0 lines (the product was renamed by the override, so this probe is not conclusive) | NOT TESTED properly: needs a build without the `TARGET_NAME` override; not repeated.

## Round 10 / 11 list

- R10-1 Does the configuration name become `$(CONFIGURATION)` as a whole command-line argument? | scratch build `-configuration Release`, search for `Release` as a whole word in the log | 1 line: the `xcodebuild` invocation itself; none of the tool command lines (RQ-DRY-CONFIG-WHOLE-ARG) | PARTLY: no tool in this project's build gets it as a whole argument; other projects and tools not tested.
- R11-1 Does Xcode remove exactly one trailing `;` (and white space before it) from an xcconfig value? | `PRODUCT_NAME = Demo;`, `Demo ;`, `Demo;;` ; `-showBuildSettings -xcconfig` (near line 620 of the check document) | `Demo`, `Demo`, `Demo;` (RQ-SEMI) | ANSWERED: exactly one `;` is removed, with the white space before it; a second `;` stays.

## Plist and entitlements (near line 643 of the check document)

- P-1 Escape rules of the Apple old-style plist reader | `plutil -convert json` on `{ a = "x\Uzzzz"; b = "q\"r"; c = "t\tz"; d = "bs\\"; e = "\101"; f = "nl\nx"; g = "u\U0041"; h = "bad\qq"; i = "x\U00"; }` | `a` -> `x\u0000zzzz` (bad `\U` gives NUL, the digits stay); `b` -> `q"r`; `c` -> tab; `d` -> `bs\`; `e` -> `A` (octal `\101`); `f` -> newline; `g` -> `uA` (`\U0041`); `h` -> `badqq` (unknown escape: the backslash is dropped); `i` -> `x\u0000` (RQ-PLIST-JSON, RQ-PLIST-ONE) | ANSWERED: `\U`+4 hex and `\NNN` octal are decoded, `\n \t \" \\` are decoded, an unknown escape drops the backslash, a malformed `\U` becomes NUL. A scanner that treats `\` + any char as inert text is therefore wrong for `\U`, octal and unknown escapes.
- P-2 `codesign -d --entitlements` on a signed stand-in | `codesign -s - -f -o runtime --entitlements e.entitlements signed` then `codesign -d --entitlements :- signed` | prints the XML plist with `com.apple.security.app-sandbox` = true; flags `0x10002(adhoc,runtime)`; a warning that `:` in the path is deprecated (RQ-CODESIGN-ENT, RQ-CODESIGN-FLAGS) | ANSWERED: works; use `codesign -d --entitlements - --xml <path>` in the CI step and read stdout only (without `--xml`, current codesign prints a text dump, not a plist; without the colon avoids the deprecation warning). The `runtime` flag is shown by `codesign -dv --verbose=4`.
- P-3 Do `ENABLE_APP_SANDBOX` and `ENABLE_USER_SELECTED_FILES` become entitlements at signing time? | scratch build with `ENABLE_APP_SANDBOX=YES ENABLE_USER_SELECTED_FILES=readonly CODE_SIGN_IDENTITY=-`, then `codesign -d --entitlements -` on the product | the signed app has `app-sandbox` = true, `files.user-selected.read-only` = true, `files.user-selected.read-write` = true, `get-task-allow` = true; Xcode wrote `DerivedSources/Entitlements.plist` (RQ-BUILD-SANDBOX-ENT) | ANSWERED: yes, build settings become entitlements. Note: `read-write` appeared although the command line said `readonly`. It comes from the project's own entitlements file `Apps/macOS/IYAL/IYAL.entitlements:7`, set as CODE_SIGN_ENTITLEMENTS (`project.pbxproj:317`, `:334`); it is owner-approved under XC-REAL-001. `get-task-allow` is present in a Release build signed ad hoc, so the distribution check must reject it explicitly.

## Plan item (not a numbered question)

- X-1 `xcodebuild -dry-run` | `xcodebuild ... -dry-run build` | `error: option '-dry-run' is no longer supported`, exit 64 | ANSWERED (run 48977767329, 62109c8): do not rely on `-dry-run` in Xcode 26.6; the check document items that name it should say "scratch build" instead.
