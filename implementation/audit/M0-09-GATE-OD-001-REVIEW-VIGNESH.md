Vignesh review: 1ce10c6 (GATE-OD-001 / S-WF-016-RW) and 75c81fe (SPK-MD C18 answers, ADR7-C5, parser audit)

I only read and probed code. I did not edit any repo file. I ran the tests in a scratch worktree at 1ce10c6 (GIT_* env scrubbed): `python3 -m unittest discover -s Tests/Gate` ran 215 tests, all OK. That worktree is now removed and pruned. I put probe inputs to `xcode_checks.scan` in /tmp/claude-0/s/254805954062/scratchpad/probe/p.py, which is outside the repo. Note: /home/user/iyal-karthik-gate has uncommitted changes to spec/README.md, catalog.py, gate.py and validate.py. I did not make them; they look like Karthik's Task D work in progress.

====================================================================
REVIEW 1: 1ce10c6. Verdict: CHANGES REQUIRED
====================================================================
Requirement/acceptance IDs: GATE-OD-001, S-XC-000..004, S-WF-016-RW, D-06/D-07b-HR, ADR-005 (Developer ID with hardened runtime). The contract is implementation/audit/GATE-OD-001-XCODE-CHECK.md.

Things I checked that are correct:
- Quoted strings with `/* */` and `//` inside are fine. Escaped quotes are fine (an injected `"a \" ; ENABLE_HARDENED_RUNTIME = NO; \" b"` stays one string).
- Duplicate keys give S-XC-000.
- Conditional keys `ENABLE_HARDENED_RUNTIME[sdk=...] = NO` are flagged.
- Head files that cannot be read give S-XC-000.
- A renamed or new project file, and a base that cannot be parsed, both count as "everything new".
- pr and push modes refuse to run without --base (gate.py:1094), so the "compare HEAD with itself" hole is closed.
- The push-mode change (gate.py ~609-612) is correct. The check reads the pushed tree through ls-tree and `show <head>:path`, and a failure still runs fail_stage before the early return.

Findings:

1. CRITICAL: an approved "always" finding blocks every later commit. tooling/spec/validate.py:136-146 and gate.py xcode_check.
   - S-XC-003 and the entitlement part of S-XC-004 are raised on every run, whether or not anything changed.
   - `xcode_approved` rejects any approval id that already exists at the base (single use).
   - So an owner approval works only in the commit that adds it. From the next commit on, base=HEAD contains the approval, the finding comes back, and the gate fails forever.
   - User impact: an approved exception (for example a Debug-only setting) makes the repo uncommittable.
   - Fix: make these findings "on change versus base" like S-XC-001, or let a matching approval stay valid while the setting is unchanged (like STATE_APPROVAL_TYPES). Add a test that makes two commits after the approval.

2. MAJOR: the approval hash is too broad. xcode_checks.py:339-356.
   - For S-XC-003 the hash is `sha("ENABLE_HARDENED_RUNTIME = NO;")`. That is the same for every configuration of every target in the file. My probe shows identical hashes for the project config and the target config.
   - So one approval for "Debug of tool X" also approves "Release of the main app" turning hardened runtime off.
   - Fix: hash the target name, configuration name and object id as well as the line.

3. MAJOR: `//` and `/*` inside unquoted strings can give a false PASS. xcode_checks.py:209-213.
   - Apple's old-style plist reader treats `/` as a normal character in unquoted strings.
   - This parser stops at `//`. With `ENABLE_HARDENED_RUNTIME = YES//x` followed by `;` on the next line, the gate reads `YES` and passes (probe confirmed). Xcode would read `YES//x`, which is not YES.
   - Fix: limit unquoted strings to Apple's set (A-Z a-z 0-9 _ $ / : . -) and do not stop on `//` or `/*`. Fail closed if an unquoted token is directly followed by a comment opener.

