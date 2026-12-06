# GATE-OD-001 contract: gate check for dangerous Xcode settings

Status: implemented in the gate (session 4). Owner decision GATE-OD-001 (2026-12-06): a gate check, not CODEOWNERS.
Code: `tooling/spec/xcode_checks.py` (pure scan) and `Run.xcode_check` in `tooling/spec/gate.py`.

## What is checked

Files: every `*.pbxproj`, `*.xcscheme` and `*.entitlements` in the snapshot (staged blobs in `commit`
mode, the pushed commit in `push` mode, working files otherwise). Base: `--base`, or `HEAD` in `commit`
mode. No base (first commit) means every script counts as new.

| Code | Meaning | Always or on change |
|---|---|---|
| S-XC-000 | File cannot be parsed or read (fail closed) | always, cannot be approved |
| S-XC-001 | `PBXShellScriptBuildPhase`, `PBXBuildRule` script or `PBXLegacyTarget` tool that is new or changed | on change |
| S-XC-002 | `ExecutionAction` inside `PreActions` or `PostActions` of a scheme, new or changed | on change |
| S-XC-003 | `ENABLE_HARDENED_RUNTIME` is NO anywhere; or a configuration of an application or tool target does not end up with `YES` | always |
| S-XC-004 | Entitlement `app-sandbox` false, or `get-task-allow`, `cs.disable-library-validation`, `cs.allow-unsigned-executable-memory`, `cs.allow-jit`, `cs.allow-dyld-environment-variables`, `cs.disable-executable-page-protection` true; or `CODE_SIGN_ENTITLEMENTS` value new or changed | entitlements always; the setting on change |

All codes are FAIL in every mode (exit 11, `static` stage).

## How "new or changed" is decided

Content is compared with the same file at the base, not by object id. A script is unchanged only if its
exact content (shell path plus script text) exists in the base file. An unparseable base counts as empty.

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
decision_log_ref = "<decision id>"
```

The gate message prints the exact `sha256` to use. What is hashed (UTF-8):

- S-XC-001 script phase or build rule: the decoded script text. The raw text between the quotes is also
  accepted. Legacy target: `buildToolPath` + space + `buildArgumentsString`.
- S-XC-002: the `ExecutionAction` element as XML, from `xml.etree.ElementTree.tostring` without trailing text.
- S-XC-003 and S-XC-004 settings: the line `KEY = VALUE;`, for example `ENABLE_HARDENED_RUNTIME = NO;`.
  A missing setting uses `ENABLE_HARDENED_RUNTIME = <missing>;`. An entitlement uses `key = true;` or `key = false;`.

Rules (same machinery as other approvals, `validate.xcode_approved`): the approval must be new since the base
(single use, `_USED_APPROVAL_IDS`), `approved_by` must be a listed human approver (never an agent), and
`decision_log_ref` must be set. `code`, `file` and `sha256` must all match. S-XC-000 cannot be approved.
An `xcode_setting` approval without `code`, `file` or `sha256` is V-SPC-004.

## Limits and notes

- The `.pbxproj` parser is a small stdlib parser for the old-style plist. It handles comments, quoted
  strings with escapes, and data literals. Duplicate keys in one dictionary are an error (fail closed).
- Hardened runtime is read from the target configuration, then from the project configuration with the same
  name. It is not read from `.xcconfig` files. Set it in the project file.
- Only `application` and `tool` product types must have it ON. Any `NO` is flagged for every target.
- XML files with `<!ENTITY` declarations are rejected as S-XC-000.
