# Technical Spike Plan — M0

**Task:** M0-08 (Arul synthesis) of M0-03 (Aravind) and M0-04 (Karthik), with review input from M0-05 and M0-06.
**Status:** PROPOSED. No spike has been run. No technology is accepted by this document.
**Date:** 2026-12-06

**Where the detail lives.** Full spike cards, with experiment steps, fixtures and every threshold, are in:
- `implementation/audit/M0-03-SHELL-EDITOR-SPIKE-PLAN.md`, §6
- `implementation/audit/M0-04-CORE-SYSTEMS-SPIKE-PLAN.md`, §2.3 and §10

This file is the consolidated index, coverage check and schedule. Where the two differ, the cards govern experiment detail and this file governs ownership, routing and order.

## 1. Rules for all spikes

1. **Spike code is disposable.**
   - It lives on `spike/<id>` branches or outside the product repository. It is never merged into product modules (`ARCHITECTURE_SPIKE_PLAYBOOK.md`).
   - Spike runs must themselves satisfy ADR-004: no artifacts inside any test workspace.
2. **Thresholds are spike decision gates, not acceptance budgets.**
   - All numbers below are PROPOSED by the named developer.
   - Promoting any of them into an acceptance criterion is a criteria change and needs human approval (AC-NFR-002).
   - Absolute performance numbers are decided on the reference Mac, because GitHub runners are noisy.
3. **Library facts must be verified.**
   - Every library fact (version, licence, maintenance, transitive dependencies) must be checked against primary sources, with the date checked recorded, before an ADR is proposed.
   - All such facts in the audit are currently marked UNVERIFIED.
   - Bundling Mermaid JS, xterm.js, SwiftTerm or a Markdown parser is a major-dependency decision for the human (DR-K8).
4. **Routing follows the cloud-first model.**
   - **Cloud:** portable logic.
   - **GH:** the GitHub-hosted macOS runner, for build and automated native tests.
   - **Mac:** the personal Mac, only for interactive, VoiceOver, IME, signing or hardware checks. Each Mac run needs a `project/MAC_RUNNER_QUEUE.md` entry with the exact SHA.
5. **Reviews.** Every spike report is reviewed by Vignesh. Spikes touching security, untrusted content, processes or secrets are also reviewed by Yazhini. Iniya verifies the fixture runs independently.

## 2. Coverage: every P0 decision has a spike

| TD | Decision (P0) | Spike(s) | Owner | Co-owner / reviewer | Routing | Human input needed before start |
|---|---|---|---|---|---|---|
| TD-001 | Minimum macOS | SPK-TOOL-01 | Aravind | Arul, Iniya | Mac + GH | **Yes.** Audience/minimum OS and Intel support (D-item HD-07) |
| TD-002 | Xcode/Swift baseline | SPK-TOOL-01 | Aravind | Karthik | Mac + GH | Same as above |
| TD-019 | Runner label and Xcode selection | SPK-TOOL-01 | Aravind | Arul, Yazhini | GH | `macos-26` label vs local Xcode 27.2 needs resolving |
| TD-003 | Rich editor surface | SPK-ED-01/02/03 (+ SPK-WV-01 for option B) | Aravind | Karthik (engine stub), Nila, Iniya | GH + Mac | Nila's block visuals; dependency approval for any web editor framework |
| TD-004 | Markdown parser and preservation | SPK-MD-01…04 | Karthik | Iniya (corpus), Vignesh (VG-08 byte model) | Cloud/GH | None. **Can start first.** |
| TD-005 | Save/coordination strategy | SPK-WS-01…06 | Karthik | Yazhini (YZ-02/03), Vignesh (VG-12/13) | GH + Mac (external/network volumes) | DR-K1 (do OS xattrs count as app state?) affects pass criteria |
| — (ADR-004 validation) | Workspace isolation proof | SPK-ISO-01/02 | Karthik | Yazhini (YZ-01 hermetic harness), Iniya | GH | DR-K1 |
| TD-006 | Mermaid renderer/profile | SPK-MMD-01/02 + SPK-WV-01 | Karthik | Aravind (WebView host), Yazhini | GH + Mac (visual) | Dependency approval of pinned Mermaid (DR-K8) |
| TD-007 | First Mermaid editing model | SPK-MMD-03 (model) + **SPK-MMD-UI-01 (new, canvas)** | Karthik (model), Aravind (canvas) | Nila (UX-07) | Cloud + GH | DR-K7 / Nila H3 (meaning of "movement" in AC-DIAG-007) |
| TD-008 | SVG sanitizer/editable subset | SPK-SVG-01/02 | Karthik | **Yazhini co-owns the adversarial corpus** | Cloud + GH | DR-K5 / YZ Q8 (active content on save) |
| TD-010 | Terminal renderer and PTY | SPK-TERM-01/02/03 + SPK-TERM-UI-01 | Karthik (PTY, grid), Aravind (UI) | Yazhini (YZ-14 spawn rules) | GH + Mac | Dependency approval of the emulator |
| TD-013 | AI transport/abstraction | SPK-AI-01/02 | Karthik | Yazhini | Cloud | YZ Q1/Q2 (fallback and consent defaults) for the consent-gate tests |
| TD-015 | Sandbox/entitlements | SPK-SBX-01 | Aravind | Karthik (probes), Yazhini | Mac (signing) + GH partial | **Yes.** Distribution channel (D-item HD-07/AR-10). Needs a signing identity. |

