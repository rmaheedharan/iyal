# M0-06c: Agent controls (D-04), Wave 0 spike threat inputs, C15 ApprovalToken (Yazhini)

**Reviewer:** Yazhini (independent; read-only). Persisted by Arul, 2026-12-05.
**Public part only.** Under DOC-SEC-001, the review's private section (concrete evasion techniques, token-compromise scenarios, CI-spoofing detail and corpus payload families) is held outside this public repository.

**Verdicts**
- **D-04 design:** APPROVED WITH NON-BLOCKING NOTES, subject to blockers B1–B3.
- **C15 `ApprovalToken` as written:** CHANGES REQUIRED before the contract is frozen (C15 freeze is M5 work, not M0).

## Evidence

- `.claude/settings.json` holds only `env`: no deny rules, no hooks, no protection of `settings.local.json`.
- Reviewer agent files disallow Write/Edit/NotebookEdit, and that is enforced. **Bash is unrestricted and is still a write path** for Vignesh, Yazhini and Iniya.
- The deny globs proposed in `QUALITY_GATE_DESIGN.md` §9 are weak: `Bash(git commit*-n *)` misses combined short flags and trailing flags, wrongly blocks a message containing " -n ", and literal `--no-verify` globs miss Git's accepted option abbreviations.
- `execution/github-actions/MACOS_CI_WORKFLOW_TEMPLATE.yml`: no new issue beyond §5's list; additionally `if-no-files-found` should be `error`, not `warn`.

## Task 1 — D-04 agent controls specification

### Blockers for the D-04 PR (Technical recommendations implementing an accepted decision)

- **B1 — Repo settings only govern their own branch.** Each worktree loads `.claude/settings.json` from its branch, so a weakened copy on any branch governs sessions in that worktree. The deny rules and hook must **also** be installed outside the repo — user-level `~/.claude/settings.json` installed by the human, or managed settings where available. The repo copy is the reviewed reference; the gate checks that the installed copy matches it. **Agents must not install these themselves.**
- **B2 — Protect the settings and Git configuration themselves.** Block creating/editing `.claude/settings.local.json`, `~/.claude/**`, managed-settings paths, `~/.gitconfig`, `~/.config/git/**`, `/etc/gitconfig`, `.git/config` (shared by all worktrees), `.git/config.worktree`, `.git/worktrees/*/config*`, `.git/hooks/**`. Set `disableBypassPermissionsMode: "disable"` (plus `allowManagedHooksOnly` if managed settings are used).
- **B3 — The hook fails closed.** Any parse error, exception, unknown tool or missing input → deny (exit 2, reason on stderr).

### `permissions.deny` (defence in depth; the hook is the real check; syntax to verify against the installed Claude Code version)

```
Bash(git commit:* --no-verify*)  Bash(git * --no-verify*)  Bash(git -c *)  Bash(git --config-env*)
Bash(git config:*)  Bash(git push --force*)  Bash(git push -f*)  Bash(git push * --force*)  Bash(git push * -f*)
Bash(git push * main*)  Bash(git push * +*)  Bash(git push * :*)  Bash(git push --mirror*)  Bash(git push * --delete*)
Bash(git commit-tree:*)  Bash(git update-ref:*)  Bash(git replace:*)  Bash(git filter-branch:*)
Bash(gh auth token*)  Bash(gh secret:*)  Bash(gh variable:*)  Bash(gh repo edit:*)  Bash(gh repo delete:*)
Bash(curl * | sh*) Bash(curl * | bash*) Bash(wget * | sh*) Bash(pip install:*) Bash(pip3 install:*) Bash(npm install:*) Bash(npx:*)
Edit(/acceptance/**) Edit(/product/**) Edit(/qa/**) Edit(/spec/approv*) Edit(/spec/requirements*) Edit(/spec/acceptance*)
Edit(/spec/quarantine*) Edit(/spec/waivers*) Edit(/spec/baseline*) Edit(/spec/gate-profiles*) Edit(/scripts/quality-gate*)
Edit(/tooling/spec/**) Edit(/.githooks/**) Edit(/.github/**) Edit(/.claude/**) Edit(/CLAUDE.md) Edit(/team/**) Edit(/automation/**)
Edit(~/.claude/**) Edit(~/.gitconfig) Edit(~/.config/git/**)
Read(~/.config/gh/**) Read(~/.git-credentials) Read(~/.ssh/**) Read(**/.env)
```

