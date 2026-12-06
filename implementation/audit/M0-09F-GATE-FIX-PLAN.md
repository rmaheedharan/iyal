# M0-09F — Gate fix plan (Round 2): owners, finding codes and test contract

**Author:** Arul (team lead, gate owner). **Date:** 2026-12-06.
**Inputs:** `M0-09R-…-VIGNESH.md` (G-2…G-11), `M0-06d-…-YAZHINI.md` (B2…B5, R2, R7).
**Base:** `m0/quality-gate` 7069514. Fixes are integrated by Arul into `m0/quality-gate`. Developers do not approve their own work; Vignesh and Yazhini re-review after integration.

## Owners and branches (local worktrees, integrated by Arul)

| Work | Owner | Files | Branch / worktree |
|---|---|---|---|
| G-2, G-3, G-4, G-5, G-6, G-7, G-9, G-10, wiring of B2/G-8/B5/R7 into modes, pre-push hook | Arul | `tooling/spec/gate.py`, `validate.py`, `catalog.py`, `spec/*.toml`, `.githooks/pre-push`, `scripts/install-hooks` | `m0/quality-gate` (`/home/user/iyal-gate`) |
| B2/G-11 history scan function, B4/G-8 protected globs + CODEOWNERS coverage, B5 workflow rules, R2 patterns, R7 redaction | Karthik | `tooling/spec/static_checks.py` only | `m0/gate-static-fixes` (`/home/user/iyal-karthik-gate`) |
| Negative tests for G-1…G-7 and B3 (one positive + one negative per rule) | Iniya | `Tests/Gate/**` only | `m0/gate-negative-tests` (`/home/user/iyal-iniya-tests`) |

No one edits another owner's files. If a change is needed in another owner's file, write the request to Arul.

## Finding codes (contract — tests target these)

Existing codes keep their meaning unless listed.

