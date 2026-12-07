# GATE-OD-001 contract: gate check for dangerous Xcode settings

Status: implemented in the gate (session 4), revised after the Vignesh and Yazhini reviews of 1ce10c6.
Owner decisions: GATE-OD-001 (2026-12-06): a gate check, not CODEOWNERS. XC-EXC-001: standing approvals for
state findings (below).
Code: `tooling/spec/xcode_checks.py` (pure scan) and `Run.xcode_check` in `tooling/spec/gate.py`;
approvals in `validate.xcode_approved`.

## What this check proves and what it does not

S-XC-003 and S-XC-004 check **intent at source level**: what the project, xcconfig and entitlements files ask
for. They do not prove what the signed binary has. With ad-hoc signing Xcode ignores
`ENABLE_HARDENED_RUNTIME = YES`; Debug builds get `get-task-allow`; Xcode 15+ can turn build settings into
entitlements at signing time. **The binary proof is the CI signature check** (`codesign -d --verbose=4` must
show the runtime flag on every executable in the bundle, and `codesign -d --entitlements :-` must contain
nothing forbidden). That check must be a required macOS CI check and later part of the release gate (see
"Follow-ups"). Do not read a green S-XC-003 as "the app is hardened".

The gate does not require `-o runtime` in `OTHER_CODE_SIGN_FLAGS` (Developer ID signing honours the setting,
and requiring the flag would lock in a CI workaround). It does treat `OTHER_CODE_SIGN_FLAGS` as security
relevant: any new, changed or removed value needs approval. If `-o runtime` is passed on the `xcodebuild`
command line in a workflow instead, that is covered by workflow code ownership and the S-WF rules.

## What is checked

Files (names matched case-insensitively, because macOS disks are): every `*.pbxproj`, `*.xcscheme`,
`*.entitlements`, `*.xcconfig`, `*.xctestplan`, `Package.swift`, `Package@swift-*.swift` and `Package.resolved`
in the snapshot (staged blobs in `commit` mode, the pushed commit in `push` mode, working files otherwise).
Base: `--base`, or `HEAD` in `commit` mode. No base (first commit) means everything counts as new. A base
that is given but cannot be resolved is an environment error (fail closed), not "everything new".

| Code | Meaning | Kind |
|---|---|---|
| S-XC-000 | File cannot be parsed or read; two paths differ only by case; a `.pbxproj` inside `.xcodeproj` not named exactly `project.pbxproj`; a Git submodule exists; `CODE_SIGN_ENTITLEMENTS` does not end in `.entitlements`; an xcconfig line cannot be parsed or `#include`s something outside the repo | always, cannot be approved |
| S-XC-001 | New or changed script phase, build rule script, legacy target, Swift package reference or product dependency (compared per object id, including the owning targets); changed `CC`, `CPLUSPLUS`, `LD`, `LDPLUSPLUS`, `LIBTOOL`, `SWIFT_EXEC`, `ENABLE_USER_SCRIPT_SANDBOXING`, or any new, changed or removed setting whose name contains `FLAGS` (see "Round 4 rules"), or any setting with a word that is a plugin or tool option (`-load-plugin*`, `-Xfrontend`, `-fplugin`, `-Xclang`, `-lto_library`, `--prefix`, ...); any change to `Package.resolved` or `*.xctestplan`; a RISKY change to `Package.swift` / `Package@swift-*.swift` (see "Swift package manifests" below; plain target/source-list edits pass) | change |
| S-XC-002 | New or changed scheme `ExecutionAction` in `PreActions`/`PostActions` (compared with its parent action, so moving one is a change), `PathRunnable`, or `DYLD_*`/`LD_*` environment variable | change |
| S-XC-003 | `ENABLE_HARDENED_RUNTIME` not exactly `YES` anywhere (also conditional keys); an executable target configuration (application, tool, xpc-service, app-extension, extensionkit-extension, system-extension, driver-extension, kernel-extension, watchkit extensions, and their variants) that does not end up with exactly `YES`; an unknown product type (fail closed); any watched key in an `.xcconfig` | state |
| S-XC-003 | Changed, added or removed `OTHER_CODE_SIGN_FLAGS`, `CODE_SIGN_IDENTITY`, `CODE_SIGN_STYLE`, or a configuration's `baseConfigurationReference` (the xcconfig it uses) | change |
| S-XC-004 | Entitlement `app-sandbox` false; `get-task-allow`, `cs.debugger`, `cs.disable-library-validation`, `cs.allow-unsigned-executable-memory`, `cs.allow-jit`, `cs.allow-dyld-environment-variables`, `cs.disable-executable-page-protection`, `automation.apple-events`, `keychain-access-groups` with any value other than false (so integers and strings count); any `temporary-exception.*` key; `RUNTIME_EXCEPTION_*` not `NO`; `ENABLE_APP_SANDBOX` not `YES` | state |
| S-XC-004 | Changed, added or removed `CODE_SIGN_ENTITLEMENTS`, `CODE_SIGN_INJECT_BASE_ENTITLEMENTS`, `CODE_SIGN_ALLOW_ENTITLEMENTS_MODIFICATION` (compared per configuration); `app-sandbox` removed from an entitlements file that had it true | change |