**Gaps closed by this plan:**
1. **TD-007 canvas had no UI spike** (Aravind, M0-03). Added **SPK-MMD-UI-01**, owned by Aravind:
   - Experiment: render the SPK-MMD-03 model in a native canvas or the hardened WebView, with selection, keyboard node navigation, add/delete/reconnect, and inspector binding.
   - Gate: every edit round-trips through SPK-MMD-03 with untouched statements byte-identical (100%).
   - Gate: keyboard-only completion of 6 scripted edits (6/6).
   - Gate: VoiceOver announces node and edge labels (manual).
   - Starts after SPK-MMD-03.
2. **TD-016 (P1) blocks P0 TD-015** (PM-08/09). It is handled inside SPK-SBX-01; the distribution channel is a Tier A human decision.
3. **TD-012 (P1, Git)** is not M0, but YZ-04 (untrusted `.git/config` executes code) must be covered before *any* automatic Git call. **SPK-GIT-SEC-01** is added for M1 entry, owned by Karthik and reviewed by Yazhini:
   - Experiment: a hostile-repository fixture with `core.fsmonitor`, `core.hooksPath`, `diff.external` and filters.
   - Gate: zero canary executions from app-initiated read-only Git calls run with the hardened `-c` overrides, and `--no-optional-locks` set.

P1 spikes kept out of M0: SPK-AI-03 (TD-014, Foundation Models; Mac only), SPK-SVG-03 (TD-009), SPK-IDX-01 (TD-011).

## 3. Key gates (summary)

