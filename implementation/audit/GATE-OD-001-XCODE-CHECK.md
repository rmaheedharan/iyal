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

- **Response and config files** (superseded by Round 6: the rule now applies to every setting, and the Mach-O
  exception is narrower). In a checked value, a word or a comma-separated part (`-Wl,@file`) that starts with
  `@`, and any word or part starting with `--config` (clang config-file options, including `--config-system-dir=`
  and `--config-user-dir=`), is S-XC-000. Exception: `@rpath/`, `@executable_path/`, `@loader_path/` directly after
  `-rpath`, `-install_name` or `-dylib_install_name` in a comma list.
- **Tool and toolchain settings** (superseded by Round 6: replaced by the allow-list of names, XC-ALLOW-001; the
  xcconfig state findings for these names stay). Every setting whose name ends in `_EXEC`, `_TOOL` or `ALTERNATE_LINKER`, and
  `TOOLCHAINS`, `LINKER_DRIVER`, `SWIFT_RESOURCE_DIR`, `YACC`, `LEX`, `DEVELOPER_DIR`, `PATH`, is change-detected
  (S-XC-001) and checked like a flag setting (S-XC-000 for foreign variables, `@`, quotes). `DT_TOOLCHAIN_DIR` and
  `SDKROOT` are change-detected only. In an xcconfig these are state findings like the other watched keys.
  `SRCROOT` and `PROJECT_DIR` are the allowed variables; setting either is S-XC-000.
- **Per-file compiler flags** (extended by Round 6: nesting and shape are checked, other names follow the
  allow-list). Any key with `flags` in its name outside `buildSettings` (`COMPILER_FLAGS` in the
  `settings` of a `PBXBuildFile` or any other object, every value of `additionalCompilerFlagsByRelativePath` of a
  `PBXFileSystemSynchronizedBuildFileExceptionSet`) is judged like a flag setting: new or changed is an S-XC-001
  change finding per object, and the value rules above apply (S-XC-000). Other per-object dictionaries in the model
  (`ATTRIBUTES`, `attributesByRelativePath`, `membershipExceptions`, `platformFiltersByRelativePath`, header lists)
  carry no flags; they are not compared.
- **Dangerous words.** Each word (split at white space and commas) is lower-cased and stripped of quote characters.
  It is dangerous when it starts with `-` and contains `plugin`, `-load`, `ld-path`, `use-ld`, `fuse-ld`,
  `lto_library`, `install-dir`, `tools-directory`, `--prefix`, `-xfrontend` or `-xclang`, or starts with `-B`.
  Words that do not start with `-` (a bundle id such as `org.x.app-plugins`) never match.
- **Decision log Status** (note rule superseded by Round 6). After `ACCEPTED` (optional `WITH CONDITIONS`, note, `, provisional`) only an exact tail
  from a fixed list counts (the tails the logs use today); any other text voids the acceptance. A non-ASCII
  character (other than the em dash in a listed tail) voids it. The note must hold no negative word (Round 6: the
  note must be one of the listed forms).
- **Base configuration path.** A path part starting with `/` or `~`, also below a group, is S-XC-000.
- **Log text.** Non-printable characters in finding messages are written as escapes. A file name with a lone
  surrogate gets no TOML snippet (no valid TOML form).
- **CODEOWNERS.** `**/*.pbxproj` is code-owned and in the protected list (CODEOWNERS-004); the checks stay.
- **To confirm on the GitHub-hosted macOS runner.** The checks above read text. That Xcode honours these settings
  (tool and linker settings, `TOOLCHAINS`, `DEVELOPER_DIR`, per-file flags, `@file` and `--config` handling in
  `-Wl,`) is to be confirmed with a scratch build on the runner (`xcodebuild -dry-run` is removed in Xcode 26.6); the settings are checked here.

## Round 6 rules (re-review of 522cc52)

Owner decision XC-ALLOW-001 (ACCEPTED, 2026-12-08) replaces the round-5 hunt for tool and library setting names.

- **Allow-list of setting names (XC-ALLOW-001).** `ALLOWED_SETTINGS` in `tooling/spec/xcode_checks.py` is the only
  place. A setting whose base name (condition `[...]` removed, compared case-insensitively) is on the list may be
  added, changed or removed without a finding. Any other setting that is new, changed or removed is S-XC-001
  (approvable): in the `buildSettings` of the project file, in the `settings` of a build file, and in an xcconfig,
  with or without a condition. Settings that have their own code keep it (`WATCH_CHANGE`: `CODE_SIGN_IDENTITY`,
  `CODE_SIGN_STYLE`, `OTHER_CODE_SIGN_FLAGS` S-XC-003; `CODE_SIGN_ENTITLEMENTS` and the other entitlement settings
  S-XC-004). A dangerous word in the value of any setting, also an allow-listed one, is still S-XC-001. Groups on
  the list, and nothing else:
  - names, identity and versions (`PRODUCT_NAME`, `PRODUCT_BUNDLE_IDENTIFIER`, `MARKETING_VERSION`,
    `CURRENT_PROJECT_VERSION`, `TEST_TARGET_NAME`; `DEVELOPMENT_TEAM` and `PROVISIONING_PROFILE_SPECIFIER` left the
    list in Round 7);
  - generated Info.plist values (`GENERATE_INFOPLIST_FILE` and four `INFOPLIST_KEY_*` names);
  - asset catalog names (app icon, accent colour);
  - deployment target and language versions or modes (`MACOSX_DEPLOYMENT_TARGET`, `SWIFT_VERSION`, strict
    concurrency, language standards, module and ARC switches);
  - optimization level and debug information (`SWIFT_OPTIMIZATION_LEVEL`, `GCC_OPTIMIZATION_LEVEL`,
    `DEBUG_INFORMATION_FORMAT`, `ONLY_ACTIVE_ARCH`, `ENABLE_TESTABILITY` and similar switches);
  - warnings and analyzer switches (`CLANG_WARN_*`, `GCC_WARN_*` as exact names, treat-warnings-as-errors,
    analyzer switches);
  - settings with their own state checks (`ENABLE_HARDENED_RUNTIME`, `ENABLE_APP_SANDBOX` and five
    `RUNTIME_EXCEPTION_*` names);
  - for a build file's own `settings`: `ATTRIBUTES` and `ASSET_TAGS`.
  No name on the list holds a path, a tool, a library, a plugin, a script, flags or a search path (a test checks the
  name parts). Not on the list on purpose: all `*FLAGS` settings, `CODE_SIGN_*`, `ARCHS`, `ALWAYS_SEARCH_USER_PATHS`
  (its name holds PATHS), `GCC_PREPROCESSOR_DEFINITIONS`, `LD_RUNPATH_SEARCH_PATHS`, `LD_DYLIB_INSTALL_NAME`,
  `TEST_HOST`, `BUNDLE_LOADER`, `ENABLE_USER_SELECTED_FILES` and the other entitlement-generating switches.
