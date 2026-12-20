# SPK-TERM-02 note: Ghostty (libghostty-vt) as the terminal screen

Owner: Aravind. IDs: SPK-TERM-02, TD-010 (emulator part), UXC-TERM-01 section 10, FR-TERM-004; facts for AC-TERM-001,
003, 004, 005 (no AC changed). Time box: 1 day. Status: spike result. **No dependency is added to the app.**
Code: `probe/ghostty-probe.c`, `swift-import-check/main.swift`, `run-probe.sh`; workflow `spk-ghostty` (not required).
Runner: GitHub-hosted `macos-26`, macOS 26.7.3, arm64, Xcode 26.6. Evidence: run 50578690220 (head e568f55), `OVERALL PASS`.
Final head 9a959ad also passed: run 50581107920 (31/31 for both builds, `SWIFT-IMPORT PASS`); later heads changed only
this note, decision records and one probe timing fix.

## Short answer

1. **Yes, Ghostty can be our terminal core: use `libghostty-vt`, not the full Ghostty view.** On our own PTY
   (SPK-TERM-01 helper and fixture) it passed all 31 checks, with both the source build and the prebuilt build.
2. **Licence: MIT** (`LICENSE` at tag `vt-1.1.0`: "Copyright (c) 2024 Mitchell Hashimoto, Ghostty contributors").
3. **Stable API:** libghostty-vt has its own releases (`vt-1.0.0` … `vt-1.1.0`, 2026-12-10). Its docs promise a stable C
   ABI for all 1.x (`dist/doxygen/pages/stability.md`: minor releases only add; nothing removed or re-typed).
4. **The full Ghostty view (`ghostty.h`) is not usable for us.** Its header says it is "Ghostty's internal embedder API
   … tailored to the needs of the macOS app and not designed for external use". It also starts its own shell from a
   command string (`ghostty_surface_config_s.command`, `env_vars`), so we would lose our exec helper, environment
   allow-list and foreground-process check (UXC-TERM-01 §10.6).
5. **What libghostty-vt does not give:** a view. We write the AppKit view: drawing (Core Text, from the render state),
   IME marked text (`NSTextInputClient`), the VoiceOver element, mouse selection gestures. Ghostty's own macOS app
   (MIT, `macos/Sources/Ghostty/Surface View/SurfaceView_AppKit.swift`) shows working code for IME and VoiceOver.

## What the probe measured (same results for the source build and the prebuilt build)

| Check (UXC-TERM-01 §10) | Result |
|---|---|
| Runs on **our** PTY (§10.6) | yes: libghostty-vt only takes bytes (`vt_write`) and gives bytes (`write_pty` callback, key encoder). It never opens a PTY or starts a process. |
| Full-screen program (fx-term-tui) at 24x80 | frame correct, alternate screen on, bracketed paste (2004) tracked |
| `less` with 300 lines | opens on alternate screen, Space pages, `q` returns to primary |
| Keys (§10.1) through the key encoder synced to terminal modes | Up `1b5b41`, Esc `1b`, Ctrl-C `03`, F1 `1b4f50`, Tab `09`, Enter `0d`, committed Tamil text `e0ae87`; the program saw each one |
| Resize (§10.2): our `TIOCSWINSZ` + `ghostty_terminal_resize` | 30x100 redraw correct; 100 resizes back to back then 20x60: grid and frame correct |
| zsh: Tamil typed in comes back on screen | yes (`echo "OUT:இயல்:END"`) |
| Query replies (cursor position report) through our callback | yes |
| Screen text for VoiceOver (§10.5) | plain text via the formatter, from C and from Swift (`IYAL இயல் 中`) |
| Render state for a native renderer | 20 rows, 1,200 cells, update 0.09–0.12 ms |
| 64 MiB flood, PTY + emulator | 47–54 MiB/s end to end (PTY bound, as in SPK-TERM-01); emulator alone 477–603 MiB/s; scrollback byte limit set |
| Emulator alone, coloured `ls`-style text with Tamil | 319–347 MiB/s |
| Swift import | `import GhosttyVt` with `swiftc` and the XCFramework module map works |

**Tamil cell widths** (mode 2027, grapheme clustering, ON): இயல் = 3 cells, கி = 2, க்ஷ = 2, ஸ்ரீ = 2, 中 = 2, ❤️ = 2.
The terminal state always matched the library's own width function (`ghostty_unicode_grapheme_width`), so an IME
preedit overlay can measure the same way. Open item for the view work: check on a Mac that Core Text draws each Tamil
cluster inside these cells and that zsh's line editor counts the same widths (if they differ, the cursor moves wrongly
while editing Tamil in the shell; this affects every emulator, not only Ghostty).

## Binary trust and build

- Releases come only from `release.files.ghostty.org`. Each file has a minisign signature; the key is in
  `PACKAGING-LIBGHOSTTY.md` and is the same key that signs Ghostty releases. The job checks the signature of
  `SHA256SUMS` and of each file, then the checksums, then our own SHA-256 pins (all `PIN-OK`).
- **Source build:** signed source + signed dependency tarball (5 Zig packages), signed Zig 0.17.1, offline
  (`--system`, empty Zig cache). Takes 351–457 s on the runner. Universal `.a` 27.5 MB (has debug info).
- **Prebuilt XCFramework:** 16.6 MB zip; its macOS `.a` is about the same size as our source build (not byte-identical).
- **Size in the app:** the probe binary grows from 17 KB to 2.8 MB (one architecture, static link, needs `-lc++`).
- The gate already treats a SwiftPM `binaryTarget` as a risky change that needs owner approval (S-XC-001); this
  spike does not add one.

## Fallbacks (short)

| Option | Licence | For | Against |
|---|---|---|---|
| **libghostty-vt + our AppKit view** (recommended) | MIT | proven core, fast, stable ABI, signed releases, fits our PTY and the D6 "headless engine state" design | we write the view (drawing, IME, VoiceOver): the main work of CORE-T2; needs Zig in CI or a signed prebuilt binary |
| SwiftTerm v1.99.6 | MIT | pure Swift package, no binary; has a ready `NSView` with IME and accessibility; can be fed bytes from our PTY | smaller project, slower parser; its view is less "ours" for HIG fixes |
| xterm.js in WKWebView | MIT | very mature | web view, not native; more security review (Yazhini) |
| Our own emulator | — | full control | weeks of work; years of edge cases |

## Recommendation

Use **libghostty-vt 1.1.0** as the terminal core for CORE-T2, with **our own native AppKit view** on top and our PTY
from SPK-TERM-01 below. If the view work slips past the Core-1 date, SwiftTerm is the fallback (it gives a view at once).

Owner answers (2026-12-20, option cards in the project thread), recorded as TERM-CORE-001 and TERM-BIN-001 in
`spec/decisions.toml` and `project/DECISION_LOG.md` (they count once on main):

- **Q-TERM-1. Approve libghostty-vt (MIT) as a dependency?** Answer: (A) yes, version 1.1.0, pinned.
- **Q-TERM-2. How do we get the binary?** Answer: (A) signed prebuilt XCFramework, checked by minisign and our
  SHA-256 pin in CI. The source build stays in this spike workflow only, as a check.

## Not covered

On-screen drawing quality, IME marked text and VoiceOver in a real view (they need the view, which is CORE-T2 work;
check them there and with Iniya), mouse reporting, Light/Dark colours and contrast (set through
`GHOSTTY_TERMINAL_OPT_COLOR_*` by us), memory under long sessions, behaviour on a real Mac (not only the runner).