4. MAJOR: build settings that inject entitlements are not checked. S-XC-004 only reads *.entitlements files.
   - These settings all passed in my probe: `RUNTIME_EXCEPTION_DISABLE_LIBRARY_VALIDATION = YES` (and the other `RUNTIME_EXCEPTION_*` settings), `ENABLE_APP_SANDBOX = NO`, `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = YES` (adds get-task-allow), `ENABLE_USER_SCRIPT_SANDBOXING = NO`, and `OTHER_CODE_SIGN_FLAGS` with `--entitlements`.
   - Xcode 15+ turns RUNTIME_EXCEPTION_* and ENABLE_APP_SANDBOX into entitlements at sign time. Please confirm this on the runner; it is from my memory of Xcode.
   - Fix: flag `RUNTIME_EXCEPTION_*` = YES and `ENABLE_APP_SANDBOX` = NO always. Flag any new or changed value of `CODE_SIGN_INJECT_BASE_ENTITLEMENTS` (Release only), `ENABLE_USER_SCRIPT_SANDBOXING` and `OTHER_CODE_SIGN_FLAGS`.

5. MAJOR: the entitlements file that is actually used can escape the scan.
   - Probe 1: `CODE_SIGN_ENTITLEMENTS = App/Ent.plist` is flagged once as changed. After that is approved, Ent.plist is never scanned because it is not `*.entitlements`, so `get-task-allow` can be added to it later without a finding.
   - Probe 2: removing CODE_SIGN_ENTITLEMENTS entirely PASSes. Line 357 only checks `head - base`, never removed values.
   - Fix: scan every file that CODE_SIGN_ENTITLEMENTS points to (resolve $(SRCROOT) / the project folder), or require the `.entitlements` suffix and fail otherwise. Treat a removed or changed value as S-XC-004.

6. MAJOR, blocking: .xcconfig files are ignored (the question you asked).
   - In Xcode, a target-level xcconfig (baseConfigurationReference) wins over project-level pbxproj settings.
   - Example: the target sets nothing, the project says YES, and the target xcconfig says `ENABLE_HARDENED_RUNTIME = NO`. The gate passes and the binary has no hardened runtime. The same hole covers RUNTIME_EXCEPTION_*, CODE_SIGN_ENTITLEMENTS and OTHER_CODE_SIGN_FLAGS.
   - The contract line "Set it in the project file" is advice; nothing enforces it.
   - Fix (cheap): include `*.xcconfig` in the scan. Fail (S-XC-003/004) if any xcconfig sets one of these keys, including `#include`d files. Alternatively, fail closed if any configuration has a baseConfigurationReference until xcconfig resolution exists. A false PASS on the core GATE-OD-001 claim is why I call this blocking.

7. MAJOR: only `application` and exact `tool` product types must have hardened runtime ON. xcode_checks.py:32, 345.
   - Xcode's default is NO. A new `com.apple.product-type.xpc-service` or app-extension target that does not set it passes (probe "xpc missing2").
   - Notarization would catch this at release, but the gate exists to stop the weakening earlier.
   - Fix: also require it for executable product types: xpc-service, app-extension, extensionkit-extension, system-extension, driver-extension, and application.* by prefix.

8. MAJOR: no tests for the new code. None of the 215 tests mention S-XC, xcode_checks or S-WF-016-RW.
   - CLAUDE.md requires test evidence for every task.
   - Needed:
     - parser cases: comments, escapes, nesting, duplicate keys, `//` in unquoted strings
     - each S-XC code, both pass and fail
     - base comparison: changed, moved, removed
     - approval single use and the follow-up commit from finding 1
     - push mode with --head
     - for S-WF-016-RW: `./.github/workflows/x.yml` allowed; `sub/x.yml`, `../`, `.github/workflows/x.yml@ref` and a `.txt` file blocked

9. MINOR: the list of weakening entitlements is incomplete. Missing: `com.apple.security.cs.debugger`, every `com.apple.security.temporary-exception.*` key, and `get-task-allow` given as a non-boolean value (an integer currently passes). Fix: add these keys, and treat any non-false value of the bad keys as bad.

10. MINOR: removing `app-sandbox` is not flagged; only `false` is. ADR-005 points to an unsandboxed Developer ID build, so impact today is low. Fix: compare with the base and flag true→absent.

11. MINOR: the `<!ENTITY` check is a byte check, so UTF-16 XML gets past it. xcode_checks.py:372, 403. The probe shows ET then parses and expands the entity. The finding is still raised, so impact is low. Fix: decode first or reject a non-UTF-8 encoding declaration, and reject any DOCTYPE.

