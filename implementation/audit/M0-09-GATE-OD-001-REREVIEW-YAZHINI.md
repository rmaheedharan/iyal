Yazhini: security re-review of a1af91d on m0/gate-od-001 (diff against 4a60089)

**Verdict: CHANGES REQUIRED** before merge to m0/quality-gate.

Most of the earlier work is fixed. Every bypass in my private file and in my old harnesses is now caught, and all 454 tests pass. But I found two new ways to hide content from the gate's parsers. Both are the same kind of problem as old finding 2: the gate and Apple/Swift disagree on where a comment ends.
- **Package.swift:** SwiftPM 6.3.1, run in my scratch area, confirms that a hidden new remote dependency passes the gate as a "plain" change.
- **project.pbxproj:** a hidden script phase or a hidden hardened-runtime override passes the gate. Apple's reader still needs confirming on a Mac.

Separately, a standing approval for one target can be carried over to another target without a new approval.

How I tested: a scratch worktree at a1af91d with the GIT_* variables removed; my old harnesses t1 and t2 re-run against it; new harnesses; `swift package dump-package` and `describe` on test manifests. I removed the worktree and build caches afterwards. I left Vignesh's worktree (/tmp/claude-0/s/254805954062/scratchpad/vg-r2) and Karthik's worktree alone.

## Status of earlier findings (1ce10c6)

| # | Status | Notes |
|---|---|---|
| 1 File-name case | FIXED | Matching is case-insensitive. Case collisions and a .pbxproj not named exactly `project.pbxproj` are now S-XC-000. |
| 2 Parser disagreement | PARTLY | All five private forms (a–e) and Vignesh's `YES//x` now give S-XC-000. A new comment-ending form passes (N1). |
| 3 S-XC-003 | FIXED for merge | Exact `YES` is required. Signing settings and `baseConfigurationReference` are change-detected. Executable types are listed, and unknown types fail closed. The signed-artifact CI check is still a recorded follow-up, needed before main. |
| 4 S-XC-004 | FIXED for merge | Extra keys, non-boolean values, duplicate keys, DOCTYPE and comments are handled. `.entitlements` suffix required. Compared per configuration. The signed-entitlements check is still needed before main. |
| 5 Other build-time code | PARTLY | pbxproj tool paths, plugin flags, package objects, `Package.resolved`, `.xctestplan` and S-WF-017 are all fixed. The Package.swift classifier can be bypassed (N2, N4). |
| 6 Script change detection | FIXED | Compared per object, covering the whole object and its owning targets. |
| 7 Schemes | FIXED | Namespaces, parent action, UTF-16, PathRunnable and DYLD_ are all caught. |
| 8 Standing approvals | FIXED by XC-EXC-001 | The used-ids set is now local. The hash scope is too narrow (N3). |
| 9 workflow_call | Unchanged, fails closed | Recorded as a follow-up. Non-blocking. |
| 10 Tests, submodules, messages | FIXED | |
| GATE-APPR-001 | PARTLY | Approvers from the base, CODEOWNERS bootstrap, explicit `kind = "human"`, duplicate ids, and `decisions.toml` ACCEPTED at the base are all fixed. The DECISION_LOG check reads the branch's own file (N5). |
| GATE-LINK-001 | FIXED | I only ran light checks. |

## Findings

**N1. HIGH, blocking before merge to m0/quality-gate. A carriage return hides content in project.pbxproj.**
- Where: tooling/spec/xcode_checks.py:144-146 (`_Plist.skip`).
- Problem: the gate's `//` comment runs to `\n` only. Apple's old-style plist reader also ends a comment at `\r`.
- Tested in the gate (no new finding):
  - a whole script-phase object hidden after `// x\r`
  - a second `ENABLE_HARDENED_RUNTIME = NO;` hidden after `// x\r` (Apple keeps the last duplicate key)
- Impact: S-XC-001 and S-XC-003 are bypassed. *.pbxproj files have no code owner, so the gate is the only control.
- Confirm on a macOS runner with `plutil -convert json`. Do not wait for that before fixing.
- Fix: end `//` comments at `\r` as well. Reject (S-XC-000) any `\r` not followed by `\n`, and any `\v`, `\f`, U+2028 or U+2029 anywhere in the file, including inside comments. Add regression tests.

**N2. HIGH, blocking before merge to m0/quality-gate. Package.swift lexer disagrees with Swift (PKG-APPR-001).**
- Where: xcode_checks.py:746-748 (`//` comment) and :794-811 (`/` as plain punctuation).
- Two forms add `.package(url: "https://evil…")`. The gate returns "plain", and SwiftPM really adds the remote dependency:
  - (a) the comment ends at `\r` in Swift, as in N1
  - (b) a bare-slash regex literal (default with swift-tools-version 6.0) that the gate reads as the start of a `//` comment
- Impact: an unapproved dependency, plugin or macro.
- CODEOWNERS covers `Package.swift`, but:
  - it does not cover `Package@swift-*.swift`, which SwiftPM prefers when the tools version matches
  - a hidden CR line is easy to miss in a GitHub diff
- Fix:
  - Treat `\r` as a newline, and fail closed on a lone `\r`.
  - Fail closed (Unclassifiable) on any `/` or `#/` token outside strings and comments. Manifests do not need division or regex.
  - Add `**/Package@swift-*.swift` to CODEOWNERS and PROTECTED_GLOBS.