All codes are FAIL in every mode (exit 11, `static` stage). Workflow rule S-WF-017 forbids
`-skipPackagePluginValidation` and `-skipMacroValidation` in workflows.

## How "change" and "state" findings differ

- A **change** finding is raised only when the object differs from the same file at the base. A script phase,
  build rule, legacy target or package object is compared as a whole (all fields, its object id and the names
  of the targets that own it), so swapping `inputPaths`, copying a script into another target or changing
  `runOnlyForDeploymentPostprocessing` is a change. Watched build settings are compared per configuration
  object id. An unparseable or absent base counts as empty.
- A **state** finding is raised on every run while the flagged setting exists (for example Debug
  `get-task-allow`, or an unsandboxed Developer ID setting from ADR-005).

## Owner exception

Add an entry to `spec/approvals.toml`:

```toml
[[approval]]
id = "XC-1"
type = "xcode_setting"
code = "S-XC-001"
file = "App/IYAL.xcodeproj/project.pbxproj"
sha256 = "<64 hex>"
approved_by = "<listed human approver>"
decision_log_ref = "<ACCEPTED decision id>"
```

The gate message prints the exact line to use (all codes print it). What is hashed (UTF-8, parts joined by
newline):

- S-XC-001 object (script phase, build rule, legacy target, package object): `S-XC-001`, kind, object id, and
  a canonical JSON of `{id, owners, object}` (sorted keys). The message prints the digest; it is not meant to
  be computed by hand.
- Per-configuration change or state findings in a project file: code, scope (`project:NAME` or
  `target:NAME`), configuration name, configuration object id, then the setting line(s) `KEY = VALUE;`. A
  missing setting is `ENABLE_HARDENED_RUNTIME = <missing>;`, a removed one `KEY = <removed>;`. So one
  approval covers exactly one target in exactly one configuration (XC-EXC-001).
- Entitlements file: the line `key = true;` (or `key = false;`, `key = <removed>;`, or the repr of a
  non-boolean value). The approval is per file.
- xcconfig: code, file and the line `KEY = VALUE;`.
- S-XC-002: the scheme element as XML (`xml.etree.ElementTree.tostring`, namespaces removed, no tail).
- `Package.swift`, `Package@swift-*.swift`, `Package.resolved`, `*.xctestplan`: code, path and the SHA-256 of the file content.

Rules (`validate.xcode_approved`): `approved_by` must be a listed human approver read from the BASE catalogue
(never an agent), `decision_log_ref` must be an ACCEPTED decision (ACCEPTED at the base and in the Status
column of `project/DECISION_LOG.md`), and `code`, `file` and `sha256` must all match. S-XC-000 cannot be
approved. An `xcode_setting` approval without `code`, `file` or `sha256` is V-SPC-004.

Standing approvals (owner decision XC-EXC-001):

- A **change** finding approval is single use: an approval already present at the base cannot approve a new
  change.
