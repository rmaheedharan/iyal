# M0-06d — Review of the gate's security checks (`m0/quality-gate` @ 577821d) and SPK-TOOL-01 workflow (`spike/tool-01` @ 38f5c05)

> Persisted by Arul, 2026-12-06. Reviewer: Yazhini (independent, read-only). Fix status: B1 FIXED in `m0/quality-gate` 7069514; B2–B5 and R1–R7 OPEN. Exploit-level details are held outside the public repository (DOC-SEC-001).

**Status: DONE.** Read-only review; I created and changed no files.

**Verdicts**
- **Part 1, the gate's never-deferrable security checks:** CHANGES REQUIRED before M0-10. The stdlib scanner is acceptable as an interim control only once B1–B5 below are fixed.
- **Part 2, Aravind's spike workflow and project:** APPROVED WITH NON-BLOCKING NOTES.

## Evidence (commands run, real output)
- **Action pins.** `git ls-remote https://github.com/actions/checkout 'refs/tags/v6*'` returned `d23441a48e516b6c34aea4fa41551a30e30af803 refs/tags/v6.1.0`, also `refs/tags/v6`. `git ls-remote https://github.com/actions/upload-artifact 'refs/tags/v7*'` returned `cf430e030ddbb5b0abf93d22962f4752f3646cd9 refs/tags/v7.0.2`, also `refs/tags/v7`. Neither tag has a `^{}` entry, so both are lightweight tags and each SHA is the commit itself. **Both pins verified.**
- **No tests for the security checks.** `grep -rln 'S-SEC|S-WF|secret' Tests/` in the gate worktree found nothing. The 43 gate tests cover `spec` only.
- **History scan.** I ran `git log -p --all` with GitHub-token, AWS, Anthropic and private-key regexes over `/home/user/iyal` (0 matches) and `/home/user/wt/tool` (1 match). The one match is the scanner's own regex line in `static_checks.py`, a false positive. **No secrets in history today.**
- **Xcode project.** `project.pbxproj` has no shell-script build phases and no remote Swift packages. It sets `ENABLE_USER_SCRIPT_SANDBOXING = YES`, `CODE_SIGN_IDENTITY = ""`, and both `ENABLE_HARDENED_RUNTIME` and `ENABLE_APP_SANDBOX` to `NO`. Bundle ID is `io.github.rmaheedharan.iyal`, deployment target 26.0, `SWIFT_VERSION = 6.0`.

## Part 1 — Gate security checks (`tooling/spec/static_checks.py`, `gate.py`)

**What is right.**
- Commit mode scans the staged blob (`:0:`), so it checks what is actually being committed, including with temporary-index commits.
- Findings report the path and pattern name only, never the secret.
- Reports are written outside the repo.
- `git status --porcelain --ignored` is compared before and after the run.
- `NOT_RUN`/`DEFERRED_TO_CI` can never produce ALLOW.
- `release` mode fails closed.

**Blockers for M0-10. All are Technical recommendations implementing D-03 and YZ-06.**

| ID | Severity | Location | Finding | Required fix |
|---|---|---|---|---|
| B1 | **High** | `static_checks.py` `secret_scan`, `changed_paths`, `tracked_build_outputs`; `gate.py` `Git.lines`, `show_bytes` | **Path handling fails open.** For some legitimate file names, the git output is parsed in a way that makes S-SEC skip the file silently, and S-PP and S-OUT fail to match it. Details in the private section. | Use NUL-separated git output everywhere. Treat an unreadable staged blob or an unreadable file as **FAIL**, never as skip. Add `T` to `--diff-filter`. |
| B2 | **High** | `gate.py` `stage_static` in `pr` mode | Only the head tree is scanned. A secret added in one commit of a PR and removed in a later one passes, yet it stays public in the branch and PR refs. | In `pr` mode, scan every commit in `base..head` (`git log -p`). Add a **pre-push** hook that scans the commits being pushed. |
| B3 | **High** | `Tests/Gate/` | The never-deferrable checks (S-SEC, S-WF, S-PP, S-HOOK, S-OUT) have **zero** negative tests. | Iniya adds fixtures per rule: one positive and one negative for each pattern, a non-ASCII file name, a secret added then removed in history, and each workflow rule in B5. Gate selftest must cover them. |
| B4 | **Medium** | `PROTECTED_GLOBS` | The list diverges from design §1.5, which says `spec/**`. Not protected today: `spec/tests.toml` (the expected test inventory behind skip detection), `spec/schema/**`, `Tests/Gate/**`, `Tests/Fixtures/Secrets/**`, `scripts/install-hooks`, `.gitattributes`, `.gitmodules`, `.gitignore`. | Protect `spec/**`, `scripts/**`, `Tests/Gate/**`, `Tests/Fixtures/Secrets/**` and the three dotfiles. Generate CODEOWNERS from this one list, or add a gate check that the two match. |
| B5 | **Medium** | `workflow_lint` | Too narrow. S-WF-003 misses other ways of referencing secrets. S-WF-002 checks only the top-level block. | Add these rules: <br>• secrets referenced any way, including `secrets: inherit`; <br>• job-level `permissions` granting any write scope, `write-all` or `id-token: write`; <br>• `workflow_run`, `issue_comment` and `pull_request_review*` triggers; <br>• `${{ github.event.* }}`, `github.head_ref` or `inputs.*` inside `run:`; <br>• `runs-on: self-hosted`; <br>• `docker://` images not pinned by `@sha256:` digest; <br>• `ACTIONS_ALLOW_UNSECURE_COMMANDS`; <br>• `cancel-in-progress: true` without a PR-only condition. <br>In commit mode, lint the **staged** workflow content, not the working tree. |

