# M0-09 GATE-OD-002 review (Yazhini)

_Recorded by Arul (team lead) word for word from Yazhini's report; her reviewer tools are read-only. The private part is in rmaheedharan/iyal-security `m0/security-notes` `m0/M0-09/GATE-OD-002-P1-PRIVATE-YAZHINI.md`._

Reviewed: branch `m0/gate-od-002`, commit 210d25a (one commit on 6850ca9), worktree /home/user/iyal-karthik-od2, plan `implementation/audit/GATE-OD-002-PLAN.md`.
Method: read the diff and the code around it; ran small read-only probes against the scan functions at 210d25a and at 6850ca9 (from a `git archive` copy in my scratchpad). Ran `Tests/Gate/test_neg_xcode_round12.py`: 25 tests, OK. Ran `test_gate_spec -k test_stage_times`: 1 test, OK. The working tree is still clean.

## Verdict: CHANGES REQUIRED

There is one reason, and the commit did not cause it. The code this commit changes is sound: the trim, the timers and the new tests add no regression. But the plan says P-1 ("every plist reader") is closed, and it is not. The entitlements reader has a gap that has been there since before this commit, and no test covers it (OD2-1). Close it on this branch, or mark P-1 open again in the plan with an owner, before this branch is counted as answering my section 5 item 4. The other items below do not block.

## Findings

### OD2-1 (Medium, blocking for P-1 closure; existed before this commit). Binary entitlements reader is less strict than the XML path
- Where: `tooling/spec/xcode_checks.py:1705-1719` (`_ent_dict`, the `bplist00` branch). The XML-only check is at `:1695` (`_plist_keys_unique`). The test is at `Tests/Gate/test_neg_xcode_round12.py:196-210`.
- Public pointer (safe for this repo): "The binary-plist path in `_ent_dict` skips checks that the XML path does. See private note GATE-OD-002-P1 in iyal-security."
- Impact: an entitlements file can hold a weakening entitlement that S-XC-004 does not report.
- Fix: see the private text below. Add negative tests that use hand-made binary plists.

### OD2-2 (Low, not blocking). The plan's codesign command will not give parseable plist output
- Where: plan section 5 point 1 (`GATE-OD-002-PLAN.md:69`) and `implementation/audit/GATE-OD-001-XCODE-CHECK.md:650`. I wrote the same wording in my earlier follow-up, so this corrects me too.
- Problem: with current codesign, `codesign -d --entitlements -` without `:` prints a readable text dump, not a plist. To get XML you need `--xml`. Fed the text dump, `_ent_dict` would fail closed (S-XC-000), so this is not a bypass, but the step would never work.
- Fix: use `codesign -d --entitlements - --xml <path>` and parse stdout only (codesign writes the `Executable=` line to stderr). Fix the wording in both files.

### OD2-3 (Low, not blocking; status of round-12 N1). Unicode spaces are still trimmed, and my round-12 N1 text was partly wrong
- Where: `tooling/spec/xcode_checks.py:1758` (`\s*$` in `_XCC_SETTING`) and `:1766` (`str.rstrip()` in `xcc_trim`).
- Probe results:
  - Before this commit (6850ca9): `SDKROOT = macosx<NBSP>` and `PRODUCT_NAME = Demo<NBSP>` already gave no finding at all, not even a change finding. So my round-12 N1 sentence "a new line still gets an S-XC-001 change finding" was wrong for these values.
  - At 210d25a: `macosx<NBSP>;`, `macosx<U+3000>;` and `5.0 <U+2003>;` also give no finding.
- What this means: the trim adds no new kind of value. A value that ends in `;` now behaves exactly like the same value without `;`, and that case already existed. So question (1) gets no new bypass from this commit. But the gap and Xcode's parser still read these values differently (Xcode most likely strips only space and tab). The extra character cannot make an option, a path or a variable reference: `-` words, `$`, `/` and `@` are still caught, as probes with `Demo<NBSP>-Xzz;` and `-fuse-ld=lld<NBSP>;` showed.
- Hardening: use `[ \t]` instead of `\s` in `_XCC_SETTING`, and `rstrip(" \t")` in `xcc_trim`. Or reject non-ASCII space characters (Unicode category Zs other than U+0020) in xcconfig values with S-XC-000. Add a test for `SDKROOT = macosx<NBSP>;`. On a runner, confirm that `SDKROOT = macosx<NBSP>` makes Xcode fail and is not read as a path.

### OD2-4 (Info). Old approval digests: "stay valid" is not exactly true, but it fails closed
- Where: `xcode_checks.py:1785-1789` and `:1818-1826`.
- State-finding digests keep the original text, as claimed (`ln` uses `val`, `:1882`), and the test at `test_neg_xcode_round12.py:158` checks this. But lines like `SWIFT_VERSION = 6.0;` are no longer tracked, so a change-set or order digest (S-XC-001 "flags", S-XC-003 "order") for a file that holds such lines can change. Result: either no finding, which is correct because the value is allowed, or a new digest that needs a new approval. It never widens what is allowed. Fix the plan wording.