- **SDKROOT.** A plain value (`macosx`, `macosx26.0`) is no finding; any other value is S-XC-001.
- **Value rules for every setting.** S-XC-000 for a word, list element or comma part starting with `@` (below), a
  quote, backquote or backslash inside a word, a `--config` option, and a value that is not a string or a list of
  strings. The foreign-variable rule (only `$(inherited)`, `$(SRCROOT)`, `$(PROJECT_DIR)`) stays on the keys it had
  (flag, signing, tool and state keys). It is not applied to every setting: a normal project holds
  `TEST_HOST = $(BUILT_PRODUCTS_DIR)/...` and `PRODUCT_NAME = $(TARGET_NAME)`, and those would become findings
  that nobody can approve. The settings that are not allow-listed show their value to the owner as S-XC-001.
- **`@` words.** In every setting a word, list element or comma part starting with `@` is S-XC-000, except the
  tokens `@rpath/`, `@executable_path/`, `@loader_path/` (exact case), and only (a) as a word that does not follow
  a word starting with `-`, or (b) as the value of `-rpath`, `-install_name` or `-dylib_install_name` in a `-Wl,`
  list. In a `-Wl,` list a value that itself starts with `-` (an option used as the value of the previous option)
  is S-XC-000. The tokens are also S-XC-000 when any path of the snapshot (all tracked paths) has a directory
  segment named exactly `rpath`, `executable_path` or `loader_path`, compared case-insensitively.
