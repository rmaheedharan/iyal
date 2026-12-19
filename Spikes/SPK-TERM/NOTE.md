# SPK-TERM note: real PTY backend and TUI fixture (M0-11f, TD-010)

Owner: Karthik. IDs: M0-11f, TD-010, SPK-TERM-01, FX-TERM-TUI (spike version); facts for TD-015 and D-06.
ACs touched: AC-TERM-001, 003, 004, 005, 011, 012, 014, 015. Time box: 1 day. Status: spike result, no app change.
Code: `fixture/fx-term-tui.c`, `fixture/pty-exec-helper.c`, `probe/main.swift`, `run-probe.sh`; workflow `spk-term` (not required).
Runner: GitHub-hosted `macos-26`, macOS 26.7.3, arm64. Evidence: job logs of the `spk-term` runs listed at the end.

## Short answer

1. **A real PTY works well with the sandbox OFF** (hardened runtime, ad-hoc signed): every functional check passes
   (run 50526017780), with one design change: macOS needs a tiny exec helper for the controlling terminal (point 2).
2. **`posix_spawn` + `POSIX_SPAWN_SETSID` alone is not enough on macOS.** The child is a session leader but has no
   controlling terminal (`TPGID -1`), both when the slave is passed by `dup2` and when it is opened in the child.
   Without it there is no Ctrl-C, no SIGWINCH on resize, no job control, no SIGHUP when the terminal closes.
   Fix (the M0-04 fallback): `posix_spawn` starts `pty-exec-helper`, a 30-line C program that calls
   `ioctl(TIOCSCTTY)`, `tcsetpgrp`, then `execv` of the real shell. It runs in its own process, so there is no
   fork-in-a-threaded-Swift-process risk. Linux makes the opened slave the controlling terminal by itself; macOS does not.