12. MINOR: script phases that call script files. S-XC-001 compares only the inline script. A phase like `sh scripts/build.sh` is approved once, and later edits to build.sh are not seen. Say this in the contract and make sure such files are code-owned or covered by the gate.

13. MINOR: global state. `xcode_approved` clears and refills the shared `_USED_APPROVAL_IDS` (validate.py:138). Today this does no harm because both callers fill it with the same base set, but it is coupled. Fix: use a local set.

14. MINOR: push mode with a base that cannot be resolved (for example a zero SHA on a new branch) makes base_cat None. Then every approval in head counts as new, including old ones, so single use is lost. Also, the evidence line still names the base that could not be resolved. Fix: fail closed (EnvMissing) or use the merge-base with the default branch.

Not defects:
- Karthik's own deviations are acceptable once 1, 2 and 6 are fixed: hashes per object type, a missing CODE_SIGN_ENTITLEMENTS at base counting as changed, failing closed on duplicate keys and entities, and `./.github/workflows/../actions/x` passing because it normalises into .github/actions/.
- The S-WF-016-RW regex is correct for job-level `uses:`. The called workflow is itself linted because it lives in .github/workflows/.

On Aravind's OTHER_CODE_SIGN_FLAGS question:
- I agree. Today S-XC-003 only proves that the project asks for hardened runtime. It does not prove that the signed binary has it.
- With ad-hoc signing Xcode ignores ENABLE_HARDENED_RUNTIME, so a green S-XC-003 can sit next to a binary without the runtime flag.
- My recommendation:
  - (a) Do not make S-XC-003 require `-o runtime`. Developer ID signing honours the setting, and requiring the flag would lock in a CI workaround.
  - (b) Do treat OTHER_CODE_SIGN_FLAGS as security-relevant in pbxproj and xcconfig (finding 4). A new or changed value needs approval. Dropping `-o runtime` / `--options runtime`, or adding `--entitlements` or other `--options` changes, are all flagged.
  - (c) The real proof is Aravind's signature check: `codesign -d --verbose` must show the runtime flag on every executable in the bundle. Make it a required macOS CI check, and later the release gate.
  - (d) Write in GATE-OD-001-XCODE-CHECK.md that S-XC-003 checks intent at source level and that the binary proof is the CI codesign check. Without that sentence the gate gives the false sense of safety you described.
- If `-o runtime` is passed on the xcodebuild command line in the workflow instead, it is covered by workflow code-ownership and S-WF; say so in the contract.

====================================================================
REVIEW 2: 75c81fe. Verdict: APPROVED WITH NOTES. The parser recommendation can go to the owner as a preliminary recommendation once notes 9, 10 and 11 are added. It is not a final decision until the corpus/runner work listed in PARSER-AUDIT.md:108 is done.
====================================================================

C18-ANSWERS.md

1. MAJOR: one serial read queue and one serial write queue cannot isolate a stalled volume. C18-ANSWERS.md:14-17, 40.
   - A read that is stuck in a system call keeps its thread. Every read queued behind it, on any volume including local ones, waits too.
   - The timeout only frees the caller; the queue itself stays stuck.
   - Writes have the same problem: a save stuck on a network volume blocks saves to the local disk.
   - Fix: one queue per volume (or a bounded pool per volume), and use NSFileCoordinator.cancel() at saveCoordinationTimeout.

2. MAJOR: "no timeout at the replace step" plus "never reply true during a replace" can stop the app from quitting. Lines 18 and 24.
   - On SMB, replaceItemAt can hang. Then the app never answers the terminate request.
   - Decide an escape: after a second budget, Quit now is allowed with a warning, because a recovery copy exists. This affects data-loss behaviour, so it needs owner/Nila sign-off.

3. MAJOR: logout, restart and shutdown are not covered. Line 23.
   - A sheet waiting for user input during .terminateLater will cancel a logout or restart when nobody is at the Mac.
   - Fix: when the system is powering off or logging out (NSWorkspace.willPowerOffNotification), choose "quit now" automatically, since the recovery copies exist.

4. MINOR: the two lines disagree on when recovery copies are written.
   - Line 13 says they are written before the drain starts. Line 21 lists writing them as a step of the drain.
   - Pick one. If it is a drain step, it needs its own budget.

