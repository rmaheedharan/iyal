## Vignesh re-review of a1af91d on `m0/gate-od-001` (diff against 4a60089)

**Verdict: CHANGES REQUIRED.** Three findings block the merge to m0/quality-gate (new 1, 2 and 3). Each one lets a build-time or hardening change pass the gate without a finding, and each fix is small. The other findings do not block.

I only read and probed; I edited no repo file. Test suite: in a scratch worktree at a1af91d with GIT_* scrubbed, `python3 -B -m unittest discover -s Tests/Gate` ran **454 tests, OK, in 374 s**. I removed and pruned the worktree afterwards (`git worktree list` shows no vg-r2). My probe scripts are outside the repo:
- /tmp/claude-0/s/254805954062/scratchpad/probe2/p.py
- /tmp/claude-0/s/254805954062/scratchpad/probe2/q.py

### My 14 earlier findings

1. **FIXED.** State findings now carry `state=True`. `xcode_approved` skips the single-use set for them (validate.py, `used = set() if state ...`). Tests cover later commits in commit, pr and push modes, and removing or changing the approval (test_neg_xcode_approvals.py:62-121).
2. **FIXED.** The hash now covers code, scope (project/target name), configuration name, configuration id and the setting line (xcode_checks.py, scan_pbxproj sections 2-4). Tests cover Debug vs Release, project vs target and the test target (test_neg_xcode_approvals.py:157-187).
3. **FIXED.** In my probe, `YES//x` and `YES/*x*/` raise ParseError, and `YES /*x*/` parses as YES. Unquoted strings are limited to Apple's character set, and escapes are strict.
4. **FIXED.** `RUNTIME_EXCEPTION_*`, `ENABLE_APP_SANDBOX`, INJECT_BASE, ALLOW_MODIFICATION, USER_SCRIPT_SANDBOXING and OTHER_CODE_SIGN_FLAGS are all covered. New finding 1 below is a gap in how values are read.
5. **PARTLY.** The `.entitlements` suffix rule works, and a removed or changed value is flagged. A path outside the repo still escapes the scan after one approval (new finding 4).
6. **PARTLY.** xcconfig files are scanned and includes that leave the repo are refused. Including a file that does not end in `.xcconfig` reopens the hole (new finding 2).
7. **FIXED.** All executable product types plus their variants are covered, and an unknown type fails closed. One small edge remains (new finding 7).
8. **FIXED.** There are now 454 tests, including the S-WF-016 cases I asked for (test_neg_static.py:673-713).
9. **FIXED.** Added `cs.debugger` and the `temporary-exception.*` prefix; any non-false value now counts.
10. **FIXED.** An app-sandbox entitlement that was true and is then removed is a change finding. A non-boolean value is still missed (new finding 5).
11. **FIXED.** `_xml_text` rejects UTF-16/32 byte marks, a non-UTF-8 encoding declaration, `<!ENTITY` and a DOCTYPE with an internal subset.
12. **PARTLY (accepted for now).** The contract and follow-up 3 document this, but nothing enforces it. Swift package plugin sources (`Plugins/`) should be added to follow-up 3.
13. **FIXED** in `xcode_approved`, which now uses a local set. A new global was added in validate.py (new finding 8).
14. **FIXED.** gate.py raises EnvMissing when the base cannot be resolved, and V-GATE-000 already stops it earlier.

### New findings

**1. MAJOR, blocking. Watched settings can be changed through a variable, and `-fuse-ld` is not watched.**
- Where: tooling/spec/xcode_checks.py, `Model.watched` (~line 380), `FLAG_DANGEROUS` (line 84) and `scan_xcconfig` (~line 690).
- Probe P1: base `OTHER_SWIFT_FLAGS = "$(MYF)"`, head adds `MYF = "-Xfrontend -load-plugin-library -Xfrontend /tmp/evil.dylib"`. Result: PASS.
- Probe P1b: `CC = "$(MYCC)"` was approved earlier. Changing `MYCC = clang` to `MYCC = /tmp/evil` passes.
- The same trick works for OTHER_CODE_SIGN_FLAGS, SWIFT_EXEC, LD and the others, in both pbxproj and xcconfig.
- Probe P1c: `OTHER_LDFLAGS = "-fuse-ld=/tmp/evil-ld"` passes. This runs any binary at link time; `-B<dir>`, `--ld-path=` and swiftc `-tools-directory` do the same.
- Impact: build-time code execution and signing-flag changes with no S-XC-001 or S-XC-003 finding.
- Fix:
  - (a) In every configuration and xcconfig, check the value of every setting (not only FLAG_KEYS) for the dangerous tokens. A new or changed value is a finding.
  - (b) A watched key or flag key whose value references a variable other than `$(inherited)` (or a short allowlist such as `$(SRCROOT)`) fails closed, or must be approved together with the referenced settings.
  - (c) Add `-fuse-ld`, `--ld-path`, `-B` and `-tools-directory` to FLAG_DANGEROUS.
  - Add tests for each case.

**2. MAJOR, blocking. An xcconfig can include a file with another extension, and that file is never scanned.**
- Where: xcode_checks.py, `scan_xcconfig` include check (~line 668); `is_xcode_file` only matches `*.xcconfig`.
- Probe P2: `#include "hr.inc"` gives no finding. `hr.inc` holding `ENABLE_HARDENED_RUNTIME = NO` is never read.
- A `baseConfigurationReference` whose file path does not end in `.xcconfig` has the same problem after its one change approval.
- Impact: the original blocking finding 6 is open again with a one-line change.
- Fix: an include path must end in `.xcconfig` (case-insensitive), and so must the path of every `baseConfigurationReference`. Anything else is S-XC-000. Add tests.