- A **state** finding approval stays valid for every later commit while the exact flagged setting in the exact
  target and configuration (the hash covers scope, configuration, object id and the line) is unchanged. Any
  change to the setting changes the hash and needs a new approval, citing an ACCEPTED decision.
- The used-approval set is local to each call; no shared global state.

## Parser rules

The `.pbxproj` parser is a small stdlib parser for the old-style plist, written to agree with Apple's reader
or reject the file:

- Comments `//` and `/* */` are skipped between tokens. A comment opener inside an unquoted token is an error.
- Unquoted strings may contain only `A-Z a-z 0-9 _ $ / : . -`; any other character is an error.
- Quoted strings accept only the escapes `\\ \" \n \t \r` and `\U` + exactly four hex digits. `\u`, short
  `\U`, octal, backslash-newline and other escapes are errors.
- Duplicate keys in one dictionary (after decoding) are an error, including the top-level `objects`.
- Entitlements and scheme XML must be UTF-8, with no entity declaration and no DOCTYPE internal subset;
  entitlements also reject comments and duplicate keys in a dict. Scheme matching uses local element names
  (a default `xmlns` cannot hide an action).

## Round 3 rules (re-review of a1af91d)

- **Line ends.** A `//` comment in a pbxproj ends at LF or CR. A pbxproj or xcconfig that holds a lone CR, VT, FF,
  NEL, U+2028 or U+2029 is S-XC-000 (only LF and CRLF are accepted), so the gate and Apple cannot disagree on
  where a comment ends. Package manifests treat CR as a newline and fail closed on a lone CR.
- **Watched settings and variables.** Superseded by the Round 4 rules below.
- **Included files.** An xcconfig `#include` path and every `baseConfigurationReference` path must end in
  `.xcconfig` (else S-XC-000). A new, changed or removed `#include` line is an S-XC-003 change finding (round 4: order and position too).
- **Which target an approval covers.** Every state-approval hash includes the owning object id and the product
  type. A configuration list used by more than one owner, or a configuration in more than one list, is S-XC-000. A
  changed `productType` or `buildConfigurationList` of a target or project is an S-XC-003 change finding. A
  native target without a `productType` fails closed.
- **Entitlements path.** `CODE_SIGN_ENTITLEMENTS` must be repo-relative (no absolute path, no `..`, only
  `$(SRCROOT)`/`$(PROJECT_DIR)`). A non-boolean app-sandbox value counts as "not sandboxed". Deleting
  `Package.resolved`, a test plan or an `.entitlements` file is a change finding.
- **Package manifests.** Any `/` or `#/` outside strings and comments, and any non-ASCII outside strings and
  comments, is "cannot be classified". When the base or head holds an identifier outside the vocabulary, any
  change of the token stream (comments ignored) is a finding. A `swift-tools-version` change, `pkgConfig`,
  `headerSearchPath` and raw-string interpolation `\#(` are risky. Not done (before main): tracking a risky
  entry that moves from one target to another (regions are compared by text and count, not per target).
- **Decision log.** The gate reads `project/DECISION_LOG.md` at the base (fail closed if it is missing while
  `spec/decisions.toml` exists). If the branch deletes or edits the log, nothing changes: the base copy is the one read. A Status cell must match a closed form: ACCEPTED, optionally WITH CONDITIONS, optionally one parenthesised note, optionally ", provisional", then the end of the cell, "as confirmed existing requirement", or a dash/semicolon/colon followed by free text. A withdrawing word (superseded, revoked, rejected, withdrawn, replaced, ...) in the note or the free text, or a note holding not/no/pending/proposed/draft/expired, means not accepted; plain free text such as "no Xcode 27-only features" does not. Known limit: log IDs that do not end in a digit (D10-RES, D-07b, D-09(a), C18-UI) never match; nothing in spec/decisions.toml uses them. The
  status column is forgotten at the end of each table; code blocks and HTML comments are ignored; the last row
  of an ID wins (the real log records AWAITING first and ACCEPTED later).
- **Approval line.** Every failing S-XC finding prints an `approval line:` with the exact `type`, `code`, `file`
  and `sha256` the owner has to add, unredacted.

