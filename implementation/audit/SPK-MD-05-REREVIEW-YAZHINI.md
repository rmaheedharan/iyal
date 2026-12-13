Yazhini security re-review: spike/md-01, 8a50d6b..f988293 (Spikes/SPK-MD/cmark, .github/workflows/spike-md-05.yml)

## Verdict
**APPROVED WITH NON-BLOCKING NOTES.**

**Can the parser move from PROVISIONAL to ACCEPTED?** Yes from the security side, with the M1 conditions listed at the end.
- I found no memory-safety defect, no provenance problem and no credential exposure.
- The workflow is safe to run.
- The notes below are hardening fixes and doc fixes. None is an exploitable defect today.

## What I ran (Linux x86_64, Swift 6.3.1, scratch worktree at f988293)
- **Provenance:** `tools/verify-provenance.sh` passes. It compared 64 files against upstream 7fe8904 and the IYAL hash matches.
- **Symbols:** `check-symbols.sh` passes. readelf shows exactly 4 GLOBAL DEFAULT symbols (the `iyal_cmark_*` functions) and 278 GLOBAL HIDDEN symbols.
- **Tests:** `swift test` under ASan+UBSan: 35 of 35 passed.
- **libFuzzer, C shim:** 90 s, 140k runs, no crashes or artifacts, peak 495 MB.
- **libFuzzer, Swift mapper:** 90 s, 46k runs, no crashes or artifacts.
- **Swift tarball:** I downloaded it myself. SHA-256 = c7928abf...ab9a5f, the same as the pin. The PGP signature is good from "Swift 6.x Release Signing Key", fingerprint 52BB 7E3D E28A 71BE 22EC 05FF EF80 A866 B47A 981F. So the trust-on-first-use pin is now confirmed against an independent check.
- **CI run 47742488172** (on 3dca92e; f988293 only changes one VENDOR.md line, and provenance still passes on it):
  - The tarball hash check passed.
  - Provenance and symbols passed on Linux. The symbol check passed on macOS too.
  - TSan ran 2 tests with no reports.
  - The libFuzzer runs were 202k and 74k runs, with no crashes.
- **Cleanup:** I removed the worktree, the upstream clones, the tarball and the fuzz directories. I made no repo edits.

## Earlier findings
1. **Memory: ACCEPTED RISK (PARSER-MEM-001/002). Documentation is PARTLY done.**
   - The risk is recorded in VENDOR.md ("Accepted risk: memory and abort()"), in PARSER-AUDIT.md, and in DECISION_LOG rows 135 and 137.
   - Gap a: the VENDOR.md consequences bullet (line 88) and PARSER-AUDIT.md lines 89–90 still say "about 0.9 GB". They should say "up to about 1.5 GB on macOS arm64". PARSER-MEM-002 is not cited in the spike docs. The fuzz script comment says 0.9 GB too.
   - Gap b: the monitoring is only a printed line. It uses the process-wide high-water mark, so a later shape inherits earlier heap. On macOS, "html blocks" raised the peak to 1,555 MiB after tbl-A. Nothing flags a regression: a jump to 3 GB would pass silently.
   - Fix: measure each heavy shape in its own process, record the baseline (macOS 1.5 GB, Linux 0.9 GB), and print a non-failing `::warning::` annotation above about 1.3x the baseline. This is monitoring, not a limit.
2. **Sanitizers and fuzzing in CI: FIXED.**
   - The new Linux job has ASan+UBSan (tests, corpus, harness fuzz), TSan on the concurrency tests, and two libFuzzer targets (120 s each, seeded from the corpus and fixtures). Crash, timeout and OOM inputs are uploaded.
   - Still open: the long run (30 min or more, nightly or before acceptance) that I asked for is not there. That is an M1 condition.
   - Hardening: `--filter concurrent` would pass with 0 tests if the tests were renamed. Check that "2 tests" appears in the log.
3. **Provenance only checked self-consistency: FIXED, with small gaps (LOW/INFO).**
   - Blob IDs are compared against upstream, there is an allowlist, non-regular and executable files fail, the IYAL hash is checked, and the 64-file count is enforced.
   - (a) Dot-files directly under `upstream/src` and `upstream/extensions` slip past all checks; I confirmed this (PRIVATE).
     - SwiftPM and the fuzz globs skip hidden files, so nothing is compiled from them today. An Xcode folder reference in M1 might behave differently.
     - Fix: reject any path component that starts with ".", and build the blob loop and the count from `find` instead of `*`.
   - (b) `git hash-object` applies .gitattributes conversions. Use `--no-filters` so the bytes that get compiled are the bytes that are compared.
   - (c) The script checks a commit using its own copy from that same commit. In M1, protect `tools/` and `Sources/CCmarkGFM/` with CODEOWNERS and a review requirement.
   - (d) VENDOR.md says provenance runs "on Linux and macOS". It runs only on Linux; macOS still runs the old self-consistent hash. Fix the doc.
   - (e) Package.swift is outside the check, and cSettings or defines there can change the C build. Review it as code.