- **Base configuration.** `baseConfigurationReferenceAnchor` + `baseConfigurationReferenceRelativePath` are resolved
  like `baseConfigurationReference` (through the anchor's parent groups): a change is S-XC-003; absolute, `~`,
  `..`, another source tree, not `.xcconfig`, a missing anchor object, only one of the two keys, or both forms
  together is S-XC-000. Every `.xcconfig` in the repository is scanned. An `XCBuildConfiguration` may only have the keys `isa`,
  `name`, `buildSettings`, `baseConfigurationReference` and the two anchor keys; any other key is S-XC-000.
- **Project root.** A non-empty `projectDirPath`, `projectRoot` or `projectRoots` on `PBXProject` is S-XC-000.
- **Size and run time.** A pbxproj or xcconfig larger than 8 MiB is S-XC-000 (real files are 10 KB to a few MB;
  the parser stays in seconds at that size). An oversized base counts as "nothing was there". The xcconfig order
  check builds its sets once (linear): a 40,000-line file takes about one second.
- **Decision log Status note.** The parenthesised note must be one of the forms the three logs use today
  (`owner, YYYY-MM-DD` with a real date, `team`, `team, technical`, `working assumption`, `verified`, `same`,
  `partial`, `bootstrap`, `architecture`, `Arul, team-level design`, `human mandate, 2026-12-06 session prompt`, the
  two longer team notes and the quoted owner note). Any other note leaves the row not accepted until the owner
  adds the form. Accepted counts are unchanged (60 on this branch, 35 on `m0/xcode-ci-f`, 69 on
  `m0/readiness-audit`).
- **Per-file settings shape.** In a build file's `settings` every value must be a string or a list of strings, and
  `settings` itself a dictionary; nesting or any other shape is S-XC-000. A key outside `ATTRIBUTES` /
  `ASSET_TAGS` is an S-XC-001 change finding. Nesting deeper than 8 levels in other objects is S-XC-000 (it was
  skipped silently).
- **Measured on the real project** (`Apps/macOS/IYAL.xcodeproj` from `origin/m0/xcode-ci-f`, project, scheme and
  entitlements together): against an empty base 14 findings, all approvable (4 S-XC-001, 8 S-XC-003, 2 S-XC-004),
  no S-XC-000, nothing for the allow-listed settings; against itself 0. Round 5 gave 12 on the same files.
- **Decision records.** `spec/decisions.toml` holds CODEOWNERS-004 and XC-ALLOW-001 (both ACCEPTED). The matching
  `project/DECISION_LOG.md` rows live on `m0/readiness-audit`; until they are on the base, the gate cannot cite
  them (fails closed).
- **To confirm on the GitHub-hosted macOS runner.**
  1. The clang driver expands `@file` arguments wherever they appear, so also after `-Xlinker` (not only in
     `-Wl,` lists): plant a response file at the path a token would name and run `clang -###` or a real link step;
     check the working directory of the link step.
  2. Whether Apple `ld` itself expands `@file`.
  3. The anchor attributes `baseConfigurationReferenceAnchor` and `baseConfigurationReferenceRelativePath`: which
     Xcode versions write them, how they resolve (relative to which group), and whether a configuration can
     use both forms.
  4. What `projectDirPath` and `projectRoot` change in Xcode 26.
  5. (Corrected in Round 7.) That the allow-listed names hold only SHAPED values (the value-shape table below),
     not "plain values": two of them (module name, Swift optimization level) reach the swift driver as a whole
     argument, and the driver expands `@file` in any position. Compare each shape with the Xcode 26 build-setting
     specifications (`.xcspec`) and confirm that no other name is needed by a standard new project.

## Round 7 rules (re-review of 5505c3f)

Round 6 reviews (Vignesh, Yazhini): CHANGES REQUIRED. The allow-list judged only the NAME; a value could still carry a
response file, and a symlink hid the token directory. Round 7 gives every allowed name a value rule and closes the
reference, token, base-configuration and signing gaps. Code: `tooling/spec/xcode_checks.py`; tests:
`Tests/Gate/test_neg_xcode_round7.py` (GATE-NEG-XCODE-009).

- **Value shapes (items R6-1b/c, R6-4, R6-5).** `VALUE_SHAPES` holds one rule per name of `ALLOWED_SETTINGS` (126
  names; a test checks that both have the same names). A value that does not match is NOT allow-listed: S-XC-001
  (approvable). If the name reaches a command line (`cmd`) and a word of the value could be an option or a path (it
  starts with `-`, `@`, `~`, `/` or `\`, or holds `/`, `\` or `..`), it is S-XC-000. One pair of outer double quotes
  is removed first; a list value is checked element by element. Allowed variable forms: `$(inherited)` everywhere; in
  the name-like shapes also `$(TARGET_NAME)`, `$(PRODUCT_NAME)`, `$(PRODUCT_NAME:c99extidentifier)` and
  `$(PRODUCT_NAME:rfc1034identifier)`. Any other reference makes the value miss its shape. Decisions: names do not
  accept `/` or `..`; Info.plist text names do not accept `/` either (a copyright line with a slash is S-XC-001);
  an apostrophe is plain text in the two Info.plist strings and misses the shape (S-XC-001, not S-XC-000) in
  `PRODUCT_NAME` and `TEST_TARGET_NAME`; an empty Info.plist string is normal (the template writes one). The state
  names (`ENABLE_HARDENED_RUNTIME`, `ENABLE_APP_SANDBOX`, `RUNTIME_EXCEPTION_*`) are YES/NO; a value outside the shape
  is not a second finding there, because their state checks already flag every value outside YES / NO /
  `$(inherited)` (the S-XC-000 rules still apply).

  | Name(s) | Rule |
  |---|---|
  | `PRODUCT_NAME`, `TEST_TARGET_NAME` | plain text (letters, marks, digits of any script, space, `. , : ! ? + - _ & ( ) # % =`); no `/` `\` `$` `@` quote, no `..`, first character a letter, digit or `_`, no word starting with `-`; name variable forms |
  | `PRODUCT_MODULE_NAME` | identifier `[A-Za-z_][A-Za-z0-9_]*`; name variable forms |
  | `PRODUCT_BUNDLE_IDENTIFIER` | reverse-DNS: two or more parts of `[A-Za-z0-9-]+` joined by dots; name variable forms |
  | `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION` | digits and dots, at most four numbers |
  | `MACOSX_DEPLOYMENT_TARGET` | digits and dots, at most three numbers |
  | `SWIFT_VERSION` | `N` or `N.N` |
  | `INFOPLIST_KEY_CFBundleDisplayName`, `INFOPLIST_KEY_NSHumanReadableCopyright` | plain text as above but `'` and the empty string allowed, `..` allowed, no `/`; name variable forms; does not reach a command line |
  | `INFOPLIST_KEY_LSApplicationCategoryType` | `public.app-category.<lower-case-and-hyphen>` |
  | `INFOPLIST_KEY_NSPrincipalClass` | identifier |
  | `ASSETCATALOG_COMPILER_APPICON_NAME`, `..._GLOBAL_ACCENT_COLOR_NAME` | `[A-Za-z0-9][A-Za-z0-9_.-]*`, no `..` |
  | `SWIFT_OPTIMIZATION_LEVEL` | exactly `-Onone`, `-O`, `-Osize`, `-Owholemodule` |
  | `GCC_OPTIMIZATION_LEVEL` | exactly `0 1 2 3 s fast z` |
  | `DEBUG_INFORMATION_FORMAT` | exactly `dwarf`, `dwarf-with-dsym` |
  | `SWIFT_COMPILATION_MODE` | `singlefile`, `wholemodule`, `incremental` |
  | `SWIFT_STRICT_CONCURRENCY` | `minimal`, `targeted`, `complete` |
  | `SWIFT_DEFAULT_ACTOR_ISOLATION` | `MainActor`, `nonisolated` |
  | `SWIFT_ACTIVE_COMPILATION_CONDITIONS` | space separated identifiers (and `$(inherited)`) |
  | `CLANG_CXX_LANGUAGE_STANDARD` | `gnu++NN`, `c++NN` (98 03 11 14 17 20 23 26 0x 1y 1z 2a 2b) or `compiler-default` |
  | `GCC_C_LANGUAGE_STANDARD` | `ansi`, `c`/`gnu` + 89 99 11 17 23, or `compiler-default` |
  | `MTL_ENABLE_DEBUG_INFO` | `YES`, `NO`, `INCLUDE_SOURCE` |
  | `CLANG_WARN_*`, `GCC_WARN_*`, `CLANG_ANALYZER_*` | `YES`, `NO`, `YES_ERROR`, `YES_AGGRESSIVE` |
  | every other allowed name (switches) | `YES` or `NO` |

- **Variable references in every setting (R6-1a).** Before the word rules every reference (`$(...)`, `${...}`, `$()`,
  nested, bare `$NAME`, `$$`) is removed as if it expanded to nothing; the words are checked after that. Any operator
  form (`:default=` and every other `:op` / `:op=`) is S-XC-000 in every setting, except the two normal forms
  `$(PRODUCT_NAME:c99extidentifier)` and `$(PRODUCT_NAME:rfc1034identifier)`. A `$(` or `${` that cannot be read as a
  reference is S-XC-000. `$(inherited)`, `$(SRCROOT)/x`, `$(BUILT_PRODUCTS_DIR)/...` still work.
- **`@` words (R6-1a, R6-2).** An `@` is allowed only as the first character of a Mach-O token, and only in
  `LD_RUNPATH_SEARCH_PATHS`, `LD_DYLIB_INSTALL_NAME`, `DYLIB_INSTALL_NAME_BASE` and `OTHER_LDFLAGS`, with the position
  rules of Round 6 (a word that does not follow an option word; the value of `-rpath` / `-install_name` /
  `-dylib_install_name` in a `-Wl,` list). An `@` anywhere else is S-XC-000: in any other setting, inside a word
  (`a@b`, `-Xlinker=@x`), in a later comma part. A bare token without a slash (`@rpath`) is still S-XC-000
  (`DYLIB_INSTALL_NAME_BASE = @rpath`, which framework targets use, therefore needs an owner decision; the app
  project has none).
- **Token directories (R6-2).** The check counts EVERY path segment, the last one (a file or a symlink) included,
  case-insensitively. Git stores a symlink as a leaf, so a symlink named `rpath` now blocks the tokens (S-XC-000).
  The check runs on every scan of the project file and xcconfigs, not only when the value changes. The Round 6 test
  that asserted a top-level path `rpath` is False was the bug and now asserts True.
- **Base configuration (Yazhini R6-3), both reference forms.** On the resolution chain only the source trees
  `<group>` and `SOURCE_ROOT` are accepted; any other (`TREE2`, `$(HOME)`, `BUILT_PRODUCTS_DIR`, `<absolute>` ...) is
  S-XC-000. A `$` in any path part (group path, file path, relative path) is S-XC-000. The resolved path must be a
  tracked `.xcconfig` of the snapshot (compared with the directory of the `.xcodeproj` as SRCROOT, case-insensitive),
  otherwise S-XC-000. A group chain deeper than 64 is S-XC-000.
- **Run time (R6-5).** `resolve_path` is cached per object and the chain is limited to 64, so the Round 6 review's
  shape (16,000 chained groups and 16,000 configurations, 3.4 MB; 284 s) scans in under a second.
- **Signing selection (R6-3, R6-4).** `DEVELOPMENT_TEAM` and `PROVISIONING_PROFILE_SPECIFIER` are off the allow-list
  and are change-watched with S-XC-003 like `CODE_SIGN_IDENTITY` and `CODE_SIGN_STYLE` (in an xcconfig a state finding).
- **Hardening (R6-6).** A pbxproj setting key must match `^[A-Za-z_][A-Za-z0-9_]*(\[[^\]\n]*\])*$`, otherwise
  S-XC-000 (a key with text after a condition, a space before `[`, a newline in the condition). The pbxproj state
  checks for `RUNTIME_EXCEPTION_*`, `ENABLE_APP_SANDBOX`, `ENABLE_HARDENED_RUNTIME` and `CODE_SIGN_ENTITLEMENTS` read
  names without regard to case, like the xcconfig checks.
- **Cross-project references.** A `PBXProject.projectReferences` entry is a build-time-code object (another project
  brings its own targets and scripts): a new or changed one is S-XC-001. A path that is absolute, uses `~` or `..`,
  a variable or a source tree other than `<group>` / `SOURCE_ROOT`, a missing `ProjectRef` object or a malformed list
  is S-XC-000.
- **Status note date (R6-6, not changed).** A note `owner, YYYY-MM-DD` with a real date in the future is still
  accepted. A check against today's date would make the gate depend on the wall clock (not deterministic). A
  deterministic check would compare with the commit date of the base commit, which is a new input of
  `decision_log_accepted` and a Git call in every mode (staged, working tree and push); it was not added this round.
  Documented limit: the owner reads the date when he accepts the row. Candidate for a later round.
- **Measured on the real project** (`Apps/macOS/IYAL.xcodeproj` from `origin/m0/xcode-ci-f`, project, scheme and
  entitlements): against an empty base 14 findings, all approvable (4 S-XC-001, 8 S-XC-003, 2 S-XC-004), no
  S-XC-000, nothing for an allow-listed setting; against itself 0 (same as Round 6). The new-project template's
  allow-listed lines give no finding (a test holds 48 of them).
- **Iniya (M1).** The note list of the decision-log Status rule is closed. When a new note form is needed, or when a
  new shape or token setting is needed by M1 (framework targets with `DYLIB_INSTALL_NAME_BASE = @rpath`, a new setting
  name), the gate must change first; the acceptance tests then follow.
- **To confirm on the GitHub-hosted macOS runner (Round 7 additions).**
  1. swift-driver `@file` expansion of a whole argument that comes from a build setting: which allow-listed names
     reach `swiftc`, `clang`, `actool`, `ld` or `codesign` as a standalone argument, and whether any of them
     expands `@file` (module name, optimization level, asset names, bundle identifier).
  2. Base-configuration resolution with custom source trees (`sourceTree` values other than `<group>` and
     `SOURCE_ROOT`, group-relative `path` with variables): that Xcode resolves nothing the gate rejects and nothing
     outside the repository.
  3. That `$(PRODUCT_NAME:c99extidentifier)` and `$(PRODUCT_NAME:rfc1034identifier)` are the only operator forms a
     standard project needs, and that `$(DYLIB_INSTALL_NAME_BASE:standardizepath)` is not written into a project.
  4. That the `.xcspec` default of every allow-listed name matches its shape (for example `MTL_ENABLE_DEBUG_INFO`,
     `SWIFT_COMPILATION_MODE`, `GCC_C_LANGUAGE_STANDARD` values written by Xcode 26).

## Round 8 rules (re-review of 6141c2e)

Round 7 reviews (Vignesh, Yazhini): CHANGES REQUIRED. Iniya: ACCEPT. A name variable such as `$(TARGET_NAME)` takes its
text from the target object, which the gate did not check; the reference reader accepted any text inside a reference
and was slow on deep nesting. Code: `tooling/spec/xcode_checks.py`; tests: `Tests/Gate/test_neg_xcode_round8.py`
(GATE-NEG-XCODE-010). The exact reviewer strings are in the private notes (DOC-SEC-001); every one of them is a test in
both file types, with neutral names.

**Test runner.** `python3 -B -m unittest discover -s Tests/Gate` is the canonical runner (stdlib only, no pytest). The
quality gate and every count in this document come from it. Other runners are not supported.

1. **Target names (R7-1, both reviewers).**
   - (a) The shapes of names that reach a command line no longer allow a bare `$(TARGET_NAME)` or `$(PRODUCT_NAME)`.
     `PRODUCT_MODULE_NAME` allows an identifier or `$(PRODUCT_NAME:c99extidentifier)`. `PRODUCT_BUNDLE_IDENTIFIER`
     allows reverse-DNS parts (each part starts with a letter or digit) where a part may be
     `$(PRODUCT_NAME:rfc1034identifier)`; the value must not START with that reference (rfc1034identifier turns `_`
     into `-`, so a product name `_Ifoo` would give the option `-Ifoo`), and a value that starts with it is S-XC-000.
     `PRODUCT_NAME = $(TARGET_NAME)` (the normal template) and `TEST_TARGET_NAME = $(TARGET_NAME)` stay allowed; the
     two Info.plist texts allow `$(PRODUCT_NAME)` and `$(TARGET_NAME)` (they do not reach a command line). A bare
     `$(PRODUCT_NAME)` or `$(TARGET_NAME)` anywhere else misses the shape (S-XC-001; an enum name: S-XC-000, item 4).
   - (b) Every target `name` and `productName` (every object whose `isa` ends in `Target`) is checked: S-XC-000 for a
     non-string, a control character, `@`, `/`, `\`, `..`, a quote (`"`, `'`, backquote), `$`, or a word that starts
     with `-`. (`$` is added to the list in the task: a variable in a target name would be expanded again.) A miss of
     the PRODUCT_NAME text shape (empty, starts with `.` or a symbol, other punctuation, longer than 1024) is S-XC-001.
   - A new or changed target name or productName is a CHANGE FINDING (S-XC-001, digest over the object id and both
     names), not part of the link digest. Why: the link digest (S-XC-003) is about which configuration list and product
     type a target has, and changing its inputs would invalidate approvals that exist; a rename is a different fact,
     reviewed as a name, and the new finding also covers a new target. A hostile name is S-XC-000 whether or not it
     changed (the base can already hold a module name line that reads it).
   - Effect on the real project: against an empty base 17 findings (7 S-XC-001, 8 S-XC-003, 2 S-XC-004; the three new
     ones are the three target names), no S-XC-000; against itself 0.
2. **Reference syntax (R7-2).** One pass with a stack (`parse_refs`). After inner references are removed a body must be
   `[A-Za-z0-9_]+` or `NAME:op` with a plain word as `op`; the closer must match the opener (`$(`...`)`, `${`...`}`);
   a normal operator form with a nested reference inside is an operator form (the nested text may write the operator).
   Anything else is S-XC-000 in every setting and both file types, including spaces, `@`, `/`, quotes, an empty body
   and an unclosed reference.
3. **Performance (Yazhini R7-3).** The reader is linear. More than 8 levels of nesting, or more than 256 references in
   one value, is S-XC-000 and parsing stops there. `foreign_vars` reads the same parse (the old regex was quadratic on
   an unclosed run). A value longer than 1024 characters misses every shape without being read character by
   character. Timing test: a 8 MiB xcconfig of nested openers, of closers and of plain text each takes about 1.2 s on
   the development machine (limit in the test: 15 s); a 120 KB project-file value is also checked.
4. **Hardening.** Each bundle id part starts with a letter or digit (and the rfc1034identifier `_` to `-` case is
   tested). A single-value name accepts a string only (a list misses the shape: S-XC-001); only the identifier list
   (`SWIFT_ACTIVE_COMPILATION_CONDITIONS`) accepts a list. An enum name (optimization level and the other fixed word
   lists, the YES/NO switches) with any reference other than `$(inherited)` is S-XC-000. NUL, the other C0 controls
   (all but TAB, LF, CR) and DEL are S-XC-000 in a project file and in an xcconfig (whole file); a decoded value that
   holds one (an escape like `\U0001`) is S-XC-000 too.
5. **Hidden word (Iniya minor 1).** `dangerous_flag` now also reads the value with the references removed, so
   `$(X)-fuse-ld=lld` (no `@`, no slash) is seen as the option it becomes. Tests: unchanged xcconfig lines in a
   non-listed setting give the every-run S-XC-001 finding, a per-file setting gives the change finding, and each fails
   if the stripping is taken out (checked by reverting it once). The unit test runner is stated above (Iniya minor 3).
6. **Owner decision (CLOSED 2026-12-19 by XC-RPATH-001, see that section): `DYLIB_INSTALL_NAME_BASE = @rpath` (bare).** Stays S-XC-000 (as everywhere) until the owner
   decides at M1, when a framework target needs it. Both reviewers recommend: allow exactly `@rpath` as the WHOLE value
   of `DYLIB_INSTALL_NAME_BASE` only (exact case, no other text or reference), still under the token-directory rule,
   and still S-XC-001 when new or changed (the setting is not allow-listed). No general bare-token rule. `@rpath/`
   works today. A test holds the current behaviour; changing it needs the owner decision and a gate change first.
7. **Not changed.** Round 7 limits stay (run-time resolution, a date after today in a decision cell, and so on).

**Changed old expectations (reason for each; no test was weakened or deleted).**
- `test_neg_xcode_round7.TestValueShapes.test_variable_forms_in_the_name_settings`: `PRODUCT_BUNDLE_IDENTIFIER =
  io.example.$(TARGET_NAME)` moved from "clean" to "misses the shape (S-XC-001)" (item 1a).
- `...TestValueShapes.test_list_values_are_checked_element_by_element`: `SWIFT_VERSION = ("5.0", "6.0")` was clean, now
  S-XC-001 (item 4: single-value names accept a string only).
- `...TestRealProjectAndTemplateStayClean.test_the_real_project_gives_the_same_findings_and_nothing_for_allowed_lines`:
  14 findings against an empty base became 17 (+3 S-XC-001 for the three target names, item 1b). Against itself still 0.
- `test_neg_xcode_round5.TestEscapingAndToml.test_control_characters_in_a_value_do_not_reach_the_log`: an ESC character
  in an xcconfig value gave S-XC-003 and now gives S-XC-000 (item 4, C0 controls). It still checks that the raw
  character is not in the log (and now looks for `U+001B` in the message instead of `\x1b`).

- **To confirm on the GitHub-hosted macOS runner (Round 8 additions).**
  1. Does Swift Build split a list setting into words BEFORE references are read (so that a reference that expands to
     several words, or to nothing, changes the word boundaries)?
  2. Does Swift Build reject a module name that is not an identifier before it reaches the swift driver
     (`-module-name`)? Which tools take `$(PRODUCT_MODULE_NAME)` and `$(PRODUCT_BUNDLE_IDENTIFIER)` on a command line
     as text (the `EXUtil` and `AppIntentsNLTraining` specs)?
  3. Does the target name reach `actool` as `--target-name $(TARGET_NAME)` (asset catalog compiler spec), and does
     `actool` or any other tool read `@file` or an option from it?
  4. Does `rfc1034identifier` always turn `_` into `-` and never produce an empty part (the bundle id rule rests on
     it)?

## Round 9 rules (re-review of c5bda6b)

Small round: one missing test and the fixes both round-8 reviewers asked for before merge.

1. **Length limit tests (Iniya).** A single-value setting of 1024 characters (PRODUCT_NAME, PRODUCT_MODULE_NAME) is clean
   in both file types; 1025 is S-XC-001. A target name of 1024 characters matches the shape; 1025 is S-XC-001 with
   "does not match". Each test fails if the length check is removed (checked by removing it).
2. **A shape miss is approved once (Vignesh R8-1).** Chosen: report the miss only when the name is new or changed, not
   a state finding. Reason: the approval digest already covers the name text, so a changed name always needs a new
   approval, and an unchanged name was approved when it appeared. A state finding would need approval entries to
   stay for ever and would report text that nobody changed. A hostile name is never approved: it stays S-XC-000 on
   every run. A whole-gate test uses one approval across two later commits.
3. **Object kinds (Yazhini R8-1).** S-XC-000 when an object has no string `isa`; a configuration-list entry is not an
   XCBuildConfiguration (or is missing); a project `targets` entry is not a PBXNativeTarget, PBXAggregateTarget or
   PBXLegacyTarget (or is missing); an object that holds `buildSettings` is not an XCBuildConfiguration.
4. **Bare `$NAME` in an enum setting is S-XC-000 (Vignesh R8-2),** like `$(NAME)`.
5. **Name settings (Vignesh R8-3, Yazhini R8-4).** TARGET_NAME, EXECUTABLE_NAME, WRAPPER_NAME, FULL_PRODUCT_NAME,
   EXECUTABLE_PREFIX, EXECUTABLE_SUFFIX, WRAPPER_EXTENSION and PROJECT_NAME get the target-name danger rule when set
   as build settings (a word starting with `-`, `@`, `/`, backslash, `..`, a quote, a control character). Each
   variable reference is first replaced by a plain letter, so `$(PRODUCT_NAME).app` stays fine. Both file types.
6. **Hex data literal `<...>` in a project file is S-XC-000** (parse error, fail closed). A quoted string that only
   looks like data is plain text.
7. **Control, line and paragraph separators.** Every Cc, Zl and Zp character in a decoded value (project file or
   xcconfig) is S-XC-000. TAB, LF and CR stay allowed in a value, as before (a TAB is white space in an xcconfig value;
   `\n` is how a project file writes a line end). In a target name every Cc was already S-XC-000.

**Changed old expectations (no test was weakened or deleted).**
- `test_neg_xcode_round8.TestTargetNames.test_a_name_that_misses_the_shape_is_S_XC_001_even_when_unchanged` is now
  `..._when_new_or_changed_only`: an unchanged miss gives no finding; a changed or new one still gives S-XC-001 with
  "does not match" (item 2). Reason: Vignesh R8-1.
- `test_meta`: the number of catalogued gate test files is 20 (GATE-NEG-XCODE-011).

**Recorded for a later round (not done now).**
- Vignesh R8-4: a leading `_` in a name (rfc1034identifier turns it into `-`); invisible and bidi characters in finding
  messages.
- Yazhini R8-5: scheme `BuildableName` and `BlueprintName`, the product reference path, scheme command-line
  arguments, `customLLDBInitFile`.

- **To confirm on the GitHub-hosted macOS runner (Round 9 additions).**
  1. Do any tools take a project-file object of an unknown or missing `isa` (Xcode should refuse it; not confirmed)?
  2. Can a build setting override TARGET_NAME, and where does it reach a command line (`--target-name` of actool)?
  3. Do the scheme names (`BuildableName`, `BlueprintName`), the product reference path, scheme command-line
     arguments or `customLLDBInitFile` reach a tool command line as text?

## Round 10 rules (re-review of bbb1c2a)

Round 9 was accepted by Iniya (792 OK), Vignesh and Yazhini. Only the pre-merge items below were changed.

1. **Leading reference in a name setting (R9-1, both reviewers).** `name_value_danger` also checks the form where each
   variable reference expands to nothing. Only the leading rule applies to that form: a word that starts with `-` or
   `@` is S-XC-000 (the `..` rule is not applied, so `$(PRODUCT_NAME).$(X).app` stays clean). `$(PRODUCT_NAME)` and
   `$(TARGET_NAME)` (also with braces) were assumed never empty, so in this form they counted as a
   letter and `$(PRODUCT_NAME)-helper` stays clean. **Correction (Round 11): that premise was not true** (nothing
   checked that PRODUCT_NAME and TARGET_NAME cannot be empty, and nested forms matched too); see Round 11. Any other leading reference (`$(X)-Xfoo`, `$(A)$(B)-Xfoo`,
   `X $(A)-Xfoo`) is S-XC-000 in both file types for all 8 name settings.
2. **Separators in target names (Vignesh R9-2, Yazhini R9-4b).** `target_name_danger` uses `has_odd_char` (Cc, Zl and Zp,
   as the value rule does). U+2028 and U+2029 in a target `name` or `productName` are S-XC-000 on every run, not a
   one-time S-XC-001.
3. **Shape of the project (Yazhini R9-2).** A PBXProject whose `targets` is present but not a list, and a `rootObject`
   that is missing or does not point to a PBXProject object, are S-XC-000.

**Changed old expectations.** None of the existing tests changed. `test_meta`: the number of catalogued gate test files
is 21 (GATE-NEG-XCODE-012, `Tests/Gate/test_neg_xcode_round10.py`).

**Recorded for a later round (not done now).**
- Vignesh R9-3: the target kind (`isa`) is not part of the link digest, so changing a target from native to aggregate
  with the same id, name and product type gives no finding. Adding it invalidates existing link approvals, so the
  owner decides when to do it.
- Yazhini R9-3: configuration `name` values and `defaultConfigurationName` get no target-name danger rule.
- Yazhini R9-4a: LF and CR stay allowed in settings that are not on a list (for example path settings). Later: S-XC-000
  everywhere except named free-text settings.

**To confirm on the GitHub-hosted macOS runner (Round 10 addition).**
- Does a configuration object `name` ever become `$(CONFIGURATION)` as a whole command-line argument? In the specs it
  only appears as a path part (`$(BUILD_DIR)/$(CONFIGURATION)`); if it can be a whole argument, the configuration-name
  item above becomes pre-merge for the next milestone.

## Round 11 rules (re-review of 7079bce)

Vignesh and Yazhini both found R10-1: the "never empty" allowance could be bypassed.

1. **Only a top-level literal reference is never empty.** In `name_value_danger`, only `$(PRODUCT_NAME)`,
   `${PRODUCT_NAME}`, `$(TARGET_NAME)` and `${TARGET_NAME}` in the original text, outside any other reference, exact
   case, no operator, no spaces, count as a letter. They are replaced once, before the reference-removal loop; inside
   the loop references are only removed. So `$(PRODUCT_NAME$(A))-Xfoo`, `$(PRODUCT_$(Y)NAME)-Xfoo`,
   `$(PRODUCT_NAME:lower)-Xfoo` and `$($(PRODUCT_NAME))-Xfoo` are S-XC-000. For a TARGET_NAME value nothing counts as
   never empty (PRODUCT_NAME defaults to `$(TARGET_NAME)`, so a TARGET_NAME built from it can be empty).
2. **The premise is now checked.** A PRODUCT_NAME or TARGET_NAME build setting (project file or xcconfig, any
   condition key, lower-case keys too) whose value could be empty is S-XC-000. Could be empty: empty, white space
   only, or only references other than `$(inherited)` (and, for PRODUCT_NAME, exactly `$(TARGET_NAME)` /
   `${TARGET_NAME}`). An empty or blank target `name` or `productName` is S-XC-000 on every run.
3. Normal values stay clean: `$(PRODUCT_NAME)-helper`, `$(PRODUCT_NAME).app`, `lib$(PRODUCT_NAME).dylib`,
   `$(PRODUCT_NAME)$(EXECUTABLE_SUFFIX)`, `PRODUCT_NAME = $(TARGET_NAME)`. The real-project fixture is unchanged
   (17 findings against an empty base, 0 against itself).

**Changed old expectations (2, both follow from the new rules).**
- `test_neg_xcode_round8` `test_a_name_that_misses_the_shape_is_S_XC_001_when_new_or_changed_only`: the empty name
  `""` was removed from its loop (an empty target name is now S-XC-000; covered in round 11 tests).
- `test_neg_xcode_round10` `test_a_leading_never_empty_reference_stays_clean`: for the key TARGET_NAME the values built
  from references (`$(PRODUCT_NAME)-helper`, `${TARGET_NAME}-helper`, `$(A)$(B)`) are no longer expected clean; a
  TARGET_NAME built from references can be empty (R10-1). All other keys are unchanged.

`test_meta`: 22 catalogued gate test files (GATE-NEG-XCODE-013,
`Tests/Gate/test_neg_xcode_round11.py`).

**Recorded for a later round (not done now).**
- Vignesh (pre-existing, from the general design): `PRODUCT_NAME = $(Y)` with Y an option word, used by another name
  setting, is only S-XC-001. Not changed in round 11.

## Round 12 rules (re-review of bb5bb60)

Vignesh found R11-1 and Yazhini confirmed it and found R11-2.

1. **R11-1: a list for PRODUCT_NAME or TARGET_NAME is S-XC-000.** In a project file, any list value (including the
   empty list `()`) for these two settings (any condition key, lower-case keys too) fails closed. Xcode templates
   never use a list there, and an empty list expands to an empty string, which skipped the empty-value rule.
2. **R11-2: one trailing `;` is removed in xcconfig.** Like Xcode's xcconfig parser (swift-build
   `MacroConfigFileParser.swift`, `parseNonListAssignmentRHS`, "Trim any trailing semicolon"), exactly one trailing
   `;` and the white space before it are removed from each setting value BEFORE all value checks (shapes,
   empty-value, danger, entitlements path). A second `;` stays part of the value (`PRODUCT_NAME = ;;` is not
   empty). The comment is cut first, then the `;`, as in Xcode (`PRODUCT_NAME = <TAB>; // c` is empty).
3. **Approval digests are stable.** The digest of a watched xcconfig setting still uses the original value text
   (with its `;`), so no existing approval changes. The state-code test looks at both the original and the trimmed
   value. A value that ended in `;` and was judged on the original text before can now be judged differently
   (for example `EXECUTABLE_NAME = -Xfoo;` and `CODE_SIGN_ENTITLEMENTS = x.entitlements;` are now read like Xcode
   reads them).
4. Normal values stay clean. The real-project fixture is unchanged (17 findings against an empty base, 0 against
   itself).

**Changed old expectations: one, test-only and narrower (Iniya).** `test_neg_xcode_round10`
`test_a_leading_never_empty_reference_stays_clean`: the TARGET_NAME skip was every value with a reference; it now skips
only the values that can be empty (`$(PRODUCT_NAME)-helper`, `${TARGET_NAME}-helper`, `$(A)$(B)`). So
`$(PRODUCT_NAME).$(X).app` and `$(A)x-y` are checked as clean for TARGET_NAME again (no S-XC-000 in either file type).
No other old expectation changed.

`test_meta`: 23 catalogued gate test files (GATE-NEG-XCODE-014, `Tests/Gate/test_neg_xcode_round12.py`).

**Runner question (macOS).** Confirm on a Mac that Xcode removes exactly one trailing `;` (and the white space
before it) from an xcconfig value, and not a second one, for example with `xcodebuild -showBuildSettings` on a
test project with `PRODUCT_NAME = Demo;;` and `PRODUCT_NAME = Demo ;`.

**Recorded for a later round (not done now).**
- Yazhini hardening note: invisible non-blank characters (for example U+200B) as a name value are not treated as
  empty. Not exploitable (not white space to Xcode); possible hardening is to fail closed on them.

## GATE-OD-002 (after the runner answers)

- R11-1 is answered on a runner: Xcode removes exactly one trailing `;` and the space or tab before it (`Demo;` and
  `Demo ;` give `Demo`, `Demo;;` gives `Demo;`). The gate's `xcc_trim()` does the same, and it removes only space and
  tab. A value that still ends in another Unicode space character after the trim is S-XC-000 (fail closed).
- The allow-list shape check and the plain-SDK check read the trimmed value. Whether a line is tracked (change sets
  and the order sequence) also uses the trimmed value. The line text and the digests keep the original value.
  Change-set and order digests of an xcconfig can therefore differ from earlier versions; they fail closed, and no
  xcconfig approval exists today.
- A binary (`bplist00`) entitlements file is S-XC-000. Xcode writes XML, and the binary reader has none of the XML
  checks.
- The gate prints per-stage elapsed times (`gate-stage-time`) and adds `stage_timings` to the reports. No decision
  uses them.

## XC-RPATH-001 (owner decision 2026-12-19, task M1-32)

- Exactly `DYLIB_INSTALL_NAME_BASE = @rpath` is allowed: the whole value is the string `@rpath` (exact case; no white
  space, quote, reference, list or other text), the setting name has the exact case (a condition such as
  `[sdk=macosx*]` is the same setting), and no tracked path has a segment named `rpath`, `executable_path` or
  `loader_path` (the Round 6/7 token-path rule). In an xcconfig the value is read after Xcode's trim (`xcc_trim`), so
  `@rpath;` counts. The setting is not allow-listed, so a new or changed value is still S-XC-001 (owner approval).
- Everything else stays S-XC-000: a bare token in any other setting, `@executable_path` and `@loader_path` without a
  slash, another case (`@RPATH`), extra text (`@rpath x`, `@rpath$(X)`), a list (`("@rpath")`), a quoted xcconfig
  value, and a lower-case setting name.
- New: a reference to `DYLIB_INSTALL_NAME_BASE` (any brace form, any case, with an operator or a nested reference
  inside) is S-XC-000 in every setting, because it would copy the bare token into another setting. A name built only
  from nested references (`$(DYLIB_$(X))`) is not seen by this rule; it is covered by the token-path rule (`@rpath`
  can read only a response file named `rpath`, and any tracked path with that segment turns the allowance off).
- Code: `BARE_RPATH_SETTING`, `bare_rpath_ok()` and the reference check in `checked_problems()` in
  `tooling/spec/xcode_checks.py`. Tests: `Tests/Gate/test_neg_xcode_rpath.py` (catalogued as GATE-NEG-XCODE-015 in
  `spec/tests.toml`; `test_meta` now expects 25 gate entries).
- Changed old expectations (owner decision, no test weakened): `test_neg_xcode_round7...test_a_bare_token_without_a_
  slash_stays_S_XC_000_everywhere` now expects S-XC-001 only for the one pair (`DYLIB_INSTALL_NAME_BASE`, `@rpath`);
  the other 11 pairs are unchanged. `test_neg_xcode_round8...test_a_bare_rpath_in_the_install_name_base_stays_S_XC_000_
  until_the_owner_decides` became `test_a_bare_rpath_is_allowed_only_in_the_install_name_base` (the two other settings
  stay S-XC-000). Item 6 of Round 8 below is closed by this decision.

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
   flag on every executable in the bundle; `codesign -d --entitlements - --xml <path>` (no `:`, which is deprecated; `--xml` is needed for plist output; read stdout only, because the `Executable=` line goes to stderr; an unparseable result fails closed) contains nothing forbidden for the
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