## Round 4 rules (re-review of 93ab356)

- **Flag settings.** Every setting whose name contains `FLAGS` (OTHER_*, WARNING_*, PER_ARCH_*, `*_normal`,
  conditional keys) is change-detected: a new, changed or removed value is an S-XC-001 change finding, in the
  project file and in an xcconfig. This list of settings is an allowlist by name only; a setting that does not
  contain `FLAGS` but names a tool is only covered when it is in `WATCH_CHANGE` or carries a dangerous word.
- **Dangerous words** (superseded by Round 5). A value is split into words (at white space and commas) and a word is dangerous when it
  starts with `-load-plugin`, `-Xfrontend`, `-fplugin`, `-Xclang`, `-fpass-plugin`, `-plugin`, `-fuse-ld`,
  `--ld-path`, `-tools-directory`, `-lto_library`, `--prefix` or `-B`, or is `-load` / `-load=...` (for `-mllvm`).
  Matching whole words means text that merely contains such a name (a bundle id) is not a finding. A dangerous
  word in any setting is S-XC-001, so it cannot be moved to another key.
- **Fail closed (S-XC-000).** In every checked key (flag settings, `WATCH_CHANGE` keys, `ENABLE_HARDENED_RUNTIME`,
  `ENABLE_APP_SANDBOX`, `RUNTIME_EXCEPTION_*`) a value is rejected when it holds a variable reference other than
  `$(inherited)`, `$(SRCROOT)`, `$(PROJECT_DIR)` (the braced form and a bare `$NAME` included), a word starting with
  `@`, or a quote, backquote or backslash inside a word. One pair of double quotes around the whole value is
  removed first. `CODE_SIGN_IDENTITY` is free text, so only the variable rule applies. `CODE_SIGN_ENTITLEMENTS`
  also rejects a bare `$NAME`.
- **What this does not cover.** The check reads the text of the setting. How Xcode expands variables, quotes and
  response files is not tested here; the rules above reject the forms where that matters instead of modelling them.
  Settings outside the checked keys can hold anything that is not a dangerous word.
- **xcconfig order.** With an `#include` present, the ordered list of `#include` lines and of checked-setting names
  (not values) is compared with the base: moving or swapping includes is an S-XC-003 change finding. With or
  without includes, the ordered list of checked and flag lines (with values) is compared too, for the lines that
  exist on both sides: swapping or duplicating lines is an S-XC-003 change finding. New or removed lines have their
  own findings.
- **Package manifests.** At the top level only `import PackageDescription` and the exact binding
  `let package = Package(...)` are inside the vocabulary; any other top-level token counts as outside it (so a
  helper variable makes any later code change a finding). Inside a risky entry an identifier must be a member
  (`.name`) or an argument label (`name:`); a bare identifier used as a value, and any `\u{...}` escape in a string,
  cannot be classified (finding).
- **Deleted files.** Deleting a `Package@swift-*.swift` file is an S-XC-001 change finding (Package.swift itself is not).
- **Base configuration path.** The xcconfig path of `baseConfigurationReference` is resolved through the parent
  groups; a path outside the repository, or in another source tree, is S-XC-000.
- **Decision log Status** (superseded by Round 5). Negative or conditional words (not, no, pending, awaiting, proposed, draft, expired,
  expires, deprecated, on hold, suspended, `?`) in the note or the trailing text void an acceptance. One existing
  tail ("no Xcode 27-only features") is allowlisted. A later table without a Status column that lists the same ID
  counts as not accepted (fails closed).
- **Approval output.** Besides the `approval line:`, the gate prints a TOML snippet with quoted values to paste into
  `spec/approvals.toml` (add `id`, `approved_by` and `decision_log_ref`).
- **CODEOWNERS.** `/project/DECISION_LOG.md` is code-owned and in the gate's protected list (CODEOWNERS-003).

## Round 5 rules (re-review of 8c56393)

