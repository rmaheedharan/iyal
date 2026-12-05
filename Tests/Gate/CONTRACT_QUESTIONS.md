# Gate contract questions (M0-09T) - Iniya to Arul

Tests are written from `QUALITY_GATE_DESIGN.md` s3/s8, M0-07 s5.5/s6 and your clarifications. I did not read the gate worktree.
Each unanswered item below is an assumption baked into the tests. If the answer differs, the test or fixture is adjusted. I do not guess silently.

## Answered (lead clarifications 2026-12-06)

- A1. Hash rule: lines `line`..`line_end` (1-based, inclusive; `line_end` defaults to `line`), UTF-8, trailing whitespace stripped (space, tab, CR), joined with LF, no trailing newline, SHA-256 lowercase hex. Implemented in `tooling/spec/hash_acceptance.py`.
- A2. Criterion `status` is `active|planned|retired`. V-TST-001 applies only to `active`. Planned to active needs no approval. Active to planned or retired is V-SPC-002.
- A3. A missing required catalogue is exit 16, `V-GATE-000`. A TOML parse error is exit 10, `V-CAT-001`. Fixtures `bad-V-GATE-000` and `bad-V-CAT-001` cover both.

## Open: assumptions in the tests

- Q1. **Repo shape for `spec` mode.** The sandbox copies `scripts/`, `tooling/` and `spec/schema/` from the gate's repo, then adds the fixture tree: `acceptance/ACCEPTANCE_SPECIFICATION.md`, `product/PRODUCT_REQUIREMENTS.md`, `spec/{requirements,acceptance,tests,waivers,quarantine,approvals,approvers,fixtures}.toml`, a Swift file with `// covers:` markers and `Tests/Fixtures/...`. It runs `<repo>/scripts/quality-gate spec` with cwd = repo root. Is that right? Does the gate derive the repo root from its own path or from cwd or git? Which prose files does it scan for IDs (the AC spec and the QE plan ENG table)?
- Q2. **Where do the V-* code strings appear?** The tests search stdout, stderr and `quality-report.json` text for the code. Please fix the place: `results[].id`, `results[].evidence[]`, or a dedicated `findings[]`? I would like a dedicated structured field.
- Q3. **Report location and name.** Assumed `$XDG_CACHE_HOME/iyal-dev/quality/<sha>/quality-report.json` plus a `.md` beside it. On Linux with `XDG_CACHE_HOME` set, is that exact? What is `<sha>` when the tree is dirty (worktree fingerprint)? Is a report written for exits 10/14/15 but not for 2/16?
- Q4. **Exit code with multiple failures.** Which wins when a catalogue has several defects? A fixed precedence is needed, for example 16 > 17 > 15 > 14 > 10. The fixtures are written to produce mostly a single failure family, but the precedence needs to be stated.
- Q5. **How is exit 17 induced?** The test tightens `spec/schema/quality-report.schema.json` (adds a required field no report has). Is that the sanctioned way, or is there a selftest hook?
- Q6. **Exit 16 for a missing tool.** The test removes `python3` from PATH and expects 16. Is python3 a "required tool" whose absence is detected by the bash dispatcher? What other tools count?
- Q7. **Quarantine violations: 10 or 14?** The exit-code table says 14 = "skip or quarantine violation". The M0-07 s6.1 `spec` row lists no V-QUA, yet you asked for V-QUA-001/003/005 in `spec` mode. The fixtures expect 14. Confirm that `spec` mode validates `quarantine.toml` and returns 14.
- Q8. **V-SPC-001 base ref.** The fixture commits a base, then leaves prose and hash changes uncommitted. It runs `spec` with no `--base` and expects 15. Is the default base `HEAD` (working tree vs HEAD), `origin/main`, or the merge-base? Does `spec` accept `--base`? Without a remote the default must still work.
- Q9. **TOML schemas.** The fixtures use the M0-07 s5.3 field names with `[[requirement]]`, `[[criterion]]`, `[[test]]`, `[[waiver]]`, `[[quarantine]]`, `[[approval]]` and `[[approver]]`, plus `[[fixture]] {id, version, path, sha256, owner}`. Please confirm the table names and fields. Kaviya's `requirements.toml` may differ, so we need one schema owner.
- Q10. **Test marker syntax.** Fixture Swift uses `// covers: AC-DOC-001` and `// test-id: T-DOC-1`. How does the extractor bind a marker to a `test_id`? M0-07 s5.4 says only "covers".
- Q11. **V-REQ-003.** How does a priority-tagged PRD bullet (`- P0: text`) link to a requirement in a sidecar model? Assumed: `requirements.toml` `source.line` equals the bullet's line. Confirm.
- Q12. **V-ID-004.** The fixture uses a gap (DOC-001 and DOC-003 present, DOC-002 missing and not retired). Gaps are only detectable if the gate knows the domain is contiguous. Confirm that a gap is an error even when the prose has the same gap.
- Q13. **Engineering criteria.** ENG-* have no product requirement. Does V-REQ-002 apply to `kind = "engineering"`? The real catalogue has `requirement_ids = []` for all 26. Proposal: V-REQ-002 applies to `kind = "product"` only.
- Q14. **Usage errors.** Exit 2 is tested for no arguments and an unknown mode. Is `acceptance` without `--ids` also 2? Is an unknown ID 13 or 2?
- Q15. **`automation.status` enum.** M0-07 gives `automated|waived|blocked`. I set `planned` for everything not yet built, because `automated` would be false. Add `planned` to the enum, or should I leave it unset?
- Q16. **`decision` values.** The tests assume `ALLOW|BLOCK`. Is any third value used, for example for deferred results?