- Defence in depth (before main): CI resolves packages only from the committed resolved file (`-onlyUsePackageVersionsFromResolvedFile` / `--force-resolved-versions`). Then any new dependency must change `Package.resolved`, which is always a finding.

**N3. MEDIUM, blocking before merge to m0/quality-gate. A standing approval can be replayed onto another target.**
- Where: the state digests at xcode_checks.py:461, 477, 484 and 500, built from `Model.scope` (:326-333).
- Problem: the hash covers the target *name*, configuration name, configuration id and the line. It does not cover productType or which target actually uses the configuration.
- Tested: both cases below keep the exact same approved hash and give no other finding.
  - Changing a test bundle's `productType` to an application, with its approved `ENABLE_HARDENED_RUNTIME = NO`.
  - Pointing the app target's `buildConfigurationList` at the test target's list.
- Impact: an exception the owner approved for a test target ends up on the shipping app. This contradicts the contract's claim of "exactly one target in exactly one configuration".
- Fix:
  - Put the owning target's object id and productType in every state hash.
  - Make a configuration id or configuration list used by more than one owner S-XC-000.
  - Make a change to a target's `productType` or `buildConfigurationList` a change finding.

**N4. MEDIUM, blocking before main. Risky Package.swift entries can move between targets with no finding.**
- Where: xcode_checks.py:863-904. Regions are compared by text and count only.
- Tested: moving `unsafeFlags([...])`, `plugins: [.plugin(...)]` and `.product(name:package:)` from the test target into the shipping target is "plain".
- Also plain:
  - a raw-string interpolation `#"\#(Context.packageDirectory)"#`. The lexer skips what is inside and does not count it as a risky region (SwiftPM evaluated it).
  - a `swift-tools-version` change
  - `systemLibrary(pkgConfig:)`
  - `headerSearchPath("../../..")`
  - non-ASCII identifiers built from vocabulary words
- Not a problem: SwiftPM rejects a target `path:` outside the package root (tested).
- Fix:
  - Key each region by the enclosing target name (or flag any change in the set of risky regions per target).
  - Treat `\#(` like `\(` and lex its contents.
  - Treat the tools-version line and `pkgConfig`/`headerSearchPath` as risky.
  - Reject non-ASCII outside strings and comments.

**N5. LOW, before main. The DECISION_LOG check adds no protection against a branch.**
- Where: tooling/spec/gate.py:173-199 and :507-509.
- Problem: the log is read from the branch's own working tree, and a missing log turns the filter off.
  - A branch can edit or delete the log.
  - A decision the owner later rejects in the log, but that is still ACCEPTED in `decisions.toml` at the base, is honoured if the branch deletes the log.
- Parser looseness (tested):
  - "ACCEPTED? no, REJECTED" counts as accepted, and so does "ACCEPTED (superseded by …)".
  - A second table without an `ID` header reuses the first table's Status column.
  - Rows inside a code block or HTML comment count.
  - Of two rows with the same id, the ACCEPTED one wins.
- Fix:
  - Read the log at the base, and fail closed if it is missing at the base while `decisions.toml` exists.
  - Require the Status cell to be exactly `ACCEPTED` (bold allowed).
  - Reset the Status column at every table break.
  - Ignore code blocks and comments.
  - Treat conflicting rows for one id as not accepted.

**N6. LOW, before main. An xcconfig `#include` is not watched.**
- Where: xcode_checks.py:669-675.
- Tested: App.xcconfig adds `#include "Tests.xcconfig"`. The approved state finding (`ENABLE_HARDENED_RUNTIME = NO`) in Tests.xcconfig keeps its approval, and there is no new finding.
- `*.xcconfig` has a code owner, which limits the risk.
- Fix: make a new or changed include line a change finding.

Notes (non-blocking):
- A scheme approval hash does not include the parent action, so one new approval covers several placements of the same action in one PR.
- The `.build/checkouts/...` target path and `.copy` of an executable resource both pass. That is acceptable, but list them in "Known limits".
- CODEOWNERS patterns are case-sensitive, but the gate matches case-insensitively, so `package.swift` and `App.Entitlements` are scanned but not code-owned.

## Relevant files
- /home/user/iyal-karthik-gate/tooling/spec/xcode_checks.py
- /home/user/iyal-karthik-gate/tooling/spec/gate.py
- /home/user/iyal-karthik-gate/tooling/spec/validate.py
- /home/user/iyal-karthik-gate/implementation/audit/GATE-OD-001-XCODE-CHECK.md
- /home/user/iyal-karthik-gate/.github/CODEOWNERS
- Harnesses, kept: /tmp/claude-0/s/254805954062/scratchpad/yzr2/t1.py, /tmp/claude-0/s/254805954062/scratchpad/yzr2/t2.py, /tmp/claude-0/s/254805954062/scratchpad/yzr2/t4.py, /tmp/claude-0/s/254805954062/scratchpad/yzr2/xcc.py, /tmp/claude-0/s/254805954062/scratchpad/yzr2/dl.py, /tmp/claude-0/s/254805954062/scratchpad/yzr2/cls.py, /tmp/claude-0/s/254805954062/scratchpad/yzr2/cls2.py, /tmp/claude-0/s/254805954062/scratchpad/yzr2/mk.py, and the test packages in /tmp/claude-0/s/254805954062/scratchpad/yzr2/pkg. They point at the removed worktree path /tmp/claude-0/s/254805954062/scratchpad/yz-r2; re-create it before re-running.

---

(Private section stored in rmaheedharan/iyal-security, m0/security-notes, DOC-SEC-001.)
