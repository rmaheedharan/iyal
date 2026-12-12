# M0-09 xcode-ci-g workflow review (Yazhini)

_Recorded by Arul (team lead) word for word from Yazhini's report; her reviewer tools are read-only._

- Branch: m0/xcode-ci-g, range 70e0214..df1dc4c (commits 70c0387, a10eec6, 62109c8, 90aa03b, df1dc4c)
- Files: `.github/workflows/quality.yml`, `.github/workflows/runner-questions.yml`, `implementation/audit/GATE-OD-001-RUNNER-ANSWERS.md`
- Private details: none. No exploit-level content found; nothing filed in iyal-security.
- Verdict: **APPROVE WITH NOTES**

## 1. Workflow safety (S-WF rules, runner policy)

| Check | Result | Evidence |
|---|---|---|
| Least privilege | OK | runner-questions.yml:11-12 `permissions: contents: read`; no job-level permissions. Job log of run 48980513421 shows "GITHUB_TOKEN Permissions / Contents: read". |
| No secrets, signing, notarization or AI keys | OK | No `secrets.` anywhere. codesign is ad hoc only (`-s -`, :128, `CODE_SIGN_IDENTITY=-` at :132). No keychain use. |
| No pull_request_target, triggers limited | OK | :5-9 `workflow_dispatch` (no inputs) and `push` to `m0/xcode-ci-g` only. Both are on ALLOWED_TRIGGERS (static_checks.py:323). |
| Actions pinned | OK | :25 checkout pinned to d23441a4... (v6.1.0), the same pin as quality.yml:37. `persist-credentials: false` at :27. |
| Timeouts | OK | runner-questions :18 is 30 min. quality.yml:26 goes from 30 to 60 min; gate job 150627078726 took about 26.5 min, so 30 was too tight and 60 is still bounded. |
| No untrusted input in run: | OK | No `${{ }}` inside any run:. `XCODE_APP`, `PROJECT` and `SCHEME` are static `env:` values. |
| No write-back or push | OK | Token is read-only and credentials are not kept. No upload-artifact step. |
| Scratch only in temp dir | OK (wording note N3) | All probe files go under `$RUNNER_TEMP/rq`. `-derivedDataPath` is set to `$T/...`. The pbxproj edits apply only to the copy in `$T/pcopy` (:93-111). |
| Gate lint of the new file | OK for a10eec6; still running for the final version | quality run 48976486035 (a10eec6, first version) quality-gate: success. Run 48979073831 (90aa03b) was in progress and 48980513353 (df1dc4c) was pending when I reviewed. |

## 2. Cannot become required, cannot change a gate outcome

- The main ruleset 28937308 has no required status checks today (only deletion, non_fast_forward and pull_request rules).
- The job name `runner-questions` does not clash with `quality-gate` or any other quality.yml job name.
- runner-questions never runs on `pull_request`. If someone made it required by mistake, PRs would block (fail closed). It would not open a bypass.
- It uploads no artifact. The quality-gate download is limited to its own run. No tooling reads other workflows' check runs (grep for `check-runs`, `actions/runs` and `runner-questions` in tooling/ and .github/ finds nothing).
- `/.github/` is code-owned (.github/CODEOWNERS:23).
- `set +e` (:39) means the job is always green. The green status proves nothing about the probes; only the `RQ-` log lines are evidence. The answers doc uses the log lines correctly.

## 3. Answers doc: public safety and label accuracy

Public safety: OK. Every behaviour reported is general Apple toolchain behaviour, and the gate already rejects the risky form (references above). No bypass recipe against the current gate.

Labels against the job logs (runs 48979073852 and 48980513421, and 48977767329 for X-1):