| Spike | Fixture | Must hold (pass/fail) | Artifact |
|---|---|---|---|
| SPK-TOOL-01 | Empty app, 1 XCTest, 1 XCUITest | Identical results on Mac and runner; XCUITest launches on the hosted runner; build < 10 min | xcresult, env log |
| SPK-SHELL-01 | 500-file synthetic tree in `git init` repo | Window interactive p95 ≤ 300 ms; focus order 20/20; restoration 20/20; menu validation 40/40; **`git status --porcelain` empty and zero new files (NSDocument negative control included)** | Report, screenshots, Instruments traces |
| SPK-ED-01…03 | ED-FX-01/02 (incl. Tamil), 03, size ladder S/M/L | Typing p95 ≤ 33 ms (M), ≤ 50 ms (L); source preservation 100% with zero out-of-span bytes; IME 0 lost chars in 80 compositions; keyboard-only 8/8 | Scorecard, traces, diffs, ADR draft |
| SPK-MD-01…04 | FX-MD-* (CRLF, BOM, front matter, HTML, footnotes, Unicode, malformed, size ladder) | INV-1 no-op identity **100% byte-identical**; INV-2 tiling 100%; INV-3 locality 100%; INV-5 re-parse stability 100% (VG-09); INV-8 0 crashes in 1M fuzz; 1 MB parse ≤ 150 ms | Per-fixture table, seeds, perf CSV |
| SPK-WS-01…06 | Disk images (APFS, case-sensitive APFS, HFS+, exFAT), 0 B–50 MB payloads | **Zero workspace artifacts at any instant** (FSEvents ledger) on APFS; kill at P0–P7 leaves old or new bytes 100%; ENOSPC leaves the original untouched 100%; external changes detected 100% before the final stat; residual window documented (VG `RENAME_SWAP` proposal evaluated) | Strategy matrix, ledgers, fault-injection logs |
| SPK-ISO-01/02 | Git repos with spaces, NFC/NFD, nested, external volume | 0 new/changed paths, 0 unlisted xattrs, **with no ignore file present and global excludes neutralized** (YZ-01) | Snapshot diffs |
| SPK-MMD-01…03 | FX-MMD-001…010 + adversarial set | 0 network requests; 0 script executions; untouched statements byte-identical 100%; `linkStyle` index handling 100% (KS-19) | Config doc, CSP, compatibility profile |
| SPK-SVG-01/02 | Hostile corpus (script, foreignObject, external refs, XXE, billion-laughs) + benign exports | 0 active-content executions or fetches in the render copy; on-disk bytes preserved for unsupported nodes | Threat model, corpus report |
| SPK-TERM-01/02/03 + UI-01 | FX-TERM-TUI deterministic fixture, recordings | Golden grid 100% of cells; resize 20/20; 0 zombies and 0 fd leaks in 1,000 cycles; Ctrl-C within 500 ms under flood; 0 silent overwrites in 10,000 interleavings | Grid diffs, traces |
| SPK-AI-01/02 | Mock-model matrix, fixture servers | 100% invalid ops rejected with the specific code; 0 byte changes without acceptance; **0 requests to the remote canary when the local model fails** (1,000 injections); 0 secrets in logs | Fixture results |
| SPK-SBX-01 | Sandboxed vs hardened-runtime builds | Viable only if the login shell, `git`, `~/.zshrc`, native workspace panel and ADR-004 cleanliness all work | Entitlement/trust-boundary table |

## 4. Order and dependencies

```
Wave 0 (now, cloud, no human input): SPK-MD-01→02→03→04, SPK-AI-01, SPK-SVG-01 (threat model + corpus with Yazhini),
                                      SPK-MMD-03 (model), SPK-TERM-01 harness design, fixture corpus M0-18 (Iniya)
Wave 1 (after Tier A decisions HD-07/HD-09): SPK-TOOL-01 → Xcode project (M0-17) → SPK-SHELL-01, SPK-SBX-01
Wave 2 (after SPK-TOOL-01 + engine stub C-contracts): SPK-ED-01..03, SPK-WV-01, SPK-WS-01..06, SPK-ISO-01/02,
                                      SPK-MMD-01/02, SPK-TERM-02/03, SPK-TERM-UI-01, SPK-AI-02
Wave 3: SPK-MMD-UI-01, ADR drafts → Vignesh/Yazhini review → human acceptance
```

**Critical path:** HD-07 + HD-09 (human) → SPK-TOOL-01 → M0-17 (Xcode + CI) → SPK-SHELL-01 / SPK-ED → TD-003 ADR → M1.

**Wave 0 is blocked by agent-control approval.** It writes code on spike branches. Per the reviewers' combined blocker list (M0-05b/M0-06b), Wave 0 code must not be committed until the [HUMAN] agent deny rules and the bootstrap exception (VG-07) are decided. Spike work can proceed in uncommitted local branches or scratch directories in the meantime.

## 5. Evidence already collected (read-only probes by Karthik, this Mac, 2026-12-06)

- `Data.write(.atomic)` creates a visible `<file>.sb-*` sibling **inside the workspace directory** during save. It is rejected as the save path (KS-05).
- `replaceItemAt` with staging outside the workspace showed no sibling. This is one sample; more are needed.
- The OS attaches a `com.apple.provenance` xattr to written files → DR-K1.
- `openpty` + `posix_spawn(POSIX_SPAWN_SETSID)` gives a correct controlling TTY, resize and EOF.
- The macOS 27.2 SDK exposes `PrivateCloudComputeLanguageModel` next to the on-device model. It should be treated as **remote** for consent and routing (DR-K6).

The probe code stays in the session scratchpad and is not repository evidence. Spike runs must re-create it under review.
