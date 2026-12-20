# IYAL Core-First Plan (Core-1)

**Owner of this file:** Kaviya (Product Manager)
**Written:** 2026-12-20
**Status:** Q2 to Q5 ANSWERED "all A" by the owner (2026-12-20); Q1 (Core-1 by Wednesday) was recorded as option A from the owner's "all A". The owner also asked to check Ghostty as the embedded terminal (section 3, SPK-TERM-02).
**Earlier status:** PROPOSED. This file changes no requirement and no acceptance criterion. Parts that need the owner are in section 6 as questions with choices. Day numbers are my estimates and are marked "to confirm".
**Why:** the owner wants to use the core features early and add enhancements after. Core means four things: write Markdown, edit it in a rendered view, draw diagrams (Mermaid), and use a real terminal.
**Related:** `implementation/M1_BACKLOG.md` (task IDs below), `project/PRODUCT_PLAN.md` (milestones), `Spikes/SPK-TERM/NOTE.md` (PR #63, passed).

## 1. What "Core-1" is

One build the owner can download and use. It has:

| Core feature | What the owner can do | Milestone parts used | Requirement IDs |
|---|---|---|---|
| Write | Open a folder, create, edit, save, reopen Markdown. Bytes are kept. | M1 (without the extras in section 5) | FR-DOC-002, 003, 004, FR-EXP-001, FR-WS-005 |
| Rendered view | Edit headings, bold, italic, links, lists, quotes and code blocks without seeing the syntax marks. | M2 first part only | FR-DOC-001 (P0) |
| Diagrams | Insert and edit a flowchart visually. It is stored as a normal Mermaid block. Unknown Mermaid text is kept. | M3 | FR-DIAG-001, 002, 003 |
| Terminal | A real shell panel in the opened folder. Several sessions. Full-screen tools work. | M6 first part only | FR-TERM-000..007 |

Not in Core-1 (comes after, section 5): AI (M5), SVG (M4), Git/search/export (M7), release work (M8), and the "extras" of M1, M2, M3 and M6.

## 2. Honest note on the date

The owner asked for everything up to M8 by the end of Wednesday 2026-12-23. I do not think the team can do that with quality: M4, M5, M7 and M8 are large and need owner decisions that are not made yet (providers, SVG sanitizer, DOCX, signing). A PR also takes about 10 to 30 minutes of CI, two developers write the code, and at most 3 threads run at once. My guess is that **Core-1 by Wednesday is possible but tight**. Question Q1 asks the owner to choose.

## 3. Order of work

Lanes are the people who write code. Karthik does engine and services. Aravind does UI. Nila, Iniya and the reviewers work in parallel and never touch the same files as the developers. "Day" is my estimate (to confirm).

### Step 0: first, small and in parallel (Sun 20 Dec)

| ID | Task | Owner; review | Notes |
|---|---|---|---|
| M1-32 | Gate allows bare `@rpath` (XC-RPATH-001) | Karthik; Vignesh, Yazhini | Needs `gate-parity` green. M1-17 needs it. |
| M1-35 | Sandbox OFF for the download build (SBX-OFF-001). Needed for a real terminal (PR #63: with the sandbox ON there is no Ctrl-C or resize). | Aravind; Yazhini, Vignesh | Security change: the owner also approves the PR to `main`. Owns the Xcode project file first. |
| CORE-UX | Three short UX contracts: terminal panel (UXC-TERM-01), rendered-view blocks (UXC-DOC-02; also the "block visuals" condition of EDITOR-TK2-001), diagram editor (UXC-DIAG-01). No Swift. | Nila; Iniya | Docs only, no file clash. May be 3 PRs or one. |

### Step 1: foundations (Sun 20 to Mon 21)

| ID | Task | Owner; review | Depends on |
|---|---|---|---|
| M1-17 | Parser into the product (cmark-gfm, position mapper, one-cmark check). Xcode project edits come last, after M1-35 merged. | Karthik; Vignesh, Yazhini | M1-32 |
| CORE-00 | Layout slots in the window: editor area, diagram area, bottom panel. One small PR so editor, diagram and terminal lanes do not fight over `WorkspaceView.swift`. | Aravind; Vignesh | M1-35 merged |
| SPK-TERM-02 | One-day spike: terminal screen. **Lead candidate: Ghostty (libghostty)**, asked for by the owner. Questions to answer with evidence: licence (to confirm from the official repo); is the embedding API usable and stable enough (web notes say it is not yet stable and has no official release; the official project is splitting out `libghostty-vt`, which parses sequences and keeps terminal state, and a third-party Swift package wraps a prebuilt XCFramework, both secondhand and to confirm); can it run on our own PTY from PR #63 (sandbox OFF) or does it want its own; build and pin on the GitHub macOS runner; keyboard, Tamil/IME input, resize, full-screen tools (`fx-term-tui`); size and supply-chain provenance (prebuilt binary or built from a pinned source). Fallbacks, only if Ghostty fails: another open-source Swift emulator, then our own. The owner approves the dependency with the result. | Karthik; Vignesh, Yazhini (supply chain) | none (PTY part passed) |
| SPK-MMD | One-day spike: Mermaid renderer pinned and offline, restrictive WKWebView, flowchart parse and serialize round trip (TD-006, TD-007). | Aravind with Karthik; Yazhini (security of the web view) | none |

### Step 2: the core features (Mon 21 to Tue 22)

Three streams that touch different files, so they run side by side (3 threads).

| Stream | Tasks in order | Owner; review |
|---|---|---|
| Editor | M1-19 source-aware model → M1-20 typed edits and undo → M1-21 TextKit 2 editor → M1-22 save through the engine → **CORE-R1 rendered view** (FR-DOC-001 blocks, native text; follows UXC-DOC-02) | Karthik (19, 20, 22); Aravind (21, R1); Vignesh, Yazhini on 19, 20, 22; Vignesh on 21, R1 |
| Terminal | **CORE-T1** PTY service with the exec helper, sessions, resize, environment allow-list (FR-TERM-001..003, 005, 006) → **CORE-T2** terminal panel with the emulator, keyboard, full-screen tools, "terminal is not the AI" label (FR-TERM-004, 007) | Karthik (T1), Aravind (T2); Yazhini, Vignesh |
| Diagrams | **CORE-D1** show Mermaid blocks as pictures in the rendered view, read only, unknown text kept → **CORE-D2** insert and edit a flowchart visually, saved as a Mermaid block | Aravind with Karthik; Yazhini (web view), Vignesh |

Because two developers cannot fill three streams at once, the likely order is: Karthik takes the editor engine, then the PTY service; Aravind takes the editor surface, then the terminal panel, then the diagrams. If the second developer slot is free sooner, Mermaid starts first. This is the main schedule risk.

### Step 3: finish (Tue 22 to Wed 23)

| ID | Task | Owner; review |
|---|---|---|
| M1-33 | Automatic text changes guard (TEXTSUBST-001) | Nila, then Aravind; Vignesh |
| M1-24 | Autosave and crash safety (AUTOSAVE-001) with M1-30 and M1-31 notes first (Nila, Yazhini) | Karthik; Vignesh, Yazhini |
| CORE-EXIT | Iniya runs only the Core-1 acceptance list (section 4) on the exact commit and writes a short evidence table. Vignesh and Yazhini do one exit review. Arul sends the owner the test download link. | Iniya; Vignesh, Yazhini |

## 4. Core-1 acceptance list (existing IDs only)

AC-WORK-002, 003, 004, 006, 007 (create/open/offline/external change/safe create), AC-DOC-005, 006, 007, 008, 009, 010, AC-NFR-004, AC-IO-003 (write/edit); AC-DOC-001, 002 (rendered view, the first-part blocks only); AC-DIAG-001, 002, 003 (and AC-DIAG-004 GitHub compatibility, which Iniya marks "part" (flowcharts only) in the evidence table; the AC itself is not split or edited); AC-TERM-001, 003, 004, 005, 006 and AC-TERM-017 (terminal is clearly not the AI assistant) (to confirm the exact IDs with Iniya). Any AC that Core-1 only partly meets is shown as "part" in the evidence table, not as passed.

## 5. Moved after Core-1 (milestone order only, no scope removed)

| After Core-1 | Tasks |
|---|---|
| Rest of M1 | M1-08, 09, 10, 11 (hardening and close guard follow-ups), M1-13 multiple documents (AC-WORK-016), SHIP-12 rename, move, delete, M1-15 isolation part 2, M1-16, M1-23, M1-25 to M1-28, M1-34, full M1 exit M1-29. M1-18 long fuzz and nightly run in CI in the background; its runtime rules (conditions 3, 4) stay in Core-1. |
| Rest of M2 | Tables, images, outline, links, assets (FR-DOC-005..008, AC-DOC-003, 004) |
| Rest of M3 | Other Mermaid diagram types (FR-DIAG-004) |
| Rest of M6 | Profiles, search, placement, exit confirmation (FR-TERM-008..012) |
| Later milestones | M4 SVG, M5 AI, M7 Git/search/export, M8 release. Order after Core-1 (my suggestion): M5 AI and M4 SVG start in parallel with the rest of M1/M2, M7, then M8. |

Rule: Core-1 is **not** the M1 exit. The M1 exit (D-01 style go/no-go) still happens later and covers every M1 acceptance criterion.

## 6. Questions for the owner (recommended choice first)

**Q1. What is the target for Wednesday?**
- (A, recommended) Core-1 by Wednesday (write, rendered view, flowchart, terminal). Then M5, M4, M7, M8 in order; I will send a dated plan when Core-1 ships.
- (B) Keep "everything to M8 by Wednesday". The team will cut review rounds and tests to try, which breaks the quality rules; the work will likely not finish. Not recommended.
- (C) Core-1 by Friday 25 Dec instead, with more safety margin.

**Q2. Is "rendered view" for Core-1 only the basic blocks?** (headings, bold, italic, links, lists, quotes, code). This moves FR-DOC-005..008 (tables, images, outline, links) and AC-DOC-003, 004 to after Core-1. The AC text does not change.
- (A, recommended) Yes. (B) No, include tables and images (about 1 to 2 more days).

**Q3. Mermaid: flowcharts only in Core-1, and may the team add a pinned Mermaid JavaScript file inside the app (offline, no network, restrictive web view)?** This is a new dependency (TD-006, D-18). FR-DIAG-004 (other diagram types) stays later.
- (A, recommended) Yes, approve the spike now; the final dependency approval comes with the spike result. (B) No JavaScript; draw our own flowchart view (slower, more work).

**Q4 (answered A; Ghostty is the lead candidate). Terminal emulator.** The PTY part passed (PR #63). The part that shows text on screen needs either an existing open-source Swift emulator or our own code (TD-010).
- (A, recommended) Spike one day (SPK-TERM-02) and ask you to approve the dependency with the result. (B) Write our own from the start (slower, more risk).

**Q5. May Core-1 use a smaller exit check (section 3, CORE-EXIT) before the full M1 exit?** The full M1 exit still happens later.
- (A, recommended) Yes. (B) No, run the full M1 exit first (adds days).

Anything not in these five questions is covered by approved specs and decisions (EDITOR-TK2-001, TEXTSUBST-001, AUTOSAVE-001, SBX-OFF-001, XC-RPATH-001, DR-K8-PARSER-003, ADR-007).

## 7. Risks

1. Two developers, three lanes. One long review round can stall a lane.
2. Hot files (`WorkspaceView.swift`, `WorkspaceModel.swift`, `WorkspaceFiles.swift`, Xcode project file): CORE-00 and the order in `implementation/M1_BACKLOG.md` section 3 reduce clashes.
3. Mac CI takes 10 to 30 minutes per push; every step counts on the real result for the exact commit.
4. The rendered view must keep source bytes exact (FR-DOC-004). If R1 cannot, it ships as styled source and the owner is asked.
5. Without the sandbox (SBX-OFF-001) the security review in M1-35 must finish before the terminal ships.
