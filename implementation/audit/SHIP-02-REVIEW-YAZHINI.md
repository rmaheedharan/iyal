# Yazhini review: PR #10 m0/ship-02-ci-speed @ cffbcb2 (SHIP-02 CI speed). One round.

## Verdict: CHANGES REQUIRED (two small blockers, both in `.github/workflows/quality.yml`)

Checked and fine:
- **Permissions and actions:** no new permissions. The workflow stays at `contents: read`. The `changes` job uses only the pinned `actions/checkout` with `persist-credentials: false`, and no third-party actions.
- **Fork PRs:** they still use `pull_request` (read-only token, no secrets). A fork that edits the workflow sets gate=true by itself and needs Code Owner review on `.github/**`.
- **Script injection:** `BASE_REF` and `EVENT_NAME` are passed through `env:` and quoted, never interpolated with `${{ }}` inside `run:`. Branch names cannot inject. File names reach only `echo "$files"` in the log (see F3).
- **Shallow clone and missing base:** `fetch-depth: 0`, and the base is fetched explicitly. If the fetch, merge-base or diff fails, `set -e` fails the job. A failing assignment like `x=$(cmd)` does trigger errexit. However, see B1 for what then happens to gate-parity.
- **Skipped means success:** confirmed. A job skipped by a job-level `if:` reports Success to a required status check. Only gate-parity gains a skip path. quality-gate (`if: !cancelled()`) and macos-build-and-test are unchanged and always run.
- **Push to main:** dropping `m0/**` push triggers is fine because PRs still run. Push to main always runs gate-parity.

### B1: a failed or cancelled `changes` job silently skips gate-parity (fail-open)
- **Where:** `.github/workflows/quality.yml:140-141`. `if: ${{ needs.changes.outputs.gate == 'true' || github.event_name == 'push' }}` has no status function, so GitHub adds an implicit `success() &&`. If `changes` fails for any reason (fetch error, unrelated history, timeout, edited script), gate-parity is **skipped**. It then shows as Success once it is a required check, and `changes` itself is not required.
- **Exact fix:**
  ```yaml
  if: ${{ !cancelled() && (needs.changes.result != 'success' || needs.changes.outputs.gate != 'false' || github.event_name == 'push') }}
  ```
  With this, a failed or missing output runs the full parity suite (fail closed). Also add `changes` to the required checks when Part 2 of M0-10 is done.

### B2: the change selector can be evaded, and it misses real gate inputs
- **Where:** `.github/workflows/quality.yml:125-127`.
- **The current filter is evadable:**
  - (a) **Renames out of a gated folder:** `--name-only` prints only the new path, so `git mv Tests/Gate/x.py elsewhere/` gives gate=false.
  - (b) **Quoted paths:** non-ASCII or control characters in a path make git quote it, so the `^` anchor fails.
  - (c) **R3:** the grep pipeline can report gate=false on a match. Details are in the private note (iyal-security, m0/security-notes, `m0/SHIP-02-PRIVATE-YAZHINI.md`).
- **The filter is narrower than what the self-tests actually load:** `Tests/Gate/gate_harness.py:20` has `COPY = ["scripts", "tooling", "spec/schema", ".githooks"]`, and line 19 reads `Tests/Fixtures/Spec/`. The filter misses everything under `scripts/` except `quality-gate`, everything under `tooling/` outside `spec/`, `spec/schema/`, and `Tests/Fixtures/Spec/`.
- **Exact fix:** replace lines 125-131 with a pathspec diff and an explicit exit code:
  ```bash
  set +e
  git diff --quiet --no-renames "$BASE" HEAD -- scripts tooling spec/schema .githooks .github Tests/Gate Tests/Fixtures/Spec
  rc=$?
  set -e
  case "$rc" in 0) g=false ;; 1) g=true ;; *) echo "::error::diff failed rc=$rc"; exit 1 ;; esac
  echo "gate=$g" >> "$GITHUB_OUTPUT"
  ```
  Keep the list of changed files only as log output (see F3).

## Follow-ups
1. **F1:** Add one negative check that proves the selector works. Use a throwaway PR, or a unit test of the selector script moved into `scripts/`. The cases: rename out of `Tests/Gate/`, a non-ASCII path under `tooling/`, and a delete under `spec/schema/` must each give gate=true.
2. **F2:** Record in DECISION_LOG and the QUALITY_GATE_PIPELINE doc that gate-parity is path-conditional and runs in full on main. If a post-merge gate-parity on main fails, it must block the next merge (or open an issue automatically).
3. **F3:** Changed file names are echoed raw to the log, so a file named `::stop-commands::x` or `::error::...` is read as a workflow command. The harm is low (it cannot reach `GITHUB_OUTPUT` or env). Neutralise it with `printf '%s\n' "$files" | sed 's/^/  /'`, or print through `::stop-commands::<random token>`.
4. **F4:** Moving gate-parity to ubuntu relies on the self-tests forcing the linux-portable profile. Run one green ubuntu gate-parity run on this branch and cite it as evidence before merge. Check the macOS-only cases (Xcode fixtures) still execute and are not skipped.
5. **F5:** The `changes` job adds a Linux runner start to every PR. That is fine. Keep `timeout-minutes: 5`.
