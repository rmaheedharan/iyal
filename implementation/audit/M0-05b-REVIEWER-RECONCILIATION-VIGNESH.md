Runtime model: claude-opus-5-5

# M0-05b Reviewer Reconciliation — Vignesh

Read-only. Inputs: `implementation/audit/M0-05-ARCHITECTURE-REVIEW.md` and `implementation/audit/M0-06-SECURITY-RELIABILITY-REVIEW.md`.

## Answers to Yazhini's questions

1. **YZ-03 / YZ-22: yes, both are correctness defects.** Cleanup that deletes by pattern breaks "no silent loss". Partial multi-file apply breaks AC-AI-010/011 and AC-WORK-007.
   - TD-005 should own one journal mechanism in WorkspaceAccess, stored in Application Support. It covers save transients, multi-file renames (AC-WORK-007) and change-set apply.
   - The change-set ADR then defines only the apply protocol (preflight all hashes, then commit in order, then roll forward or back) on top of that journal.
   - Two journals would diverge. I am raising VG-13's journal item to a TD-005 Blocker.
2. **YZ-19(c): agree. Preserve on disk and sanitize only the render/export copy.** Stripping on edit breaks AC-SVG-004 and AC-DOC-007.
   - One addition: the SVG editor must treat active-content nodes as opaque byte segments and never re-serialize them. Otherwise an edit-time rewrite can silently change them.
   - This needs a human decision.
3. **YZ-04: I did not find the fsmonitor/config code-execution path.** I only found the `index.lock` contention and the CLT shim (VG-20).
   - Agree: app-initiated read-only Git calls always use the hardened `-c` overrides, even in trusted workspaces.
   - Hooks and config execution are honored only on user-initiated commit in a trusted workspace.
   - VG-20 is folded into YZ-04 under your ownership, and I accept your severity.
4. **YZ-21(f) encoding and line endings: my scope (VG-08).** I own the policy and the byte-level invariant. Your fault-injection matrix reuses the fixtures. Neither of us drops it.
5. **YZ-21(a) TOCTOU window: concurrency design does not close it.**
   - Actor serialization removes only races inside the app (our save against our own watcher).
   - FSEvents is coalesced and has latency, so the watcher cannot serve as the pre-check. The re-stat and fingerprint just before the rename is the right control.
   - Improvement: replace with `renamex_np(..., RENAME_SWAP)` instead of a plain rename, then fingerprint the displaced file. If an external write landed inside the window, the displaced inode still holds it: swap back or raise a conflict, and nothing is lost.
   - Verify behaviour on non-APFS volumes. Where the swap is unsupported, document the residual window.
6. **YZ-28(a): yes, it is a contradiction.** The PRD's "workspace-specific profiles" conflicts with ADR-004:42.
   - Raise it as a requirement inconsistency for the human.
   - ADR-004 already allows the likely resolution (profiles in Application Support keyed by workspace, never read from the repository), so no ADR amendment is needed. Only the PRD wording needs approval.

## (a) Overlaps

Agreed severity is shown after the arrow.

| Pair | Owner | Agreed severity |
|---|---|---|
| VG-02 ↔ YZ-05 (server side: CODEOWNERS, ruleset) | Vignesh (gate design), Yazhini (controls) | Blocker → M0 exit |
| VG-26 ↔ YZ-05 (local: deny rules, PreToolUse hook, reviewer Bash allowlist) | Yazhini | Blocker → before any gate or production code (M0 start of implementation) |
| VG-03 ↔ YZ-05.3 / YZ-06 | Vignesh (plan and review model); Yazhini (secret placement, default token read-only) | Blocker → M0 exit; YZ-06 before any secret exists |
| VG-04 ↔ YZ-07 | Vignesh; Yazhini adds `persist-credentials`, `Package.resolved`-only resolution, ban on skip-validation flags | Blocks activation as a required check → M0 exit |
| VG-08 ↔ YZ-21(f) | Vignesh | Blocker → TD-004 spike design |
| VG-12 ↔ YZ-21 / YZ-13 | Vignesh (identity, metadata, echo suppression, case/NFC); Yazhini (path escape, Git-in-progress, FSEvents drops, resurrection); symlink policy is joint and needs a human decision | P1 → M1 |
| VG-13 ↔ YZ-03 / YZ-22 | Yazhini (cleanup safety); Vignesh (error taxonomy, apply protocol) | Blocker → TD-005 acceptance |
| VG-11.5 ↔ YZ-14 | Yazhini (fd, env, setsid, SIGHUP, TCC); Vignesh (threading, back-pressure) | P1 → before TD-010 ADR |
| VG-14 ↔ YZ-02(c,d) / YZ-21(b,d) | Vignesh (autosave/NSDocument decision); Yazhini (leak paths) | P1 → M1; YZ-02 is a Blocker for TD-005 |
| VG-15 ↔ YZ-25 | Vignesh (sequencing); Yazhini (entitlements, updater) | Blocker → before E1-02 (see b2) |
| VG-18 ↔ YZ-18 | Yazhini (WebView security); Vignesh (compatibility profile, AST, layout) | P1 → TD-006 |
| VG-19 ↔ YZ-14(c) / YZ-16 | Yazhini (environment discovery, escape sequences); Vignesh (emulator-agnostic API) | P2 |
| VG-20 ↔ YZ-04 / YZ-28(d) | Yazhini | Blocker → TD-012 and any automatic Git call |
| VG-23 / VG-24 ↔ YZ-28(b) "Tess" | Vignesh | P2; the CI owner assignment is P1 under VG-24 |