- **Response and config files.** In a checked value, a word or a comma-separated part (`-Wl,@file`) that starts with
  `@`, and any word or part starting with `--config` (clang config-file options, including `--config-system-dir=`
  and `--config-user-dir=`), is S-XC-000. Exception: `@rpath/`, `@executable_path/`, `@loader_path/` directly after
  `-rpath`, `-install_name` or `-dylib_install_name` in a comma list.
- **Tool and toolchain settings.** Every setting whose name ends in `_EXEC`, `_TOOL` or `ALTERNATE_LINKER`, and
  `TOOLCHAINS`, `LINKER_DRIVER`, `SWIFT_RESOURCE_DIR`, `YACC`, `LEX`, `DEVELOPER_DIR`, `PATH`, is change-detected
  (S-XC-001) and checked like a flag setting (S-XC-000 for foreign variables, `@`, quotes). `DT_TOOLCHAIN_DIR` and
  `SDKROOT` are change-detected only. In an xcconfig these are state findings like the other watched keys.
  `SRCROOT` and `PROJECT_DIR` are the allowed variables; setting either is S-XC-000.
- **Per-file compiler flags.** Any key with `flags` in its name outside `buildSettings` (`COMPILER_FLAGS` in the
  `settings` of a `PBXBuildFile` or any other object, every value of `additionalCompilerFlagsByRelativePath` of a
  `PBXFileSystemSynchronizedBuildFileExceptionSet`) is judged like a flag setting: new or changed is an S-XC-001
  change finding per object, and the value rules above apply (S-XC-000). Other per-object dictionaries in the model
  (`ATTRIBUTES`, `attributesByRelativePath`, `membershipExceptions`, `platformFiltersByRelativePath`, header lists)
  carry no flags; they are not compared.
- **Dangerous words.** Each word (split at white space and commas) is lower-cased and stripped of quote characters.
  It is dangerous when it starts with `-` and contains `plugin`, `-load`, `ld-path`, `use-ld`, `fuse-ld`,
  `lto_library`, `install-dir`, `tools-directory`, `--prefix`, `-xfrontend` or `-xclang`, or starts with `-B`.
  Words that do not start with `-` (a bundle id such as `org.x.app-plugins`) never match.
- **Decision log Status.** After `ACCEPTED` (optional `WITH CONDITIONS`, note, `, provisional`) only an exact tail
  from a fixed list counts (the tails the logs use today); any other text voids the acceptance. A non-ASCII
  character (other than the em dash in a listed tail) voids it. The note must hold no negative word.
- **Base configuration path.** A path part starting with `/` or `~`, also below a group, is S-XC-000.
- **Log text.** Non-printable characters in finding messages are written as escapes. A file name with a lone
  surrogate gets no TOML snippet (no valid TOML form).
- **CODEOWNERS.** `**/*.pbxproj` is code-owned and in the protected list (CODEOWNERS-004); the checks stay.
- **To confirm on the GitHub-hosted macOS runner.** The checks above read text. That Xcode honours these settings
  (tool and linker settings, `TOOLCHAINS`, `DEVELOPER_DIR`, per-file flags, `@file` and `--config` handling in
  `-Wl,`) is to be confirmed with an `xcodebuild -dry-run` on the runner; the settings are checked here.

## Limits and notes

- Settings are read from the project file and from `.xcconfig` files separately. An xcconfig cannot be
  resolved (no `#include` resolution, no target-to-xcconfig precedence), so any watched key in any xcconfig
  is a finding, and any change of a configuration's `baseConfigurationReference` is a finding.
- A script phase that runs a script file (`sh scripts/build.sh`) is approved by its phase text only. Later
  edits to `scripts/build.sh` are not seen by this check: keep such files under code ownership. The same holds
  for a script phase that runs a file named by `inputPaths`.
- `CODE_SIGN_ENTITLEMENTS` is not resolved to a file: every `*.entitlements` file in the repository is
  scanned, and a value that does not end in `.entitlements` is S-XC-000.
- Entitlement approvals are per file, not per target; a file used by both Debug and Release carries one
  approval. The signed-artifact check below is the proof for the distribution build.