5. MINOR: the drain task must leave the MainActor explicitly. Line 35.
   - `Task {}` started from @MainActor code inherits the MainActor.
   - Use Task.detached or a nonisolated async function, and say so.

6. MINOR: the StateStore flush needs a stated mechanism. Line 42.
   - A 250 ms limit cannot be enforced with queue.sync.
   - Specify a wait with a timeout (semaphore or condition), and add a rule that flush must never be called from the store's own queue, to avoid a deadlock.

7. MINOR: label matching needs two more rules. INV-5, line 54.
   - Matching uses the raw label without unescaping (`[a\!]` and `[a!]` are different labels).
   - Labels have a 999-character limit.
   - Add test rows for both. The table design itself is sound: comparing the whole document catches "a definition became a paragraph continuation", and the first definition wins as CommonMark says.

REPORT.md ADR7-C5

8. MINOR: the test oracle is wrong.
   - "Same results on macOS as on Linux" makes Linux the reference. Linux Foundation and ICU can disagree with macOS on grapheme breaking and normalisation, and macOS is the reference product.
   - Fix: "macOS results equal the expected values pinned in the fixtures; any Linux difference is recorded."
   - Also, ADR7-C5 is an ADR condition, so log the stricter wording in DECISION_LOG.md.

PARSER-AUDIT.md

9. MAJOR (add before the owner ask): mapping cmark positions back to source bytes is a risk the audit does not mention.
   - cmark replaces NUL and invalid UTF-8 with U+FFFD (1 byte becomes 3) and strips a leading BOM. Both shift byte columns.
   - CommonMark treats a lone CR as a line ending, so the wrapper's line-start table must use CR, LF and CRLF exactly as cmark does.
   - cmark's block sourcepos end positions are known to be off in some list, blockquote and lazy-continuation cases, and inline sourcepos has been weaker. Please check against current cmark-gfm.
   - These are the wrapper's main correctness risk, larger than the "few hundred lines" estimate suggests. The corpus run must include these cases.

10. MAJOR: a "time cap" cannot be enforced inside the same process.
   - A synchronous C parse cannot be cancelled. A real time cap means a helper process (XPC, which brings in the hardened-runtime target rules from Review 1, finding 7), or a reasoned linear-time claim plus size and nesting caps.
   - State which one, because it changes what the dependency costs.

11. MAJOR: the security pin is not settled.
   - The audit says the swift-cmark changelog stops at gfm.13, but the gfm.14 security fix is required.
   - Add option B2: vendor or pin upstream github/cmark-gfm at the tag that has the fix. Or prefer a `swift-6.x-RELEASE` tag of swift-cmark if it is proven to contain the fix.
   - Also read COPYING in full before asking the owner. A licence that is "not fully read" should not go into a dependency decision.

12. MINOR: missing small items.
   - Global extension registration (cmark_gfm_core_extensions_ensure_registered) must run once under a lock (thread safety).
   - List Foundation's `AttributedString(markdown:)` as rejected because it gives no source spans.
   - A dependency pinned by revision is fine for an app, but note that this package could not later be published as a library.

The reasoning for choosing B over A holds: same C core, footnotes can be enabled, and we control the output type and limits. Keeping our own scanner as the tiling layer is correct under ADR-007. The question to the owner is fairly framed.

Relevant paths:
- /home/user/iyal-karthik-gate/tooling/spec/xcode_checks.py
- /home/user/iyal-karthik-gate/tooling/spec/gate.py
- /home/user/iyal-karthik-gate/tooling/spec/validate.py
- /home/user/iyal-karthik-gate/tooling/spec/static_checks.py
- /home/user/iyal-karthik-gate/implementation/audit/GATE-OD-001-XCODE-CHECK.md
- /home/user/iyal-karthik-md/Spikes/SPK-MD/C18-ANSWERS.md
- /home/user/iyal-karthik-md/Spikes/SPK-MD/PARSER-AUDIT.md
- /home/user/iyal-karthik-md/Spikes/SPK-MD/REPORT.md
- Probe script: /tmp/claude-0/s/254805954062/scratchpad/probe/p.py