## (b) Disagreements

1. **YZ-07 is P2 in Yazhini's report; I hold VG-04 at P1, blocking M0 exit.**
   - Evidence: `xcodebuild test` exits 0 when tests are skipped or when zero tests run (template :81-88). The template also uses `if-no-files-found: warn` (:98).
   - That is fail-open against ENG-BOOT-006 and ENG-GHA-003, independent of SHA pinning.
   - Proposed settlement: everything in VG-04 + YZ-07 blocks activating the required check.
2. **Timing of YZ-25 (P1 at TD-015) versus VG-15 (Blocker for E1-02).**
   - The sandbox decision sets the Application Support location: container or `~/Library` (ADR-004:22).
   - The bundle ID keys Application Support, Keychain and TCC grants. Changing either after the Xcode project exists means a migration (her own YZ-25(d)).
   - My position: decide TD-015 and the bundle ID before the Xcode project is created.
3. **YZ-05 remedy detail (agree on severity, differ on mechanism).**
   - The glob deny rule `Bash(git commit*-n*)` matches legitimate messages such as `-m "e2e-network"`.
   - Prefix-style deny rules are also evaded by `git -C . commit -n`, `sh -c` or aliases.
   - Prefer a PreToolUse hook that parses argv and fails closed. Treat local controls as defence in depth; the server-side controls are authoritative.
4. **VG-01 (gate profiles under cloud-first) is not addressed in YZ-06/07.** This is a request, not a disagreement: Yazhini, please state which security checks you require locally in cloud and which may be deferred to CI (my question 4).

## (c) Consolidated blocker list

**Blocks M0 start** (before M0-09 is implemented or committed):
- VG-22: single approval-checkpoint rule (human).
- VG-01: environment-aware gate profiles, with `DEFERRED_TO_CI` reported and never counted as a pass (human).
- VG-06: stable requirement IDs and a pinned specification baseline (human).
- VG-07: a recorded bootstrap exception for the gate's own commits (human). Previously P1; promoted, because the first gate commit needs it.
- YZ-05, local part: deny rules or PreToolUse hook, a reviewer Bash allowlist, and write-blocking on `acceptance/`, gate and `.claude/` paths (human approves the settings change).
- VG-08: byte, encoding and offset model written into the TD-004 spike criteria.

**Blocks M0 exit:**
- VG-03 + YZ-06: GitHub plan, review model, secret placement and default token (human).
- VG-02 + YZ-05, server part: CODEOWNERS and a ruleset requiring code-owner review, with no bypass actors.
- VG-04 + YZ-07: CI fail-open fixes before activation.
- VG-05: expected-vs-executed test inventory.
- VG-15 + YZ-25: TD-001, TD-002, TD-015 and the bundle ID decided before E1-02; the roadmap lists every P0 ADR.
- VG-24 and VG-25: named owners; no self-verification of the gate.
- If TD-005 is accepted in M0: YZ-02, YZ-03 and the VG-13 journal. Otherwise these become an explicit hold point that blocks M1.

**Blocks M1:**
- VG-10: joint Editor↔DocumentEngine contract.
- VG-09: post-edit re-parse invariant.
- VG-11: concurrency and isolation map.
- VG-12 + YZ-21 + YZ-13: save, identity and path policy; the symlink policy needs a human decision.
- VG-14: autosave policy (human).
- VG-16 (P1 portion only): portable targets build and test on Linux.
- VG-21: milestone-scoped execution of AC-WORK criteria; a TD-003 hold point blocks M1.
- YZ-01: hermetic cleanliness harness (M1 exit evidence).
- YZ-04: only if M1 runs any Git command, such as status badges in the file tree.

## (d) Downgraded to non-blocking

- **VG-16, pbxproj and single-package layout** → Recommendation. The Linux-buildable portable-target part stays P1 because VG-01 depends on it.
- **VG-17, module homes for Git, Search and Export** → Recommendation until M7. The change-set home stays P2 and is now partly absorbed by the journal agreed in Q1.
- **VG-20** → withdrawn as a standalone finding; superseded by YZ-04.
- **VG-23** (versions, names, stale Mac routing) → Recommendation, except where it feeds VG-06 (baseline) and VG-15 (bundle ID).
- **VG-26, reviewer web tools and messaging channel** → Recommendation. The permission-enforcement part moves to YZ-05.
- **VG-27** (impact analysis, timing of commit-gate evidence) → Recommendation, to be folded into the M0-09 design.
- **VG-18, manual Mermaid layout** → Deferred decision until M3.
- **VG-28, VG-29** remain Recommendations.

Verdict unchanged: **CHANGES REQUIRED.**