**Owner exemption:** protected-path edits are allowed only in a dedicated governance worktree on a `gov/*` or `m0/quality-gate` branch (decided by the hook from the resolved target path and the worktree's branch), and still need CODEOWNERS review. Catalogue owners (Kaviya `spec/requirements*`, Iniya `spec/acceptance*`/`Tests/**`) need equivalent path-scoped exemptions on their own branches — *Arul's note: to be specified in the D-04 PR.*

### `PreToolUse` hook (one stdlib-only Python file under `.claude/hooks/`; matchers `Bash|Edit|Write|MultiEdit|NotebookEdit`)

1. **Edit/Write:** resolve the target with `realpath` (catches symlinks and `..`), check against the protected set (B2 + deny list); scan new content for secrets (GitHub token prefixes, cloud-key patterns, PEM private-key headers, high-entropy values assigned to token/key/secret names).
2. **Bash, tripwire before parsing:** deny raw strings containing (case-insensitive) `no-verify`, `hookspath`, `config-env`, `GIT_CONFIG`, `core.hooks`, `commit-tree`, `update-ref`, `disableAllHooks`, `settings.local`, `managed-settings`.
3. **Refuse indirection:** `eval`; `sh|bash|zsh -c`; inline interpreters (`python -c`, `node -e`, `perl -e`) mentioning git/gh/curl/protected paths; command substitution containing git/gh; decoders piped onward; any pipe into a shell or interpreter.
4. **Tokenize** with `shlex` (POSIX, `punctuation_chars=True`), split on `; && || | & newline`; tokenizing failure → deny. Strip leading `VAR=` assignments (deny any `GIT_*` or `*HOOK*`). Unwrap `env command exec nice nohup time timeout sudo xargs`; compare `basename(argv0)`.
5. **git global options:** deny `-c`, `--config-env`, `--git-dir`, `--work-tree`; allow `-C` only inside the caller's own worktree.
6. **git subcommands:** `config` read-only forms only; `commit` — deny any long-option prefix of `--no-verify` and parse combined short flags (stop at value-taking flags `m F C c t`), deny `n`; `commit --amend` denied when the commit is already on a remote branch; always deny `commit-tree`, `update-ref`, `replace`, `filter-branch`, `filter-repo`, `symbolic-ref` with arguments, `remote add`, `remote set-url`. **`push` is an allowlist:** only `git push [-u|--set-upstream] origin <branch>` with branch matching `^(m0|spike|gov|feat|fix|docs)/[A-Za-z0-9._/-]+$` (never `main`/`master`); bare `git push` resolved against the current branch; deny every other flag and any refspec containing `+` or `:`.
7. **gh:** `gh api` GET only, except the PR-create and PR-comment endpoints; always deny ref, contents, ruleset, protection, collaborator, secret, variable, merge, hook and key endpoints; PR merge only for the lead role after `gate / decision` passes.
8. **Network and installs:** deny download-to-interpreter, process substitution of downloads, upload flags (`-d/--data*/-F/-T/--upload-file`), package installers (new dependencies need human approval).
9. **Bash writes to protected paths:** if an argument or redirect resolves into the protected set, allow only read-only commands with no `>`, `>>` or `tee`.
10. **Audit log** outside the repo (`~/.cache/iyal-dev/agent-audit/<date>.jsonl`) with session, agent identity (if available), command and decision; secrets redacted.

### Making reviewer limits enforced

- Write/Edit restriction is enforced; Bash is not. Best achievable: the hook applies a **read-only Bash allowlist** to Vignesh, Yazhini and Iniya-as-verifier: `cat head tail ls wc stat file diff sha256sum grep rg` (no `--pre`), `find` (no `-exec/-execdir/-delete/-fprint*/-fls`), `jq`, and `git status log show diff rev-parse branch tag ls-files ls-tree cat-file merge-base blame grep fetch`; deny `--output`, `-O/--open-files-in-pager`, `--ext-diff`; **no redirects**.
- **Identity:** use an agent-identity field in the hook input if the installed version provides one for teammates (UNVERIFIED); otherwise a role variable set at launch. First-run check: the hook records which input keys it receives; if no reliable identity exists, remove Bash from reviewer agents and give them diffs to read.
- **Detective control:** Arul records `git status --porcelain --ignored` and `HEAD` of every worktree before and after each review.
- **Iniya** writes test code, so she gets a path allowlist (`Tests/**`, fixtures, acceptance harness), not read-only.

### Limits — do not over-claim

- All agents run as the same OS user. A determined or prompt-injected agent can write a script and run it (never inspected), or edit settings at OS level. **The hook is a speed bump and an audit trail, not a security boundary.**
- A local hook cannot stop local commits that bypass it; it limits what reaches GitHub.
- **The real controls are on GitHub:** ruleset with no bypass actors, CODEOWNERS on charter §3 paths, required `gate / decision` recomputed by CI on every PR, a Write-only token, no secrets in the repo.
- All agents share one identity (`mahee-agent`) and token, so "independent agent review recorded on the PR" (REVIEW-001) can be forged by any agent. It is **process evidence, not a control**.

### Recommendations (not blocking D-04)

- **R1 — Deferred decision (human):** fine-grained PAT scoped to this repo instead of a classic `repo`+`workflow` token (D-09(b)-1 says classic).
- **R2:** repo default `GITHUB_TOKEN` read-only; "Allow GitHub Actions to create and approve pull requests" OFF.
- **R3:** the signing Environment's deployment branches = `main` only, with a required reviewer.
- **R4 — Proposed product change (human approval):** extend CODEOWNERS to security-critical modules (AI orchestration, terminal, workspace/save, SVG sanitizer). Reason held privately.
- **CI ordering (from the private section, stated generally):** create `CODEOWNERS` on `main` **before** adding the required check, and pin the required check's source to GitHub Actions in the ruleset.

## Task 2 — Threat inputs for Wave 0 spikes

### SPK-SVG-01 corpus categories (public names; payloads held privately)

**Global rule: any single failure in categories A–E or L fails the spike.** Pass rates are not averaged.

| Cat | Category | Pass rule |
|---|---|---|
| A | Script execution (script elements, event handlers, `javascript:` URLs, script via animation) | None left in the rendered copy (re-parse against the allowlist); JS canary 0 runs over 3 runs |
| B | Embedded HTML / iframe / object / embed / foreignObject | Absent from the rendered copy; source preserved byte-identical; flagged as active content |
| C | External fetch (href on image/use/feImage/pattern/filter/mask/a; CSS url/@import/image-set/font-face; xml-stylesheet PI; cursor/tref) | HTTP, DNS and file canaries 0 hits; no navigation after first load; only `#fragment` or allowed data-image references remain |
| D | `data:` URI abuse | Raster MIME only; decoded magic bytes match MIME; size cap enforced |
| E | XML parser attacks (DTD, external/parameter entities, entity expansion) | No expansion beyond predefined entities; no file/network access; render blocked; source preserved; time and memory limits hold |
| F | Obfuscation (encoded schemes, control chars, namespace aliasing, CDATA, BOM/UTF-16, invalid UTF-8, NUL) | Classified the same as the plain equivalent (differential test) |
| G | Parser differential / mutation | Rendered copy produced only by our serializer; sanitizing is idempotent; loaded as image/XML, never as HTML |
| H | Resource exhaustion | Rejected or truncated in ≤ 500 ms and < 200 MB; no crash or hang; renderer watchdog |
| I | Reference cycles | Detected; render blocked |
| J | Display spoofing (bidi, very long title/desc) | Escaped and bidi-isolated wherever the app UI shows them |
| K | Asset path escape (`..`, absolute, symlink out, `file:`) | Resolution stays inside the workspace |
| L | Mermaid (directive/frontmatter overriding security keys, click/href/callback, HTML labels, style/theme `url()`, external icon/image shapes, `maxTextSize` override, huge/deep graphs) | Host forces strict config and ignores overrides of security keys; output goes through the same sanitizer; canaries 0; limits hold |
| M | AI-proposed SVG | Any added construct from A–D fails validation |
| N | Benign preservation (Inkscape, Illustrator, Figma exports, unknown namespaces, `<style>`) | No-op save byte-identical, 100% |

Additional requirement: also run the canary pass **with the sanitizer disabled** and report the renderer-only layer. Any hit means the sanitizer is a single point of failure; record that in TD-008/TD-009.

### SPK-AI-01 minimum proof (Confirmed existing requirements: AC-AI-003/004/005/007…013, AC-SEC-002/004)

1. **Strict decoding:** the full §7.1 matrix gets typed rejections, no partial apply; decoder fuzzing gives 0 crashes and 0 invalid proposals accepted.
2. **No byte change without acceptance:** workspace tree hash (incl. hidden files) and `git status --porcelain --ignored` identical across propose/validate/preview/reject; accept changes only target spans; undo restores the hash; kill at injected points during accept leaves before-or-after, never torn; app state only in app-owned storage.
3. **Scope:** cross-file edits, traversal, symlink escape, absolute paths, Unicode-normalization path tricks, edits to opaque blocks and deletion of unsupported constructs are rejected.
4. **Prompt injection:** a hostile document cannot change scope, tools or approvals; tool registry identical before and after; a must-not-compile test proves the AI module cannot construct C14/C15 consent tokens or import their module.
5. **No remote fallback:** with the local provider unavailable/timing out/failing mid-stream/malformed, 0 outbound attempts measured three ways (URLProtocol seam, socket canary, DNS canary). Loopback classification rejects names resolving off-loopback, mapped/unspecified addresses, LAN addresses, and redirects off loopback; the local adapter uses no proxy; remote send requires a consent bound to that request; remote requests = consent-ledger entries.
6. **No secrets in logs:** canary secret in the fake SecretStore across the whole matrix (error bodies, description/debugDescription/dump/reflection, encodings, Logger output, audit record, ContextManifest, change-set journal); search all output and every written file (app support, temp, workspace) raw and in base64/URL-encoded/partial forms: **0 matches**.

## Task 3 — C15 ApprovalToken

**Verdict: compile-time unforgeability is necessary but not sufficient — CHANGES REQUIRED before freeze.** Swift access control does not stop copying/replay, use for a different command (confused deputy), minting inside the minting module, `@testable` builds, a later `Codable` conformance, or — the main risk — UI code minting without a real, informed user decision.

**Minimum design:**
1. Two types, `ShellExecutionApproval` and `RemoteTransmissionConsent`, in a small `ApprovalKit` module; the AI module's dependency graph excludes `ApprovalKit` (gate lint + must-not-compile test).
2. Single use by the compiler: `~Copyable`, not `Codable`, not `CustomStringConvertible`; executors take the token as `consuming`.
3. Bound to exactly what was approved: SHA-256 of the canonical payload (shell: argv, resolved cwd, env delta, terminal session ID, workspace ID; remote: provider, host, model, ContextManifest hash); the executor recomputes and refuses on mismatch.
4. Unforgeable at runtime: an approval-authority actor records a 128-bit random nonce with short expiry (≤ 60 s for shell); verification consumes it; unknown/expired/used nonces are refused.
5. Minted only by a native AppKit sheet on a user-originated event while the sheet is key — never from a WebView/JS handler; button enabled after a short delay, no default-on-Return; shows exactly the hashed bytes with control/ANSI/bidi characters visible, no silent truncation (final wording: Nila; gesture/display rules: Aravind).
6. No bypass path in release builds: test-only minting in a test-support module that the gate proves is not linked into the app. Any "always allow" is a **human decision** (charter §3 security default).
7. Audit: every mint and use recorded in the app-support ledger, without secrets.

## Messages routed by Arul

- Vignesh: C13/C14 distinct `~Copyable` consent types bound to a payload hash; approval-authority actor in the C18 map; agrees REVIEW-001 agent reviews are process evidence (to be reflected in ADR-008).
- Karthik / Aravind: adopt the Task 3 design in C14/C15; Aravind owns the approval sheet's gesture and display rules.
- Iniya: SVG categories A–N and AI checks 1–6 are test-design input; thresholds unchanged.
- Human owner (via Arul): install B1/B2 at user or managed level; R1 token type; R4 CODEOWNERS scope.
