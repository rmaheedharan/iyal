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