| Code | Meaning | Status / exit | Fix |
|---|---|---|---|
| V-PRI-001 | Criterion has **no valid priority** (only this subtype is baselineable) | FAIL, exit 10 | G-2 |
| V-PRI-002 | Criterion priority is **lower than a linked requirement** without approval. **Never baselineable.** | FAIL, exit 10 | G-2 |
| V-GATE-006 | Baseline entry not present in `spec/baseline.toml` at `--base` (baseline can only shrink). Only checked when a base is compared. | FAIL, exit 10 | G-2 |
| V-GATE-007 | Baseline `decision_ref` not found as `status = "ACCEPTED"` in `spec/decisions.toml` | FAIL, exit 10 | G-2 |
| V-SPC-004 | Approval entry lacks exact `old` and `new` values (or `old_sha256`/`new_sha256`), or matches no change exactly. An approval only approves the exact old→new change it names. | FAIL, exit 15 | G-3 |
| (none new) | `commit` mode validates a snapshot of the **index**, not the working tree. An invalid staged `spec/*.toml` → V-CAT-001, exit 10, even when the working copy is valid. | — | G-4 |
| V-CAT-001 | Corrupt `spec/tests.toml` now **fails** the unit/acceptance stage (was silently `[]`) | FAIL, exit 10 | G-5 |
| V-TST-006 | Zero tests selected for a stage → stage result **NOT_RUN** (BLOCK, exit 14) unless `spec/tests.toml` has `[bootstrap] zero_tests_allowed = true` with `decision_ref` ACCEPTED in `spec/decisions.toml` | NOT_RUN | G-5 |
| V-TST-007 | Test file under a test root is not mapped in `spec/tests.toml` | FAIL, exit 12 | G-5 |
| (none new) | `commit` and `pr` also run `selftest` | — | G-5 |
| V-TST-008 | A test subprocess exceeded its timeout (default 600 s; per-test `timeout_s`) | FAIL, exit 12 | G-6 |
| V-TST-009 | A catalogued `test_id` was not seen in the structured results (deleted/renamed test) | FAIL, exit 12 | G-6 |
| V-SKP-003 | Known issue / expected failure / disabled test counted, with no KNOWN_GAP or quarantine entry | SKIPPED, exit 14 | G-6 |
| V-GATE-008 | A `DEFERRED_TO_CI` result in `pr` mode or when `GITHUB_ACTIONS=true` → **BLOCK** | BLOCK, exit 16 | G-7 |
| (decision) | Locally (`commit`, other modes) with deferred results: decision `ALLOW_LOCAL_DEFERRED`, `complete: false`, exit 0 | — | G-7 |
| S-XC-000 | An Xcode file (`*.pbxproj`, `*.xcscheme`, `*.entitlements`) cannot be parsed (fail closed) | exit 11, all modes | GATE-OD-001 |
| S-XC-001 | New or changed build script (script phase, build rule script, legacy target tool) versus the base | exit 11, all modes | GATE-OD-001 |
| S-XC-002 | New or changed scheme pre/post `ExecutionAction` versus the base | exit 11, all modes | GATE-OD-001 |
| S-XC-003 | Hardened runtime off, or not `YES` for an app/tool target configuration | exit 11, all modes | GATE-OD-001, D-06/D-07b-HR |
| S-XC-004 | Weakened sandbox/runtime entitlement, or changed `CODE_SIGN_ENTITLEMENTS` | exit 11, all modes | GATE-OD-001 |
| S-WF-016 | Local `uses: ./...` outside `.github/actions/`, unless it is `./.github/workflows/<name>.yml` or `.yaml` (S-WF-016-RW) | exit 11 | S-WF-016-RW |
| S-PP-002 | `CODEOWNERS` missing, or does not cover every protected glob. BLOCK in `pr` mode; FINDING (non-blocking) in `commit`. | exit 11 in `pr` | G-8, B4 |
| V-FIX-002 | Fixture entry in `spec/fixtures.toml` without `sha256` | FAIL, exit 10 | G-9 |
| V-FIX-003 | File under `Tests/Fixtures/**` not listed in `spec/fixtures.toml` | FAIL, exit 10 | G-9 |
| V-GATE-009 | Uncaught internal error: gate still writes a report, exit 16 | BLOCK, exit 16 | G-10 |
| (safety net) | Any finding with status FAIL forces BLOCK even if all results are PASS | exit 14 | G-10 |
| S-SEC-002 | Secret found in any commit in `base..head` (pr mode, `static --base`, pre-push) even if removed later | FAIL, exit 11 | B2, G-11 |
| S-SEC-003 | Secret-type file name committed (`*.p12`, `*.pfx`, `*.p8`, `*.mobileprovision`, `*.pem`, `*.key`, `id_rsa*`, `id_ed25519*`, `.env*`, `.netrc`, `.git-credentials`) | FAIL, exit 11 | R2 |
| S-SEC-004 | File too large to scan (> 2 MB) — FAIL, never a silent skip | FAIL, exit 11 | R2 |
| S-WF-007 … S-WF-014 | B5 workflow rules, in this order: 007 any secrets reference incl. `secrets: inherit`; 008 job-level write permission / `write-all` / `id-token: write`; 009 `workflow_run`, `issue_comment`, `pull_request_review*` triggers; 010 `${{ github.event.* }}`, `github.head_ref`, `inputs.*` inside `run:`; 011 `runs-on: self-hosted`; 012 `docker://` without `@sha256:`; 013 `ACTIONS_ALLOW_UNSECURE_COMMANDS`; 014 `cancel-in-progress: true` without a PR-only condition. In commit mode workflows are linted from the **staged** content. | FAIL, exit 11 | B5 |
| (redaction) | Test log tails in reports pass through the secret patterns; a match is replaced by `[REDACTED:<pattern-name>]` | — | R7 |

## Protected globs (B4 / G-8)

`spec/**`, `scripts/**`, `tooling/**`, `.githooks/**`, `.github/**`, `Tests/Gate/**`, `Tests/Fixtures/**`, `implementation/QUALITY_GATE_DESIGN.md`, `CLAUDE.md`, `.claude/**`, `CODEOWNERS`, `.github/CODEOWNERS`, `.gitattributes`, `.gitmodules`, `.gitignore`.

