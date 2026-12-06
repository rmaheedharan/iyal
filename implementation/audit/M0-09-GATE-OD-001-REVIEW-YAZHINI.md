Yazhini security review of commit 1ce10c6 (branch m0/gate-od-001, parent 028d977): S-WF-016-RW and GATE-OD-001 (S-XC-000 to S-XC-004)

**Verdict: CHANGES REQUIRED** before merge to m0/quality-gate.

The design is right: a pure scanner, fail-closed parsing, and checks that block in every mode, including push. But I tested it in a scratch worktree at 1ce10c6 and the scanner can be bypassed in ways that defeat its purpose. A renamed file or a crafted escape in project.pbxproj hides a build script or turns off hardened runtime with no finding. Several S-XC-003 and S-XC-004 routes are not looked at at all. Aravind's CI evidence also shows that checking source settings can never prove what the signed app actually has. I did not re-report GATE-APPR-001 (approvals not tied to accepted decisions).

Cleanup: I removed my scratch worktree and temp files. I did not touch Karthik's worktree or its uncommitted Task D edits. The other scratch worktree, /tmp/claude-0/s/254805954062/scratchpad/vg-od, is Vignesh's and I left it alone.

## Findings

**1. HIGH, blocking. File-name case bypass.** tooling/spec/xcode_checks.py:47-49 (`is_xcode_file`, fnmatch). The match is case-sensitive, so `project.PBXPROJ`, `A.XCScheme` and `App.Entitlements` are never scanned. GitHub macOS runners and normal Macs use case-insensitive disks, so Xcode still opens these files.
- Fix: match case-insensitively.
- Also make it S-XC-000 if two paths differ only by case, or if any path segment ending in `.xcodeproj` contains a pbxproj not named exactly `project.pbxproj`.

**2. HIGH, blocking. Parser disagrees with Xcode's (Apple's own) plist reader.** xcode_checks.py:184-201 (escape handling) and :138 (duplicate keys). This hides script phases, hides the hardened-runtime value and can swap the whole objects table. Details are in the private section.
- Fix: in keys and values, accept only the escapes Xcode writes: `\\ \" \n \t \r`, and `\U` with exactly 4 hex digits. Everything else, including `\u` and backslash-newline, is S-XC-000.
- After decoding, report two keys in the same dictionary that decode to the same text, judged the way Apple's reader judges them, as S-XC-000.
- Add regression tests.

**3. HIGH, blocking. S-XC-003 checks a setting, not the result. Includes Aravind's input.**
- Aravind's CI run shows ad-hoc signing ignores `ENABLE_HARDENED_RUNTIME = YES`. The real control is `OTHER_CODE_SIGN_FLAGS = "-o runtime"` plus a CI signature check, and the gate does not watch either. Removing or changing `-o runtime` in pbxproj produces no finding. The same is true of `OTHER_CODE_SIGN_FLAGS = "--entitlements x.plist"`, which overrides the entitlements file, and `CODE_SIGN_INJECT_BASE_ENTITLEMENTS`.
- `.xcconfig` is not read (documented), but the risk is larger than the doc says. If a target does not set the key itself and the project config does, a target-level xcconfig can set NO and the gate passes on the project's YES.
- `" YES"` and `yes` pass (lines 351-352). Only the exact text `YES` should pass.
- Only application and tool targets are checked. app-extension, xpc-service and other separate executables are not.
- Fix before merge to m0/quality-gate:
  - Change-detect `OTHER_CODE_SIGN_FLAGS`, `CODE_SIGN_INJECT_BASE_ENTITLEMENTS`, `CODE_SIGN_IDENTITY`/`CODE_SIGN_STYLE` changes, `baseConfigurationReference` changes, and any tracked `*.xcconfig` (S-XC-001 or S-XC-003 on change).
  - Require exact `YES`.
  - Treat every executable product type like app and tool, or fail closed on unknown types.
- Fix before main: a required CI check on the built, signed artifact. `codesign -dv --verbose=4` must show the runtime flag, and `codesign -d --entitlements :-` must contain nothing forbidden. Add a matching S-XC rule (or a workflow-lint rule) so the `-o runtime` flag and the signature-check step cannot be removed without a finding.