**3. MAJOR, blocking. Package.swift: once a manifest contains code outside `PKG_VOCAB`, later edits to that code pass.**
- Where: xcode_checks.py, `_pkg_profile` / `classify_manifest_change` (~lines 848-905).
- The check only compares how many times each unknown identifier appears, and strings are risky only if they start with `-` or interpolate.
- Probe P5: a manifest with `let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/true"); try? p.run()` was approved once. Changing `/bin/true` to `/tmp/evil.sh` gives `[]`, so it passes.
- Probe P5c: `#if os(Linux)` changed to `#if os(macOS)` passes.
- Impact: this goes against the fail-closed clause of PKG-APPR-001. Such a manifest cannot be classified, so every change to it should be reviewed.
- Fix: if the base or head profile has any identifier outside the vocabulary, any change to the token stream (comments ignored) is a finding. Add tests.

**4. MINOR. `CODE_SIGN_ENTITLEMENTS` can point outside the repo, or use a variable, and the file is then never scanned.**
- Where: scan_pbxproj section 4.
- Probe P3: `"$(SRCROOT)/../../tmp/x.entitlements"` is flagged once as a change. On the next commit it passes, and that file is never scanned.
- Fix: require a path inside the repo with no `..` and no `$(` other than `$(SRCROOT)` / `$(PROJECT_DIR)`; otherwise S-XC-000.

**5. MINOR. An app-sandbox entitlement with a non-boolean value passes.**
- Where: `_ent_bad`.
- Probe P4: `<string>NO</string>` and `<integer>0</integer>` both pass.
- Fix: treat any value other than `True` as bad (`v is not True`).

**6. MINOR. Deleted files are not seen.**
- `scan` only goes through paths that exist at head, so deleting `Package.resolved` gives no finding. SwiftPM then resolves fresh versions within the allowed ranges.
- Fix: treat deleting Package.resolved, an `*.xctestplan` or an `*.entitlements` file as a change finding.

**7. MINOR. A `PBXNativeTarget` without a `productType` counts as exempt.**
- Where: `_exec_type("")` returns False.
- Fix: fail closed for a native target that has no product type. Aggregate and legacy targets can stay exempt.

**8. MINOR. New shared global `_ACCEPTED` in validate.py.**
- Where: `validate()` sets it, and `_approved` / `_decision_ok` read it.
- `None` means the decision check is skipped. Today gate.py:461 is the only caller and it passes `accepted`, but this is the same coupling as my old finding 13.
- Fix: pass `accepted` explicitly into `_approved`.

**9. MINOR. DECISION_LOG Status column parsing.**
- Where: gate.py `decision_log_accepted`.
- Any row whose Status starts with ACCEPTED counts, even if a later row for the same ID marks it superseded or revoked.
- Team-level rows such as M0-17-Q1B "ACCEPTED (Arul, team-level design)" can be cited as decisions.
- In commit mode the function reads the working tree, not the staged file.
- Impact is low, because spec/decisions.toml must also be ACCEPTED at the base.
- Fix: the last row for an ID wins, and the staged or pushed file is read. Optionally require owner decisions for `xcode_setting` approvals.
- What I checked is correct: the header-based Status column, pipes inside code spans, and "ACCEPTED NOT". All 54 ACCEPTED rows parse with nothing missed, and AC-PRI-001 (the only ref in approvals.toml) resolves.

**10. MINOR, merge order.**
- On a1af91d, neither `project/DECISION_LOG.md` nor `spec/decisions.toml` contains XC-EXC-001 or PKG-APPR-001.
- They exist in the log only on m0/readiness-audit (e65dc6a, 12e54e8). The code and contract cite them.
- Before merging, put them in decisions.toml as ACCEPTED and in the log. Until then, any approval that cites them fails V-SPC-003 (fails closed, so this is not unsafe).

**11. OPTIONAL.**
- A scheme comparison uses sets, so a copied identical pre-action passes (probe P7).
- `LaunchAction customLLDBInitFile` is not watched (probe P8).
- Both affect only local debugging and are low priority.

### New parts that are correct

- **State approvals (XC-EXC-001):** stay valid only while the scoped hash is unchanged. Change approvals are still single use, and the used-id set is local to each call.
- **Hash scope:** per target, configuration and object id. Entitlement approvals are per file; xcconfig approvals cover path, line and condition.
- **Approvers from the base:** `effective_approvers` reads the base catalogue. A base approvers.toml that cannot be parsed gives no approvers (fails closed). Bootstrap only happens when the base has no approvers.toml, and only for CODEOWNERS humans (`DEFAULT_HUMAN_OWNERS`, which is code-owned). `kind = "human"` must now be explicit, and the current spec/approvers.toml complies.
- **requirement_ids guard:** compares sorted lists, matches approvals exactly through `_approved`, and is single use.
- **Other checks:** GOV prefix, S-WF-017, gitlink and case-collision checks (S-XC-000), and failing test names in evidence (redacted and capped). All fine.

### Relevant paths

- /home/user/iyal/tooling/spec/xcode_checks.py (at a1af91d)
- /home/user/iyal/tooling/spec/validate.py
- /home/user/iyal/tooling/spec/gate.py
- /home/user/iyal/implementation/audit/GATE-OD-001-XCODE-CHECK.md
- /home/user/iyal/Tests/Gate/test_neg_xcode_approvals.py
- /home/user/iyal/Tests/Gate/test_neg_xcode_inputs.py
- /home/user/iyal/Tests/Gate/test_neg_xcode_packages.py