3. **With the sandbox ON (IYAL's real entitlements, XC-REAL-001) a real terminal is not possible.**
   `TIOCSCTTY` fails with `EPERM`, so no controlling terminal, so no Ctrl-C, resize signal or job control.
   Without the helper the sandboxed child also cannot switch the tty to raw mode (flood bytes came back changed by
   output processing, input checksum failed), `git` fails (`xcrun: error: cannot be used within an App Sandbox`),
   `HOME` points to the app container and the user's `~/.bash_profile` / `~/.zprofile` is not read.
   This is an owner decision (TD-015 / D-06, sandbox default), see the question at the end.
4. **I/O design holds:** non-blocking master + `DispatchSourceRead` + 1 MiB bounded buffer that suspends the source
   when full. 256 MiB and 64 MiB floods arrive byte-exact; during a 2 s consumer pause the reader is suspended and the
   child is blocked in `write` (alive), buffer never above 1 MiB. Throughput 33–46 MiB/s on the runner
   (Linux container: about 127 MiB/s). Below the 100 MiB/s proposal in M0-04, but far above what a screen can show;
   the emulator, not the PTY, will be the bottleneck. Measure again on a real Mac.

## What the probe measured (sandbox OFF, through the helper unless the row says otherwise)

| Check | Result |
|---|---|
| Controlling terminal, `dup2` slave / open slave in child (no helper) | no (`TPGID -1`), recorded as a fact |
| Controlling terminal through the helper | yes, `PID = SID = PGID = TPGID` |
| Fds reaching the child (`POSIX_SPAWN_CLOEXEC_DEFAULT`, a non-CLOEXEC fd open in the parent) | only 0, 1, 2 |
| Child environment from an allow-list; canary set in the app process | canary absent; negative control (inherit env) shows it |
| Signal state in the child (parent ignores SIGPIPE) | SIGPIPE default, mask empty (`SETSIGDEF` + `SETSIGMASK`) |
| Working directory with spaces, Tamil, `é` (`posix_spawn_file_actions_addchdir_np`) | correct |
| Missing executable / not executable, raw `posix_spawn` | `ENOENT` / `EACCES` |
| Missing executable through the helper | exit 127 with a message, so the app checks the path before spawning |
| 100 resizes back to back (`TIOCSWINSZ`) | child saw 101 SIGWINCH reports; last `SIZE` equals the last size set |
| Ctrl-C, Ctrl-\ from the line discipline | child ends by SIGINT, SIGQUIT |
| Raw input bytes (Unicode, escape keys, 5,000 bytes) | checksum equal |
| Login shell (user shell from `getpwuid`, here bash, `-bash -i`) | command runs, exit works, login file read |
| zsh job control: Ctrl-Z, `jobs`, foreground detection by `tcgetpgrp`, cwd by `proc_pidinfo` | suspended and back; foreground is `sleep`; cwd `/private/tmp` |
| SIGHUP to the process group (child + 3 grandchildren) | all gone |
| Close the master (as when the app quits or crashes) | child gets SIGHUP; all gone |
| 1,000 spawn/exit cycles | 0 failures, 0 unreaped children, fd count equal before/after, 3.1–6.8 s |
| 20 sessions at once | 20/20 got only their own input |

Small facts for the engine: macOS loses a window size set on the master before the slave is opened, so set it on
the slave too. Interactive zsh drops typed-ahead input while its line editor starts; the UI must not send input
before the first prompt draws (or must queue it).

## TUI fixture and emulator direction (SPK-TERM-02, not done in this time box)

- `fx-term-tui` covers the fixture modes the PTY checks need now: report, size + SIGWINCH, an alternate-screen TUI
  that redraws on resize and shows each key as hex, input checksum, flood, wait-signal, grandchildren, in-place file
  edit (the external writer for AC-TERM-013 / SPK-TERM-03). It builds with plain `cc` on Mac and Linux.
- Local check of the golden-grid idea with `tmux capture-pane` as the reference (Linux): the frame redraws correctly
  at 12x60 and after a resize to 8x40, and the Up key shows as `1b5b41`. It already shows the hard part: the Tamil
  cluster `இயல்` and the CJK cell move the right border, so cell width for Tamil and wide characters must be an
  explicit, tested rule in the emulator choice.
- Direction: keep emulator state engine-side and headless (D6); replay recorded byte streams from this fixture into
  the candidate core and compare grids. The candidate comparison (SwiftTerm core vs xterm.js) needs a dependency
  approval first, so it is the next spike, not this one.

## Not covered (rest of the M0-04 plan for TD-010)

Emulator conformance and throughput (SPK-TERM-02), terminal as external writer timings (SPK-TERM-03), vim/less/top,
`fish`, TCC prompts (Mac-only), the graceful SIGTERM/SIGKILL ladder timings, memory under flood.

## Not built on purpose

No agent-to-app (MCP) channel. The session API shape here (spawn with explicit argv/env/cwd, foreground process
detection) leaves room for it later if the owner decides.

## Question for the owner (TD-015 / D-06; sandbox and permission defaults)

Q-TERM-1. With the App Sandbox ON, the built-in terminal cannot be a real terminal (no Ctrl-C, resize, job control,
`git`, your shell settings). What should we do?
1. **(Recommended) Keep the app sandboxed and run terminal sessions in a small separate helper that is not sandboxed**
   (an XPC service or login-item helper that owns the PTYs and talks to the app). The editor and file access stay
   sandboxed; only the terminal, which the user drives directly, runs with the user's normal rights. Needs its own
   design and security review (Yazhini) before M6 code.
2. Turn the sandbox OFF for the direct-download build (D-06). Simplest; the whole app loses sandbox protection.
3. Keep the sandbox ON and ship a limited terminal (no signals, no job control, no `git`). Breaks the product
   invariant "the terminal is a real PTY", so not recommended.

## Evidence (spk-term workflow runs)

- 50511219459 (head ed605a4): first full macOS run; no controlling terminal with plain `posix_spawn` in both styles;
  sandbox ON without helper: raw mode, flood and input checksum fail, `git` blocked, `HOME` in the container.
- 50524424849 (head 5b244e8): with the helper; sandbox OFF all checks pass except the zsh job-control check (the
  probe typed before zsh was ready); sandbox ON: helper `TIOCSCTTY failed: Operation not permitted`.
- 50526017780 (head 3e2e1ac): sandbox OFF `fail=0` on every check (job passes); sandbox ON unchanged (`fail=21`, all
  from the `TIOCSCTTY` `EPERM`).