**4. HIGH, blocking. S-XC-004 is source-only. Includes Aravind's input.**
- Xcode adds `get-task-allow` and `temporary-exception.*` to the Debug build's signed entitlements even when the source file is clean. So a clean `.entitlements` file does not prove a clean app.
- Xcode 15 and later can also create entitlements from build settings (`ENABLE_APP_SANDBOX`, `RUNTIME_EXCEPTION_*`, `ENABLE_*` capability settings). None of these are flagged. The exact setting names need confirming on a Mac.
- These entitlements are not flagged:
  - `com.apple.security.temporary-exception.*` (sandbox escapes)
  - `com.apple.security.cs.debugger`
  - `com.apple.security.automation.apple-events`
  - `keychain-access-groups`
- Non-boolean values such as `<integer>1</integer>` or the string `"YES"` are ignored (line 413).
- Duplicate keys are not detected. plistlib keeps the last value, and Apple's parsers may not agree.
- If `CODE_SIGN_ENTITLEMENTS` points to a file not named `*.entitlements` (for example `App/Sign.plist`), that file is approved once and never scanned again.
- `CODE_SIGN_ENTITLEMENTS` is compared as a set over the whole file, so moving a value between targets or configurations is not flagged.
- Fix before merge to m0/quality-gate:
  - Flag `RUNTIME_EXCEPTION_*`, `ENABLE_APP_SANDBOX = NO` and the other entitlement-generating build settings.
  - Flag the extra entitlement keys above, and any non-boolean value for a boolean key.
  - Fail closed (S-XC-000) on duplicate keys, a DOCTYPE with an internal subset, and comments in entitlements.
  - Require the `CODE_SIGN_ENTITLEMENTS` value to end in `.entitlements`, and scan the file it names.
  - Compare per target and configuration.
- Fix before main: check signed entitlements on the Release/distribution artifact. Debug is allowed to have `get-task-allow`, so the check must know which configuration it is looking at, and the distribution artifact must never be a Debug build.

**5. MEDIUM, blocking. Other routes to running code at build time are not covered.**
- Build settings that name tools or plugins: `CC`, `CPLUSPLUS`, `LD`, `LDPLUSPLUS`, `LIBTOOL`, `SWIFT_EXEC`, `OTHER_SWIFT_FLAGS -load-plugin-executable`/`-Xfrontend`, `OTHER_CFLAGS -fplugin=`.
- Swift packages in pbxproj (`XCRemoteSwiftPackageReference`, `XCLocalSwiftPackageReference`, `XCSwiftPackageProductDependency` with `productName = "plugin:..."`), plus `Package.swift`, `Package.resolved`, build-tool plugins and macros.
- `.xctestplan` environment variables.
- Fix:
  - Make new or changed tool-path and plugin settings, and new or changed package references or plugin dependencies, S-XC-001.
  - Add `Package.swift` and `Package.resolved` to the change-detected files.
  - Make sure CI never passes `-skipPackagePluginValidation` or `-skipMacroValidation` without a finding.

**6. MEDIUM, blocking. Script change detection can be fooled.** xcode_checks.py:317-322. A phase counts as "unchanged" if its text appears anywhere in the base file.
- Not detected:
  - swapping `inputPaths` while the script runs `"$SCRIPT_INPUT_FILE_0"`
  - copying an existing script into a new phase or target
  - changing `runOnlyForDeploymentPostprocessing`
- Approvals accept the hash of the decoded text or of the raw text, and do not cover `shellPath` (lines 260-261). So one approved text can approve a different raw script or interpreter.
- Fix:
  - Compare per object, using a canonical record of `shellPath`, raw script, `inputPaths`, `inputFileListPaths` and the owning target.
  - Hash approvals over that same record.
- Hardening: files that a script phase runs (for example `scripts/*.sh`) should also be change-detected or code-owned. Otherwise an approved script can call one that changes later.