## Not tested yet (needs contract first)

`static`, `unit`, `acceptance`, `impacted`, `commit`, `pr`, `release` and `selftest` modes. Exit codes 11, 12, 13 and 14 on skip detection. V-SKP, V-GATE-001, V-RPT-001, V-TST-003/004 and V-SPC-002/003 fixtures. Report counts `{...}` keys are not asserted because s8 does not name them.

## Answered by Arul (2026-12-06), A4 onward

- A4 (Q1). Repo root is `git rev-parse --show-toplevel` from cwd. Not a repo gives 16, `V-GATE-000`. IDs are scanned only from `^#{2,4} (AC|ENG)-` headings in `acceptance/*.md`. ENG criteria whose `source.file` is outside `acceptance/` are exempt from the "missing from prose" direction.
- A5 (Q2). Report `findings[]` = `{code, message, ref, stage}`. Codes are also printed to stderr as `CODE: message`.
- A6 (Q3). Report dir is `$IYAL_GATE_REPORT_DIR`, else `$RUNNER_TEMP/iyal-quality/<id>` in CI, else `${XDG_CACHE_HOME:-$HOME/.cache}/iyal-dev/quality/<id>`. `<id>` is the HEAD sha, or `<sha>-wt<12hex>` for a dirty tree. A report is written for every exit except 2 and a dispatcher-level 16.
- A7 (Q4). Precedence is 16, then 17, then the first failing stage. Within `spec`: only V-SPC gives 15, only V-QUA gives 14, anything else gives 10.
- A8 (Q5). Tightening the schema is the sanctioned way to induce 17. A missing schema file gives 16.
- A9 (Q6). python3 (3.11 or later) and git are the required tools.
- A10 (Q7). `spec` validates quarantine, and quarantine-only failures give 14.
- A11 (Q8). Default is `--base HEAD`. `spec`, `commit`, `pr` and `impacted` accept `--base`. An unknown ref gives 16.
- A12 (Q9). Table names are confirmed, plus `[[deferral]]`. Approver is `{id, kind = "human"|"agent"}`. Arul owns the schema.
- A13 (Q10). Binding is by file path. Each covered ID needs a `covers:` marker in the entry's path. Every marker under Tests/, Packages/ and Apps/ must be mapped. `// test-id:` is not checked.
- A14 (Q11). A requirement's `source.line` range covers the PRD bullet.
- A15 (Q12). A numbering gap within a domain is V-ID-004, even if the prose has the same gap.
- A16 (Q13). V-REQ-002 applies to all criteria. The 9 ENG criteria without requirements go to the owner as known gaps.
- A17 (Q14). `acceptance` without `--ids` gives 2. An unknown ID gives 13.
- A18 (Q15). `automation.status` enum is `automated|planned|waived|blocked`.
- A19 (Q16). `decision` is `ALLOW|BLOCK` only.
- A20. `spec/baseline.toml` `[[known]] {code, ref, reason, decision_ref}`. Only V-REQ-001, V-REQ-002 and V-PRI-001 may be baselined. They are reported as `KNOWN_GAP` and do not block. Another code gives 10 `V-GATE-002`. A stale entry gives 10 `V-GATE-003`. Fixtures `ok-known-gap-V-PRI-001`, `bad-V-GATE-002` and `bad-V-GATE-003` cover these.

Tests adjusted: codes are now asserted in `findings[]` and in stderr; added not-a-git-repo, missing schema, unknown base ref, `acceptance` argument cases, report-dir override and `<id>` naming, and the baseline cases. Approver fixtures use `kind`.
- A21. V-FIX-001 applies to fixture references from tests and `active` criteria. A `planned` criterion's fixtures are a plan until it is activated.