**Is the stdlib scanner acceptable for now? Yes, conditionally.** It is acceptable for M0 once B1–B3 are fixed. Today the only live secret is the bot PAT, a classic `ghp_` token, and the scanner covers that format. Before M0-10 or any dev use of provider keys, also:
- **R1 — the strongest control.** The owner enables GitHub **secret scanning and push protection** in the repo settings. These are documented as free for public repos (UNVERIFIED for this repo; the owner confirms in settings). This is server-side and cannot be bypassed by skipping local hooks. **Deferred decision (human setting).**
- **R2.** Widen the patterns:
  - accept `_` and `-` in the body after `sk-proj-`;
  - credentials embedded in URLs (`https://user:token@`);
  - unquoted `KEY=value` assignments in `.env` and YAML;
  - a file-name denylist: `*.p12`, `*.pfx`, `*.p8`, `*.mobileprovision`, `*.pem`, `*.key`, `id_rsa*`, `id_ed25519*`, `.env*`, `.netrc`, `.git-credentials`.

  Report a FAIL instead of silently skipping files over 2 MB.
- **R3.** gitleaks or an equivalent is a **human dependency decision**, due before M5 (provider keys).
- **R4.** Do not allowlist secret fixtures by path. Build fake secrets at test runtime, for example by string concatenation, so `SECRET_ALLOW_GLOBS` can be removed. Until then the fixture path must be protected (B4).
- **R5.** Pin action SHAs against a reviewed, protected list such as `spec/action-pins.toml`, checked with `ls-remote` in CI. A bare 40-hex SHA can also resolve to a commit in a fork of the action's repository.
- **R6.** S-HOOK checks only `core.hooksPath`. It should also check that `.githooks/pre-commit` is executable and matches HEAD. This is low priority: CI is the authority.
- **R7.** Test log tails (`text[-2000:]`) go into reports and artifacts unredacted. Pass them through the secret regexes before writing.

**Low.** `gate.py` catches only `EnvMissing`. Any other exception, for example a workflow file that is not valid UTF-8, exits 1 without writing a report. That is still fail-closed, but the exit code and evidence are not documented.

## Part 2 — SPK-TOOL-01 workflow and project: APPROVED WITH NON-BLOCKING NOTES

Checked and correct:
- **Pins:** both verified as above, with version comments.
- **Permissions:** top-level `contents: read`; no `secrets` references; checkout uses `persist-credentials: false`.
- **Triggers:** `push` to `spike/tool-01` only. There is no `pull_request_target`, no `workflow_dispatch` and no use of untrusted event data in `run:`.
- **Build:** `CODE_SIGNING_ALLOWED=NO`; DerivedData and the result bundle go to `$RUNNER_TEMP`; a clean-tree assertion runs with `if: always()`.
- **Artifacts:** `if-no-files-found: error`; 14-day retention.
- **Error handling:** explicit `shell: bash` runs with `-eo pipefail`, so the `echo` after `xcodebuild … | tee` cannot hide a build failure. I checked this specifically.

Notes, none blocking:
- **N1 (Low).** The repo is public, so artifacts are public. Keep spike tests synthetic: no real documents, no paths from the personal Mac.
- **N2 (Low).** There is no `concurrency` group, so every push uses macOS minutes. Optionally add one with `cancel-in-progress` for this spike branch.
- **N3 (Info, Deferred decision D-06/D-07b).** Hardened runtime is OFF in the spike. For the product project, I recommend ad-hoc signing with hardened runtime ON, so the runtime protections are exercised before distribution. This is an owner decision under D-06/D-07b.
- **N4.** The workflow must stay on the `spike/*` branch. If it ever reaches a PR to `main`, it is CODEOWNERS-blocked (`.github/**`). That is the intended behaviour.