## Fake secrets in tests (R4)

Tests must build fake secrets at runtime by string concatenation (for example `"ghp_" + "A" * 36`). Never commit a literal secret-shaped string, even in a fixture.

## Verification

Each fix lands with a test by Iniya that fails on 7069514 and passes on the fixed head. Arul runs `./scripts/quality-gate commit`, `selftest` and `pr --base origin/main` on the integrated head and records the output. Then Vignesh (G-*) and Yazhini (B*, R*) re-review.

## Amendments after plan review round 1 (Vignesh, Yazhini — 2026-12-06)

Both reviewers returned CHANGES REQUIRED on the plan. These lines are now part of the contract.

| Topic | Contract |
|---|---|
| Decisions (G-2) | A decision counts only if `status = "ACCEPTED"` in `spec/decisions.toml` **at the base** (HEAD in commit mode) **and** its row in `project/DECISION_LOG.md` says ACCEPTED. If the base has no `decisions.toml` (first introduction), head entries count and a `decisions-introduced` result records that human review is required. |
| V-REQ-004 (new) | Criterion links to a missing or retired requirement. Split from V-REQ-002 (which keeps "empty requirement_ids"). Never baselineable. |
| Ratchet | Applies in commit mode (base = HEAD) too. An unparseable base baseline counts as empty (fail closed). |
| Approvals (G-3) | Each approval needs an `id`, and `old`/`new` (or hashes). An absent old value is written `old = ""`. Thresholds use the canonical hash `sha256(json.dumps(value, sort_keys=True, ensure_ascii=False))`. For V-PRI-002 the `change_type` is `priority_below_requirement`, `old` = the highest linked requirement priority, `new` = the criterion priority. Approvals are **single-use**: an approval whose id exists at the base never approves again. V-SPC-004 = an approval missing id/old/new (it does not mean "unused"). |
| Index snapshot (G-4) | Built with `git write-tree` (honours the hook's `GIT_INDEX_FILE`, excludes intent-to-add, fails on unmerged entries) + `git archive` into a temp directory. Symlinks leaving the snapshot → V-GATE-000 exit 16. Submodule gitlinks are not materialised. Spec, prose, fixtures, syntax and tests are read from the snapshot. The gate's own Python code runs from the working tree (residual). |
| Sandboxes (G-5) | Test and self-test subprocesses get an environment with every `GIT_*` and `IYAL_GATE*` variable removed. A nested gate run inside the self-tests is recognised only by a per-run token file (0600, same uid, never in CI) and its selftest result is **WAIVED** with evidence, never PASS. |
| Bootstrap exemption | `[bootstrap] zero_tests_allowed` counts only if it also exists at the base (can be removed, never added). |
| V-TST-007 roots | Tracked files under `Tests/`, `Packages/`, `Apps/`, excluding any `Fixtures/` or `Fixture/` directory; test files are `test_*.py`, `*Tests.swift`, `*Test.swift`. |
| Swift results (G-6) | `swift test --xunit-output` plus `--experimental-event-stream-output … --experimental-event-stream-version 0`; `"isKnown": true` → known issue. A missing event stream → exit 16. Swift entries must list `cases`. Zero executed tests → NOT_RUN. |
| Python results | Structured per-test outcomes; expected failure → V-SKP-003; unexpected success → FAIL; no substring matching. |
| Timeouts | The whole process group is killed. Swift timeout applies per package run. |
| V-SKP-003 | Excused only by a quarantine entry (not KNOWN_GAP). |
| G-7 | Deferred results BLOCK when mode is `pr` or `CI=true` or `GITHUB_ACTIONS=true`. S-HOOK is skipped only when `GITHUB_ACTIONS=true` (local spoofing remains possible; CI is the authority). Linux `pr` mode therefore always BLOCKs (exit 16); ALLOW evidence comes from the macOS CI job. |
| S-PP-002 in commit mode | Finding status **WARN** (schema allows FAIL, KNOWN_GAP, WARN); does not block. |
| CODEOWNERS (G-8, B4) | `PROTECTED_GLOBS` is the **union** of the old list, design §5, this plan and SEC-R4. Coverage follows GitHub rules (file order `.github/`, root, `docs/`; last match wins; ownerless line removes ownership); owners must be human (`@rmaheedharan`), never the bot; a catch-all `*` rule fails. Server-side "require code owner review" is checked by a read-only API step in CI (M0-17/M0-10); until then G-8 stays open on the server side. `Tests/Fixtures/**` narrowed to `Tests/Fixtures/Spec/**` (other fixtures are hash-pinned in `spec/fixtures.toml`). |
| History scan (B2, G-11) | Scans blobs added by every commit in base..head including merges (`diff-tree -m`), plus commit and tag messages. A shallow repository → exit 16 (CI needs `fetch-depth: 0`). New mode `push --base B --head H` scans history only (untracked files do not block a push). |
| pre-push | Reads the full ref list before running anything; runs the gate with stdin from `/dev/null`; base = remote tip, or for a new ref the parent of the oldest commit not on the remote (`rev-list --not --remotes=<remote>`), or the empty tree. `--no-verify` skips it; push protection and CI are the authority. |
| Redaction (R7) | Redact the whole text, then cut. `static_checks.redact` is imported directly (missing → crash → exit 16). Finding messages, evidence and the Markdown report are redacted. `Authorization: Bearer/Basic` values are a pattern. |
| G-10 | Any unexpected Python exit code from `scripts/quality-gate` maps to 16 (V-GATE-009). An unwritable report directory or corrupt schema → exit 16 with a stderr message. |
| Owner decisions raised | (a) Should `*.pbxproj`/`*.xcscheme` need owner review, or a gate check instead (Yazhini suggests a gate check)? (b) Confirm narrowing `Tests/Fixtures/**` to `Tests/Fixtures/Spec/**`. |

## Amendments after code review round 2 (2026-12-06)

Yazhini (at 20fe1e4): all B*/R* items FIXED except NEW-1 and NEW-2 (Medium), fixed in 4516c3b with tests in 4318b57. Vignesh (at ad2d74c/4318b57): G-2, G-4, G-5, G-7, G-10, G-11 FIXED; G-8 FIXED in the repo (server side open); changes below.

| Item | Contract |
|---|---|
| NEW-1 | Distinctive-prefix token patterns have no left word boundary; the scanner and `redact` also check a copy with `\n \t \r` escapes and `%XX` decoded; if a secret is still detectable after redaction, the whole line is replaced. |
| NEW-2 / S-WF-015 | YAML anchors/aliases and flow-style step/job mappings in workflows and actions are not allowed (cannot be linted safely). S-WF-010 also applies to `with:` values of `docker://` steps. |
| R2-1 | `priority_below_requirement` is a **state** approval: valid while its exact old/new state holds, even when present at the base. Single-use applies only to change checks (V-SPC-*). |
| R2-2 | Every test entry lists `cases`; matching is exact (`n == c` or `n.endswith("." + c)`). Missing `cases` → V-TST-009. |
| R2-3 | A fixture entry whose path is a directory → V-FIX-001 (list each file with its hash). |
| R2-4 | `Tests/Fixtures/Gate/**` is no longer exempt from V-FIX-003. |
| R2-5 | The commit snapshot reads raw blobs (`ls-tree -r -z` + `cat-file --batch`); `.gitattributes` export-ignore/export-subst cannot hide or change a file. |
| R2-6 | `git cherry-pick`, `revert` and `rebase` create commits without running pre-commit or pre-merge-commit. The pre-push hook scans only for secrets. **CI `pr` mode is the only full check for such commits**; this is accepted as the local residual. |
| R2-7 | Only `gate-selftest` entries and the selftest stage receive the nested-run token. |
| R2-8 | `scripts/quality-gate` requires Python ≥ 3.11.4. |
| Residual (Yazhini, Low) | A new annotated tag on a commit already on the remote is not scanned; push protection is the backstop. `uses: ./local` with `with:` expressions is not flagged (the local action is linted itself). |