- **F1 (Low, doc accuracy). R6-1b at GATE-OD-001-RUNNER-ANSWERS.md:15 is labelled ANSWERED but the logged evidence does not show it.** RQ-CLANG-WL (runner-questions.yml:59) is cut to 300 characters. The logged line ends inside the `-platform_version` arguments and contains neither `bogus_flag_zzz` nor `rsp.txt`. Its grep (`bogus_flag_zzz|rsp.txt`) would also match if `@rsp.txt` had not been expanded. Change: relabel PARTLY, or re-run with `grep -c bogus_flag_zzz` as R6-1a does. R6-1a is properly shown (RQ-CLANG-XLINKER count = 1).
- **F2 (Low, doc accuracy). The R7-1 conclusion at :23 does not follow from the test.** The `@srsp.txt` probe used `swiftc -typecheck`. The `bad-name` probe used `-emit-module`. swift-driver checks the module name strictly when it emits a module; in typecheck-only mode it can fall back to a default name. So "exit 0 vs exit 1" does not show that `@file` was expanded. Change: keep PARTLY, but remove the "so the driver expanded it first" sentence, or re-run both probes in the same mode. Gate impact: none. The gate rejects any word starting with `@` and allows only identifier shapes for the module name.
- N4 (doc). X-1 at :54 (`-dry-run` no longer supported, exit 64) comes from run 48977767329 (62109c8), not 48979073852. Cite that run.
- N5 (doc). P-3 at :50 says the cause of `read-write` was "not separated here". It comes from the project's own entitlements file: `Apps/macOS/IYAL/IYAL.entitlements:7` (`files.user-selected.read-write`), set as CODE_SIGN_ENTITLEMENTS at `project.pbxproj:317` and `:334`. Say so.
- The labels for R6-2, R7-3, R8-1..R8-4, R9-1..R9-3, R10-1, R11-1, P-1, P-2, P-3 (`get-task-allow` = true is shown in full in run 48980513421) and the NOT TESTED items all match the log.

## 4. Non-blocking notes (hardening)

- N1 (cost). runner-questions has no `concurrency:` group; every push to the branch starts a macOS job of up to 30 min. Before this branch merges to main, delete the workflow or drop its `push` trigger, so it does not stay as a dormant macOS job. Kaviya/Arul decide.
- N2. Because of `set +e`, the job never fails, so a failing probe is easy to miss. That is fine for a probe workflow. Do not reuse this pattern in a gating workflow.
- N3 (wording). The header comment (:2) and doc :4 say "scratch files only in the runner temp dir". xcodebuild also writes result bundles under `/var/folders/...` (visible in the RQ-ISA lines) and caches under `~/Library`. This is harmless on a throw-away hosted VM, but the wording should say "probe inputs and build output in the runner temp dir".
- N6 (merge condition). The quality-gate for the final workflow text (run 48979073831 / 48980513353) must finish green before merge. Only a10eec6's version has a finished gate pass.

## 5. Follow-ups for Karthik (not decided here)

1. **get-task-allow in Release ad hoc** (P-3): `com.apple.security.get-task-allow` = true was present in a Release build signed ad hoc. Check that S-XC-004 and the distribution artifact check reject it on the actual signed product, not only on build settings, and that CI's ad-hoc Release builds are not treated as distribution evidence.
2. **`-dry-run` is removed in Xcode 26.6** (X-1): `GATE-OD-001-XCODE-CHECK.md:215-216` and any other item that names `xcodebuild -dry-run` must be reworded to "scratch build". Decide whether that wording change needs the usual review round.
3. **Trailing `;` trimming** (R11-1): exactly one trailing `;` and the white space before it are removed; `Demo;;` stays `Demo;`. Confirm that the R11-2 rule (check doc :599-620) matches this exactly, including the white-space case, and add a negative test for `;;`.
4. **Plist escapes** (P-1): a malformed `\U` decodes to NUL and an unknown escape drops the backslash. Confirm that the gate treats both as errors (check doc :108) in every plist and entitlements reader, not only in the project file reader.
5. **Entitlement merge** (P-3/N5): build settings (`ENABLE_APP_SANDBOX`, `ENABLE_USER_SELECTED_FILES`) are merged with the entitlements file at signing. The S-XC-004 state check should read the merged signed result (`codesign -d --entitlements -`, without the deprecated `:`), not each source alone. Whether `files.user-selected.read-write` is the approved default is a security/permission default reserved for the product owner; confirm it is already approved.
6. **Leading `-` behind an empty reference** (R8-1): `$(NOPE)-Xzz` became `-Xzz`. The gate already covers this (xcode_checks.py:310). Make sure a negative test exists for the case.
7. **Untested items** R6-3, R6-4, R6-5, R7-2, R7-4, R8-3 (a project with an asset catalog) and R9-3 (needs a re-run without the TARGET_NAME override) stay open for the check doc.

