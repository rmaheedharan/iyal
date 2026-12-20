# UXC-TERM-01: Terminal Panel (Core-1)

**Author:** Nila (UX). **Date:** 2026-12-20. **Status:** DRAFT for Aravind (build), Karthik (PTY), Iniya (tests), Yazhini (security look).
**Feeds:** CORE-T2 (panel and emulator view). **Refines:** `ux/screens/UX-19-INTEGRATED-TERMINAL.md`. **Does not** add, remove or change any requirement or acceptance criterion; AC IDs are only for tracing.
**Traces:** AC-TERM-001, 003, 004, 005, 006, 017 (Core-1 list). FR-TERM-000..007. **Not in this note (later):** profiles, search, detach window, "Open Terminal Here" (AC-TERM-002 comes with FR-TERM-009), exit confirmation (FR-TERM-008..012).
**Facts not checked:** HIG points are from working knowledge and must be re-checked on a Mac. The emulator choice (Ghostty or another, SPK-TERM-02) is not made. This note says what the user must get, whatever the emulator is. Section 7 lists what the emulator must give the UI.

## 1. Where it lives

- TERM-L01. A bottom panel under the editor area, inside the workspace window. The editor above keeps its state, scroll and selection when the panel opens, closes or is resized.
- TERM-L02. Default height 240 pt, minimum 120 pt, maximum is the window height minus 160 pt for the editor. The divider is the system split view divider and can be dragged. Double-click on the divider toggles between the last height and closed. The height is remembered per window (app-owned storage, never in the workspace).
- TERM-L03. Panel header (28 pt): session tabs on the left, `+` (New Terminal) and a Close Panel button on the right. Under the header: the terminal area. No toolbar inside the terminal area.
- TERM-L04. Each session tab shows: name (default the shell name, for example `zsh`), a status dot (see 3), and a close button on hover and on the selected tab. Tabs scroll if there are many.
- TERM-L05. A one-line identity strip sits in the header, right of the tabs, in secondary text: `Terminal · zsh · ~/notes/project`. It shows shell name and working folder (the shell's current folder, updated when it changes; long paths shorten in the middle). The word "Terminal" is always there. This is the AC-TERM-017 label.

## 2. Open, close, switch

| ID | Action | Behaviour |
|---|---|---|
| TERM-A01 | View > Show Terminal / Hide Terminal, **Ctrl+`** | Shows or hides the panel. If the panel is open and focus is elsewhere, Ctrl+` first moves focus into the terminal (the menu item then reads **Focus Terminal**); pressing it again with focus in the terminal hides it (item reads Hide Terminal). The menu title always says what the shortcut will do. First open with no session starts one session in the workspace root (AC-TERM-001). The menu title flips Show/Hide. Ctrl+` is the Mac convention (Xcode, VS Code). It is the one allowed Ctrl+character shortcut, because the shell never needs it. |
| TERM-A02 | Terminal > New Terminal, **Shift+Ctrl+`** | New session, same folder as the workspace root. The new tab is selected and has focus. |
| TERM-A03 | Terminal > Close Terminal, **Cmd+W** only when the terminal has focus | Closes that session (see 4 for a running process). Otherwise Cmd+W stays "Close Window" (UXC-SHELL-01-W08). |
| TERM-A04 | Terminal > Next / Previous Terminal, **Ctrl+Tab / Shift+Ctrl+Tab** while the panel has focus | Cycles sessions. Also Cmd+1..9 is **not** used (reserved for the shell contract). |
| TERM-A05 | Terminal > Clear Screen, **Cmd+K** | Clears the screen and scrollback of the selected session, like Terminal.app. Does not stop the process. |
| TERM-A06 | Close Panel button or Hide Terminal | **Hides only.** Sessions keep running (AC-TERM-006). When the panel is closed and at least one session is running, the status bar (if present) or View menu shows "n terminals running". No toast. |
| TERM-A07 | Window shows the panel again | The same sessions, the same scrollback, the same selected tab, and focus back in the terminal. |

The Terminal menu exists only from the day the panel ships. It is not an empty menu before that (UXC-SHELL-01-M00).

## 3. States

| ID | State | What the user sees |
|---|---|---|
| TERM-S01 | No session (panel open, all closed) | Centered: "No terminal is open." and a default button **New Terminal**. |
| TERM-S02 | Starting | Tab dot grey, text area empty. Under 1 s no extra text. If still starting after 1 s: "Starting shell…" in the area. Input typed in this time is queued and sent when the first prompt is drawn (the PTY note says zsh drops early input). |
| TERM-S03 | Running | Tab dot green. Normal. |
| TERM-S04 | Exited, code 0 | Tab dot grey. The output stays. Last line, drawn by the app (not by the shell, in secondary text): "Process finished. Press Return to close, or choose New Terminal." |
| TERM-S05 | Exited with error / killed by signal | Tab dot red. Same as S04 with the code or signal: "Process exited with code 127." Never auto-closes. |
| TERM-S06 | Shell not found, not executable, or permission denied | Panel shows a message, not a blank screen: "IYAL could not start your shell (`/bin/zsh`). The file was not found." with buttons **Try Again** and **Use /bin/zsh**. No silent install of anything. |
| TERM-S07 | Workspace folder missing | "The folder for this terminal is no longer available." Session shows S05 style. New Terminal is disabled until the workspace is back. |
| TERM-S08 | Not responding | No automatic judgement in Core-1. The user can close the tab; section 4 handles it. |
| TERM-S09 | Process in the terminal changed a file in the workspace | Nothing special in the panel. The editor's existing external-change behaviour applies (UX-19 "Workspace interoperability"). |

Status is never by colour alone: the tab also has an accessible value ("running", "exited", "exited with error").

## 4. Closing a session or the window with a process running

- TERM-C01. Closing a tab whose shell has only the idle prompt (no foreground process other than the shell) closes at once, no question.
- TERM-C02. If a foreground process other than the shell is running (the app can see this with the PTY foreground group, as in the SPK-TERM note), show a sheet on the window: "Close this terminal?" / "The process `vim` is still running. Closing the terminal will stop it." Buttons: **Close Terminal** (destructive style, not default) and **Cancel** (default, Return). 
- TERM-C03. Quitting the app or closing the window with running sessions: the exact lifecycle and confirmation are FR-TERM-011 and TSEC-008 and are **later**. For Core-1 the rule is the safe one: use the same sheet as C02 once per quit, listing the number of running terminals, with Cancel as default. Sessions end by sending hang-up to the process group (as in the PTY note). Nila flags this as the minimum; Kaviya decides if it needs a task.

## 5. Keyboard and focus (the important part)

- TERM-K01. When the terminal has focus, **every key goes to the shell**, including Ctrl+C, Ctrl+D, Ctrl+Z, Ctrl+L, Ctrl+A/E, Esc, Tab, arrows, and function keys. Menu shortcuts that use Cmd still work (Cmd+C copy, Cmd+V paste, Cmd+K, Cmd+W, Cmd+Q, Cmd+, and so on). No Ctrl+letter shortcut of the app is active while the terminal has focus, except Ctrl+` and Ctrl+Tab from section 2.
- TERM-K02. **Option as Meta:** Option works as the system types it (for Tamil and accents) by default. A later setting may change it. Esc-prefix is not sent unless the user sets it.
- TERM-K03. **Cmd+C** copies the selection. With no selection it does nothing (it never sends Ctrl+C). **Ctrl+C** with a selection still sends the interrupt to the shell. **Cmd+V** pastes. Bracketed paste is used when the program asks for it. Pasting text with a newline into a plain shell prompt is sent as is; no warning in Core-1 (later: multi-line paste warning).
- TERM-K04. **Cmd+A** selects all visible and scrollback text. Mouse selection, double-click for a word, triple-click for a line, Option-drag for a rectangle (if the emulator gives it). When the running program asks for mouse input, mouse goes to the program and holding **Option** keeps selecting text, as in other terminals.
- TERM-K05. **Tamil and other input sources (IME):** composition text appears at the cursor with the marked-text underline and commits as one input to the shell. Nothing is sent to the PTY until the text is committed. This must be checked with a real Tamil input source on a Mac.
- TERM-K06. **Moving focus out:** **F6** and **Shift+F6** move between regions (UXC-SHELL-01 region loop: sidebar, editor, terminal). **Cmd+Option+Left/Right is not used.** Esc does **not** leave the terminal (programs need it). The shortcut Ctrl+` while focus is in the terminal hides the panel and returns focus to the editor; while the panel is open but focus is elsewhere it moves focus into the terminal.
- TERM-K07. Opening the panel with the shortcut puts focus in the terminal. Opening it with the mouse also does. Closing it returns focus to where it was before (the editor selection is unchanged).
- TERM-K08. Scroll: trackpad and wheel scroll the scrollback. Typing or new output jumps to the bottom only if the user was already at the bottom. A "Jump to Bottom" small button appears when scrolled up and new output arrives. Shift+PageUp / Shift+PageDown scroll by a page when the program is not using the alternate screen.

## 6. Full-screen programs and resize

- TERM-R01. While a program uses the alternate screen (vim, less, htop, a TUI assistant), the screen is exactly the program's. The app draws nothing over it. The scrollback is not changed.
- TERM-R02. The PTY gets the new size on every change of the panel or window size. While the user drags the divider, the size is sent at most every 50 ms, and always once more at the end. The last size always wins (the PTY note: 100 resizes, last one correct). A small label "80 × 24" shows near the divider only while dragging and goes away 1 s after (decoration; VoiceOver does not announce it).
- TERM-R03. Size is whole cells. The leftover pixels are background, not a gap in a different colour.
- TERM-R04. Closing and reopening the panel does not resize the PTY unless the height changed.

## 7. Terminal is not the AI assistant (AC-TERM-017, FR-TERM-007)

- TERM-AI01. The panel header always says "Terminal" with shell and folder (TERM-L05). The AI assistant panel (later) says "Assistant". They never share an input field or a transcript.
- TERM-AI02. A different look on purpose: the terminal uses a monospaced font and a plain dark or light terminal background that follows system appearance; the assistant uses the normal document look and bubbles. No shared icon. Terminal icon: `terminal` SF Symbol. Assistant icon: not decided here.
- TERM-AI03. Nothing the user types in the terminal is sent anywhere by the app. There is no "Ask AI about this" in the terminal context menu in Core-1. If it comes later, it is an explicit, visible action that names what will be sent.
- TERM-AI04. External AI tools run by the user inside the terminal (for example Claude Code or OpenCode) are just programs there. The app does not add its own approvals or labels around them.

## 8. Appearance

- TERM-V01. Default font: the system monospaced font (SF Mono), 12 pt, follows Text Bigger/Smaller/Actual Size (the View menu items act on the focused area, so here they change only the terminal's size) (Cmd+= / Cmd+- / Cmd+0 when the terminal has focus). Ligatures off.
- TERM-V02. Colours follow Light and Dark. 16 ANSI colours must keep contrast of at least 4.5:1 on the background for the normal 8; the "bright black" colour must also reach 4.5:1 (many themes fail here). Use the system accent for selection. Cursor is a block, blinking only if Reduce Motion is off and the user setting (later) allows it; Core-1 default is not blinking.
- TERM-V03. Increase Contrast and Reduce Transparency: the panel background is opaque always.
- TERM-V04. No custom themes, profiles or ligature options in Core-1.

## 9. Accessibility

- TERM-X01. The terminal area is one element with role "text area / terminal", label "Terminal, zsh, running, in notes". VoiceOver can read the visible screen line by line with the standard text navigation (VO+arrows). If the emulator cannot offer text navigation, this is a **blocker to report to Arul and the owner** before the panel ships (see Q3). It is not hidden or waived.
- TERM-X02. New output is **not** read out automatically (it would be noisy). Exception: a polite announcement when a session ends: "Terminal zsh exited with code 1." The user can still read output by navigating.
- TERM-X03. Tabs are a tab group: each tab has name and status as the accessible value; `+` is labelled "New Terminal"; close buttons "Close Terminal zsh". Selected tab state is announced.
- TERM-X04. Everything here works with the keyboard: open (Ctrl+`), new, switch, close, scroll, copy, paste, clear, move focus out (F6).
- TERM-X05. Accessibility identifiers (for Iniya): `terminal.panel`, `terminal.tabs`, `terminal.tab.<n>`, `terminal.new`, `terminal.close`, `terminal.screen`, `terminal.identity`, `terminal.empty.new`.

## 10. What the emulator must give the UI (for SPK-TERM-02, including Ghostty)

The UI contract above needs these from the screen part. If an option cannot give one, the spike reports it as a gap with a workaround, not as passed.

1. Keyboard input incl. all Ctrl and Esc keys, and **marked text (IME) at the cursor** (TERM-K05).
2. Resize by cells with the PTY size set by our code (TERM-R02).
3. Alternate screen, colours, cursor modes, bracketed paste, mouse reporting with Option override.
4. Selection and copy; scrollback with a size limit; scroll to bottom.
5. A way to read screen text for VoiceOver (TERM-X01) and to announce focus.
6. Works with **our** PTY and exec helper (SPK-TERM-01). If it insists on its own PTY, the spike says what we lose (controlling-terminal fix, environment allow-list, foreground-process check for TERM-C02).
7. Light and Dark colour schemes and the 4.5:1 contrast rule, set by us.
8. A pinned, offline, reviewable build (supply chain is Yazhini's part, not a UX matter).

## 11. Questions (all answered A by the owner, 2026-12-20)

- **Q1 [ANSWERED A, TERM-UX-001]. Shortcut to show the terminal.** (A, recommended) Ctrl+` as in Xcode and VS Code. (B) Cmd+J. Cmd+J is "Jump to Selection" in the shell contract's Find menu, so B clashes.
- **Q2 [ANSWERED A, TERM-UX-002]. Quit with a running terminal in Core-1.** (A, recommended) Ask once with Cancel as default (C03). (B) End sessions without asking. B can lose a long job, so it is not recommended; the full policy is FR-TERM-011 later.
- **Q3 [ANSWERED A, TERM-UX-003]. If the chosen emulator cannot give VoiceOver text navigation (X01).** (A, recommended) Do not ship the panel until a workaround exists, and say so to the owner. (B) Ship with the gap listed as a known accessibility issue. B needs the owner, because A11Y requirements are P0.

## 12. Traceability

| Contract IDs | Supports |
|---|---|
| L01..L05, A01, A02, S01..S07 | AC-TERM-001 |
| K01..K08, R01 | AC-TERM-003 |
| R02..R04 | AC-TERM-004 |
| A02, A04, L04, C01..C03 | AC-TERM-005 |
| A06, A07 | AC-TERM-006 |
| L05, AI01..AI04 | AC-TERM-017, FR-TERM-007 |
| X01..X05, V02 | A11Y requirements (cited in the AC list by Iniya) |