**7. MEDIUM, blocking. Scheme scan gaps.** xcode_checks.py:379-381.
- A default `xmlns` on `<Scheme>` hides every PreAction and PostAction (tested: no finding).
- Moving a base action from BuildAction to TestAction is not flagged.
- The `<!ENTITY` check is a byte search, so a UTF-16 file with an entity gets past it. Expat expanded the entity and the action was still caught, so I found no bypass, only a denial-of-service risk.
- `PathRunnable`, `DYLD_*` environment variables and `CommandLineArguments` are not checked.
- Fix:
  - Match on local element names.
  - Reject namespaces and any DOCTYPE (decode first, then check).
  - Key comparison on the action's parent action.
  - Flag `DYLD_*` environment variables and `PathRunnable`.

**8. MEDIUM, non-blocking for m0/quality-gate, blocking before main. "Always" findings can never stay approved.** S-XC-003, the S-XC-004 entitlement findings, and approvals at validate.py:121-131.
- Approvals are single use, and every approval already in the base counts as used. So an approved permanent exception fails again on the next commit unless a fresh approval is added every time.
- This invites rubber-stamping. It conflicts with ADR-005 / D-06 (unsandboxed, which needs a stable exception) and with Debug `get-task-allow`.
- Fix: decide (with owner approval) between a standing exception tied to an accepted decision and per-change approval only. Document the result.
- Also, `xcode_approved` clears the shared `_USED_APPROVAL_IDS` (validate.py:123-124), which could disturb later approval checks if stages run in another order. Use a local set.

**9. LOW, non-blocking. Reusable workflow allowance.** static_checks.py:502-507.
- The caller check is correct. `..` is blocked. `./.github/workflows/../actions/x` normalises to a linted actions path, which is acceptable.
- But the called workflow uses `on: workflow_call`, which S-WF-009 rejects (tested: "trigger not on the allowlist: workflow_call"). The feature fails closed and cannot be used yet.
- If `workflow_call` is added to the allowlist, also:
  - require callers to pass no secrets (S-WF-007 already flags `secrets: inherit`)
  - require `permissions:` in the called file
  - S-WF-010 should keep treating `inputs.*` as unsafe

**10. LOW, non-blocking.**
- 1ce10c6 adds no tests for S-XC or S-WF-016-RW. Iniya should add the cases above as negative tests.
- Git submodules are not scanned (`ls-tree` skips gitlinks). Either forbid submodules or treat them as S-XC-000.
- The S-XC-003 and S-XC-004 messages do not print the `type=xcode_setting` approval line the way S-XC-001 does.

## What passed my tests

- A plain script phase is caught.
- Conditional `ENABLE_HARDENED_RUNTIME[...] = NO/FALSE/0` is caught.
- Binary-plist entitlements are caught.
- Character references in keys are caught.
- An unparseable file or base fails closed.
- Duplicate pbxproj keys with identical text fail closed.
- UTF-16 pbxproj is rejected.
- Symlinked pbxproj in staged or push mode is rejected.
- `pr` and `push` modes require `--base`.

## Relevant files

- /home/user/iyal-karthik-gate/tooling/spec/xcode_checks.py
- /home/user/iyal-karthik-gate/tooling/spec/gate.py (`Run.xcode_check`, about lines 534-584 at 1ce10c6)
- /home/user/iyal-karthik-gate/tooling/spec/validate.py (`xcode_approved`, about lines 116-137)
- /home/user/iyal-karthik-gate/tooling/spec/static_checks.py (lines 315, 502-507)
- /home/user/iyal-karthik-gate/implementation/audit/GATE-OD-001-XCODE-CHECK.md
- /home/user/iyal/architecture/adrs/ADR-005-DISTRIBUTION-AND-SANDBOX-TRUST-BOUNDARY.md
- Test scripts: /tmp/claude-0/s/254805954062/scratchpad/yzcases/t1.py, /tmp/claude-0/s/254805954062/scratchpad/yzcases/t2.py, /tmp/claude-0/s/254805954062/scratchpad/yzcases/t3.py (t1 and t2 point at the removed worktree path; t3 also needs the deleted /tmp/claude-0/s/254805954062/scratchpad/yzwf fixtures. Re-create those before re-running.)

---

(Private section stored in rmaheedharan/iyal-security, m0/security-notes, DOC-SEC-001.)
