# GATE-OD-001 round 5 security re-review (Yazhini)

- Reviewer: Yazhini (independent, read-only)
- Branch: m0/gate-od-001 at 522cc5296f739082dec25561d6f92addec54a39e, compared with 8c56393
- Date: 2026-12-07
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R5-PRIVATE-YAZHINI.md` (DOC-SEC-001)

**Tests:** all 642 gate tests pass (771 s), run in a temporary detached worktree that I removed afterwards. I probed the scanner directly. Spec evidence comes from the Swift Build resources and the `swift-build` binary shipped with the Linux Swift toolchain.

## Verdict: CHANGES REQUIRED

Round 5 fixes what I asked for in round 4. CODEOWNERS-004 (code-owning `**/*.pbxproj`) is an important new control, but it only protects merges to main. On pull-request branches before review, and on integration branches, the gate is still the only automated control. There I found three ways to run code at build time that the gate does not report (R5-1 to R5-3). I found no way to self-approve, reuse an approval, or make the gate fail open.

## Status of round-4 items

| Item | Status |
|---|---|
| N1 tool-path settings | PARTLY CLOSED. Listed names are covered in both file types, with conditional keys and case-insensitive names. Other tool and library settings exist (R5-1). |
| N2 per-file flags | CLOSED |
| N3 substring matching | CLOSED |
| N4 Status rule | Text after ACCEPTED CLOSED; the bracketed note is still a blocklist (R5-6). |
| N5 absolute or `~` paths below a group | CLOSED |
| N6 control characters in logs | CLOSED |
| N7 xcconfig line order | CLOSED, but slower (R5-4) |
| Parent map once; CODEOWNERS tests | OK |
| Rpath exception | Correctly limited in the comma list; remaining risk in R5-3. |

## New findings

**R5-1 HIGH, blocking. More build settings choose a tool, a compiler launcher or a loaded library, and the gate reports nothing.** (`xcode_checks.py`, `is_tool_key`)
- The clearest case is the compiler launcher setting, which Apple documents as running a program in front of every C-family compile. Others are library-path settings (explicit-modules libclang, compilation-cache plugin, index store), developer bin directories, the `SWIFTC_` resource directory variant, Interface Builder compiler plugin settings, the stdlib-tool toolchains setting and the Objective-C/C++ compiler settings.
- Required fix: treat as change-detected and checked any name that contains LAUNCHER, EXEC, TOOL, LINKER, PLUGIN, TOOLCHAIN, LIBCLANG, BIN_DIR, RESOURCE_DIR, LIBRARY_PATH or ends in `_LIB`, plus the exact names CC, CPLUSPLUS, OBJCC, OBJCPLUSPLUS, CXX, CPP, LD, LDPLUSPLUS, LIBTOOL, SHELL, JAVA_COMPILER, DEFAULT_COMPILER, GCC_VERSION. Add tests in both file types.
- For the product owner to decide: replace the blocklist with an allow-list of setting names that may change without approval.

**R5-2 HIGH, blocking. A build configuration can choose its xcconfig in a second way that the gate never reads.** Newer Xcode formats can refer to an xcconfig through an anchor group plus a relative path. That file can have any name, be outside the repository, or be absolute; it is never scanned and not code-owned.
- Required fix: resolve these attributes like `baseConfigurationReference` (S-XC-003 when changed; S-XC-000 when outside the repository or not `.xcconfig`). Better: allow only known XCBuildConfiguration keys; any other key is S-XC-000.
- Confirm on the GitHub-hosted macOS runner; fail closed regardless.

**R5-3 MEDIUM-HIGH, blocking. Settings that Xcode passes to the linker as separate arguments are not checked for `@` response-file words.** The clang driver expands `@file` wherever it appears when the file exists, so such a value plus a committed file injects driver options. This includes the three allowed Mach-O tokens.
- Required fix: in every build setting, in both file types, a word or comma part starting with `@` is S-XC-000, except the three Mach-O tokens; and S-XC-000 if the snapshot has any directory named exactly `rpath`, `executable_path` or `loader_path`. Add tests.
- Confirm on the runner: the link step's working directory and that the expansion happens.
- (Same issue as Vignesh F1.)

**R5-4 LOW, fix before merge. The xcconfig order check is quadratic.** A 40,000-line xcconfig takes about 119 s (0.4 s at round 4). It fails closed but can stall hooks and CI. Fix: build the sets once; consider a size limit that gives S-XC-000.

**R5-5 LOW. `projectDirPath` and `projectRoot` are never checked.** They move what `$(SRCROOT)`/`$(PROJECT_DIR)` mean. Fix: any non-empty value is S-XC-000. (Same as Vignesh F2.)

**R5-6 LOW. The Status note is still a word blocklist.** Fix: allow only the note forms used today, such as "owner, YYYY-MM-DD". (Same as Vignesh F4.)

**R5-7 LOW (hardening).** `file_flags` silently stops at nesting depth 8. Not exploitable today. Prefer S-XC-000 for anything unexpected in a build file's `settings`.

## Process notes
- The CODEOWNERS-004 row exists only on m0/readiness-audit. Merge the log row before this branch (fails closed until then).
- Runner confirmation for N1, R5-1, R5-2 and R5-3 is still to do; there is no runner job or queue entry yet.