4. **One cmark per process: FIXED for this package.**
   - Hidden visibility works: the pragma in gen/cmark-gfm_export.h, with the libc headers included before it.
   - The rules for 4a (serial executor, try-lock or newest-wins, watchdog) are written as M1 rules in PARSER-AUDIT.md.
   - `check-symbols.sh` can be fooled (LOW, details in PRIVATE):
     - It flags only symbols that start with `cmark_` or `houdini_`, so a default-visibility upstream symbol with another prefix passes.
     - Weak symbols are ignored, both in the visibility check and in the duplicate check.
     - The duplicate check only looks inside CCmarkGFM's own objects, which the linker already checks. The real risk is a second copy from another package, and the script itself says that must be checked on the final M1 binary.
   - Fix: use an allowlist (only `iyal_cmark_*` may have default visibility) and include WEAK binding (Linux) and weak external (macOS).
5. **Depth early-out rejected valid documents: FIXED.** The early-out is removed, and the post-parse depth check is the guard. There is a test (validDeepLookingDocumentsAreNotRejected).
6. **abort() on allocation failure: FIXED.** It is recorded as an accepted risk, with the helper process as the escalation path.
7. **parseMapped trusted the caller's tiles: FIXED.**
   - `validateTiles` runs at entry: start and end in range, sorted, no overlap, children inside the parent.
   - It throws `invalidTiles`, and there is a test for it.
8. **include_inlines = 0 saves nothing: FIXED.** This is documented.
9. **Shim hygiene: FIXED.**
   - The overflow check on node-buffer growth is added.
   - The new literal pool is safe:
     - It checks the INT32 and INT64 limits.
     - Growth by doubling is protected against overflow.
     - It is freed on every error path.
     - Swift frees it in a `defer`.
     - The fuzz target checks the offset and length contract.
   - The pool is at most about 3x the input (NUL becomes U+FFFD), which is negligible.
10. **Workflow: FIXED.** Every job has the `if: github.ref == 'refs/heads/spike/md-01'` guard, and the comment now says 10x.

## Workflow security
- Permissions are `contents: read` and `persist-credentials: false`. The workflow uses no secrets, runs only on push, and has no `pull_request_target`.
- The actions are the same SHAs I verified before (checkout d23441a, upload-artifact cf430e0).
- **Swift tarball:** the HTTPS download, `sha256sum -c` and the extract run in the same step, and a mismatch fails the step. The hash is now confirmed against the official PGP signature.
  - Recommendation: in VENDOR.md or the workflow comment, record that the hash was checked against the .sig with key fingerprint 52BB7E3DE28A71BE22EC05FFEF80A866B47A981F. Better still, verify the .sig in CI with that key fingerprint pinned.
- apt packages come from Ubuntu's signed repositories.
- **Artifacts:** logs, stall inputs and libFuzzer crash/timeout/OOM/slow-unit inputs only. These are generated Markdown. There are no tokens, environment dumps or keys.

## Conditions for M1 (parser ACCEPTED)
1. Run the long ASan+UBSan libFuzzer campaign (30 min or more per target) once before M1 parser integration, then nightly. Keep the crash artifacts.
2. Run the one-cmark and visibility check on the final app binary and every linked framework, using an allowlist that includes weak symbols. Fail the build if a second cmark copy is present.
3. Implement the PARSER-AUDIT M1 runtime rules: a dedicated serial executor outside the cooperative pool, never on the main actor, newest-wins or try-lock, a watchdog, and stalled → tiling only. Write tests for them.
4. Correct the memory figures in the docs (1.5 GB on macOS, cite PARSER-MEM-002). Add the per-shape RSS baseline with a warning annotation, as monitoring only and not a limit.
5. Before the check becomes product CI: reject dot-files in verify-provenance, use `--no-filters`, and protect `tools/` and `Sources/CCmarkGFM/` with CODEOWNERS.

## Files
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/tools/verify-provenance.sh
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/tools/check-symbols.sh
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/tools/hash-iyal.sh
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/Sources/CCmarkGFM/gen/cmark-gfm_export.h
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/Sources/CCmarkGFM/shim/iyal_cmark.c
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/Sources/CmarkGFMWrapper/PositionMapper.swift (validateTiles :183)
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/VENDOR.md (lines 85–91)
- /home/user/iyal-karthik-md/Spikes/SPK-MD/PARSER-AUDIT.md (lines 89–90)
- /home/user/iyal-karthik-md/.github/workflows/spike-md-05.yml
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/fuzz/ (build-and-run.sh, build-and-run-mapper.sh, fuzz_parse.c, fuzz_mapper.swift)

(Private section stored in rmaheedharan/iyal-security, DOC-SEC-001.)