### OD2-5 (Info). Test gaps worth adding (not blocking)
- R8-1 clean case (`test_neg_xcode_round12.py:223`): only `EXECUTABLE_NAME` in xcconfig is checked. My probe shows `$(NOPE)Xzz` gives S-XC-001 but not S-XC-000 for all four name settings in both xcconfig and project file, so the dash test really separates the two cases. Put the loop over all four keys and both readers into the test.
- Project-file `\U` surrogates (`\UD800`, and a surrogate pair): today they are refused or flagged (S-XC-001 or S-XC-000) with no crash. Add a test so that stays true.

## Answers to the five questions

1. **Trimmed value (`xcc_trim`):** no bypass from this commit. `xcc_trim` matches the runner probe R11-1 for every ASCII case in the table. The plain-SDK early return in `_xcc_state_code` (`:1774`) only applies to `SDKROOT` with a value that already passes `_SDK_PLAIN`. `dangerous_flag` still reads the original value. `scan_xcconfig` checks state on both forms (`:1881`), and `checked_problems` reads the trimmed value, as in round 12. Digests and finding text keep the original. The one remaining difference from Xcode is Unicode space characters (OD2-3), and that existed before.
2. **Plist escape tests:** the project-file reader is well covered: every bad escape form in a value and in a key, decoded NUL and control characters, and the forms Xcode writes. `.xcscheme` files are read by ElementTree, which refuses NUL. The XML entitlements path is covered. The binary entitlements path is not (OD2-1). So P-1 is not closed yet.
3. **R8-1 test:** it is right and it separates the cases (see OD2-5). It passes.
4. **Stage timers:** they cannot leak secrets or change a decision. `timed()` (`gate.py:559`) records `time.monotonic()` in a `try/finally` and lets exceptions through unchanged (EnvMissing still reaches the handler). Stage names are fixed strings or test ids from `spec/tests.toml`. No environment, path or output text goes into stderr, the JSON (`:1322`) or the Markdown (`:1367`). No decision reads `stage_timings`. Whether the report schema should list the extra key is a separate spec decision.
5. **get-task-allow proposal:**
   - **The artifact check is the right control.** Only the signed product shows what Xcode adds at signing time. Conditions:
     - (a) Use `--xml` (OD2-2).
     - (b) Check every signed Mach-O and nested bundle (helpers, XPC services, frameworks), not only the main executable.
     - (c) Compare the result with an allow-list of the entitlements we expect, so a new entitlement Xcode adds is seen. Today `ENT_BAD` is only a deny-list.
     - (d) In PR CI builds, keep `disable-library-validation`, `allow-dyld-environment-variables`, `allow-unsigned-executable-memory`, `allow-jit`, `cs.debugger` and missing sandbox blocking. Only `get-task-allow` may be downgraded to information in an ad-hoc build.
     - (e) Decide "release candidate" from the protected release mode or environment, not from a product name, label or workflow input that a PR can set. In that mode, `get-task-allow` present with any value other than false must block.
     - (f) An ad-hoc (`-`) signature must never count as distribution evidence. I agree with point 2.
   - **`CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO`:** safe to try on a hosted runner if it stays a throw-away experiment: a scratch branch or scratch copy, an ad-hoc signature, no signing secrets, and not merged without S-XC-004 approval. It is not a replacement for the artifact check. Most likely `get-task-allow` comes from development or ad-hoc signing, and a Developer ID export removes it anyway. The real risk is that the same switch could also drop entitlements that Xcode builds from build settings (`ENABLE_APP_SANDBOX`, `ENABLE_USER_SELECTED_FILES`). Then the source check would pass while the app ships without a sandbox. So run the experiment only together with an artifact entitlements dump. Accept the setting only if the run shows all three: `get-task-allow` is gone, `app-sandbox` = true and the approved file entitlements are still there, and the app launches. Owner: Aravind runs it, I review.
   - `files.user-selected.read-write` is already approved in DECISION_LOG XC-REAL-001; I did not reopen it. The plan's product-owner question on it (`GATE-OD-002-PLAN.md`, end of section 5) is out of date. Update it to point to XC-REAL-001.

## Files
- /home/user/iyal-karthik-od2/tooling/spec/xcode_checks.py (1705-1719, 1758, 1762-1789, 1873-1882)
- /home/user/iyal-karthik-od2/tooling/spec/gate.py (559-566, 1322, 1367-1368)
- /home/user/iyal-karthik-od2/Tests/Gate/test_neg_xcode_round12.py (108-225)
- /home/user/iyal-karthik-od2/implementation/audit/GATE-OD-002-PLAN.md (section 5)
- /home/user/iyal-karthik-od2/implementation/audit/GATE-OD-001-XCODE-CHECK.md (650)