- Package manifests follow PKG-APPR-001 (owner decision, 2026-12-06), see the next section. Any change to
  `Package.resolved` or a test plan is still a finding.
- The exact Xcode behaviour for entitlement-generating build settings and the Apple old-style plist reader's
  escape rules should be confirmed on a macOS runner (`plutil -convert json`, `codesign -d --entitlements`).

## Follow-ups (recorded, not implemented)

Before `main`, required:

1. A required macOS CI check on the built and signed artifact: `codesign -dv --verbose=4` shows the runtime
   flag on every executable in the bundle; `codesign -d --entitlements :-` contains nothing forbidden for the
   configuration being checked (Debug may have `get-task-allow`; the distribution artifact must never be a
   Debug build). Owner: Aravind with Yazhini. Add a rule so the `-o runtime` option and this signature-check
   step cannot be removed from the workflow without a finding.
2. S-WF rules for `on: workflow_call`: today S-WF-009 rejects the trigger, so a called workflow cannot be
   used (fails closed). If `workflow_call` is allowed: callers pass no secrets (S-WF-007 already flags
   `secrets: inherit`), the called file must declare `permissions:`, and S-WF-010 keeps treating `inputs.*` as
   unsafe.
3. Cover files that a script phase runs (`scripts/*.sh`), by code ownership or a change-detected scan.
4. Confirm on a Mac that `ENABLE_APP_SANDBOX` and `RUNTIME_EXCEPTION_*` become entitlements at signing time,
   and that the Xcode writer never emits a pbxproj character outside the parser's unquoted set.

## Swift package manifests (PKG-APPR-001)

`Package.swift` and `Package@swift-*.swift` are Swift code, so the gate cannot parse them fully. It uses a
small stdlib-only lexer (comments dropped; strings, identifiers and brackets kept) and approval (S-XC-001)
is needed only for RISKY changes. Plain target, source, path, exclude, resource and product list edits pass.

Risky (finding), compared between base and head as "risky regions":
- dependencies: any `.package(...)` entry or `package:` label (url, path, version, revision, branch ...);
- plugins and macros: `plugin`, `plugins`, `macro`, `buildTool`, `command`, `prebuildCommand`, `buildCommand`;
- `unsafeFlags`, `.binaryTarget(...)`, linker settings (`linkerSettings`, `linkedLibrary`, `linkedFramework`);
- any string that starts with `-` (a compiler or linker flag, such as `-Xlinker`) and any string with
  interpolation `\(...)`;
- a region that is new, changed or removed counts (the count of identical regions must match the base);
- any change to `Package.resolved` (always).

Fail closed (finding) when the change cannot be classified safely:
- the file is not UTF-8, or the lexer fails (unterminated string or comment, unbalanced brackets,
  complex interpolation);
- the head adds more occurrences than the base of any identifier outside the known manifest vocabulary
  (`PKG_VOCAB` in `xcode_checks.py`). This catches `#if`, `import Foundation`, `Process`, `FileManager`,
  `func`, new variables and anything unfamiliar. Version names such as `v5_9` are accepted.
- a top-level declaration other than `import PackageDescription` and `let package = Package(...)`, a bare identifier
  used as a value in a risky entry, and a `\u{...}` string escape (round 4);
- a new manifest is compared with an empty base, so it passes only when it has no risky region and no
  construct outside the vocabulary.

Known limits: a comment-only change (including `swift-tools-version`) passes; the vocabulary is a fixed
list and a new valid PackageDescription API name is treated as risky until added; the approval hash covers
the whole file, so a later edit to the same manifest needs a new approval. This is a heuristic, not a Swift
parser, so reviewers (CODEOWNERS) still read manifest diffs. The same rule applies to the repository's own
packages and the app project.

## Failing test names in report evidence

For a failing test entry, the evidence in the report always starts with a line
`failing tests (N): name, name, ...` (and `known-issue tests (N): ...`), built from the structured runner
outcomes (Python runner JSON line, SwiftPM xunit and event stream), then the redacted log tail. Up to 40 names
are listed, then `... and N more`; the line is redacted and capped at 1500 characters. The gate self-test
result uses the same line.