## Addendum: re-check of the m0/xcode-ci-g fixes (Yazhini)

_Recorded by Arul (team lead) word for word from Yazhini's report._

Range checked: 384f073 and 6f17579 (`git -C /home/user/iyal-aravind-cig diff df1dc4c..6f17579`). I only read files and changed nothing.

## Verdict: APPROVED WITH NON-BLOCKING NOTES

My review notes N1 to N5 and F1 and F2 are closed. The `concurrency:` expression is safe.

## The `${{ }}` in `concurrency:` is safe
- Where: `.github/workflows/runner-questions.yml:15-17`. The expression is not inside a `run:` block, so no shell ever sees its value. GitHub only uses it as a grouping key and as a true/false value.
- The values come from `github.ref` and `github.event_name`, which come from GitHub, not from a commit message, PR title or other free text. Someone who can push a branch with an odd name only changes which group the run joins. They cannot run code.
- The form matches `quality.yml:17-19`, which the gate accepts (S-WF-014 refuses plain `cancel-in-progress: true`).
- One effect to know: the workflow has no `pull_request` trigger (`:6-10`, only `workflow_dispatch` and `push`). So `cancel-in-progress` is always false. The group still limits cost: at most one run per ref is active, and one more can wait. When a newer push arrives, GitHub cancels the run that is still waiting. That is enough for N1.

## Each note
- **N1 (cost):** closed. The `concurrency:` group is added. A removal note is in the workflow header (`:3`) and in the answers doc. Removing the workflow, or its `push` trigger, before main is still a Kaviya/Arul decision. Track it on the board.
- **N2:** nothing to change. It was a pattern warning: do not reuse `set +e` in a gating workflow.
- **N3 (wording):** closed. The header (`:2`) and the doc source line now say "probe inputs and build output in the runner temp dir".
- **N4, N5:** closed. P-3 now names `Apps/macOS/IYAL/IYAL.entitlements:7` and `project.pbxproj:317`/`:334`, and says the setting is owner-approved under XC-REAL-001. X-1 now gives its run and commit.
- **F1 (R6-1b):** closed. The probe now counts the marker with `grep -c`. The answer "no", based on run 48984131528 (0 lines), is supported. The doc keeps the rule that the gate must still reject `@` in `-Wl,`, because `ld` reads the file itself (R6-2). That part is correct and important.
- **F2 (R7-1):** closed. The over-strong conclusion is gone, and the answer stays PARTLY.

## Non-blocking doc notes (fix whenever the file is next edited)
1. **R6-1b:** the "observed output" column still says "the `ld` line contains the expanded flag", next to "0 lines". These contradict each other. Change it to "the `ld` line does not contain the expanded flag".
   The claim that clang "passes `@rsp.txt` on to `ld`" is inferred, not logged. Either log `grep -c rsp.txt` on the `ld` line too, or say "inferred".
2. **R7-1:** the answer has a broken sentence: "...while a plain bad name was, The two probes...". Fix the punctuation.
3. **P-2:** it still recommends `--entitlements -` for the CI step. Without `--xml`, current codesign prints a text dump, not a plist (see GATE-OD-002 review OD2-2). Change it to `codesign -d --entitlements - --xml <path>` and read stdout only, matching `GATE-OD-001-XCODE-CHECK.md:664` on `m0/gate-od-002`.

Files:
- /home/user/iyal-aravind-cig/.github/workflows/runner-questions.yml
- /home/user/iyal-aravind-cig/implementation/audit/GATE-OD-001-RUNNER-ANSWERS.md
