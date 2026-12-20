# SPK-SBX note: quarantine mark on files IYAL saves (M0-11i)

Owner: Aravind. IDs: M0-11i, TD-015, SPK-SBX-01, D-06, D-17 (PR 29 conditions C2 and C4). Status: spike result, no app change.
Probe: `Spikes/SPK-SBX/run-probe.sh`, `probe/main.swift`, built with the real `Apps/macOS/IYAL/WorkspaceFiles.swift` (IYAL `SafeSave`).
Runner: GitHub-hosted `macos-26`, macOS 26.7.3 (25G342), arm64, Swift 6.3.3, workflow `spk-sbx` (not required).
Evidence: run 49703874049 (head f7c5edf), job log and artifact `spk-sbx-log-49703874049-1`. The PR head run repeats it on the current base.

## Short answer

- **No safe setting stops the mark.** With the App Sandbox ON, every write by the app adds `com.apple.quarantine`, also to a file that had no mark before. `LSFileQuarantineEnabled = false` changes nothing. The `files.user-selected.executable` entitlement changes nothing here either.
- **The app cannot take the mark off.** `removexattr` and setting the flags to `0000` both fail with `EPERM` inside the sandbox.
- **Real user impact:** a shell script saved by IYAL can no longer be run directly from Terminal (`bad interpreter: Operation not permitted`). This includes Git hooks and build scripts in a repo. Markdown content and Git status are not changed.
- **D-17 allow-list item stays** (condition C4 is not triggered): the mark is still added while the sandbox is ON.

## What the probe measured (files made first by the runner shell, outside any sandbox)

| Case | Sandbox ON (IYAL entitlements) | + `LSFileQuarantineEnabled=false` | + `user-selected.executable` | Sandbox OFF |
|---|---|---|---|---|
| Save a file with no mark (C2, `xattrAdded`) | mark added `0086;…;probe;` | same | same | no mark |
| Save a file with a browser mark `0083;…;Safari;` | replaced by `0087;…;probe;` (origin lost) | same | same | kept `0083;…;Safari;` |
| New file (staged copy moved in) | mark added | same | same | no mark |
| In-place write, same inode (not a safe save) | mark added | same | same | no mark |
| App removes the mark (`removexattr`) | `EPERM` | `EPERM` | `EPERM` | nothing to remove |
| App sets flags to `0000` | `EPERM` | `EPERM` | `EPERM` | not needed |
| Saved `script.sh` run as `./script.sh` | rc 126, blocked | blocked | blocked | runs |
| Same script run as `/bin/sh script.sh` | runs | runs | runs | runs |
| Runner shell removes the mark, then `./script.sh` | runs | runs | runs | n/a |
| Control `control.sh`, never touched by the app | runs | runs | runs | runs |

Checks that the probe was really sandboxed: `APP_SANDBOX_CONTAINER_ID` was set and listing the home folder was denied; with the sandbox OFF both were the opposite.

## Finder and Gatekeeper (C2)

- `spctl --assess --type open` rejects every file the same way ("no usable signature"), also the untouched control files and all files in the sandbox-OFF run. So `spctl` shows no difference that comes from the mark. A Finder double-click cannot be tested on a headless runner. If we need it, it is a short check on the owner's Mac; I have not queued it, because the Terminal result above already shows the user impact.

## Limits of this spike

- CI cannot click the open panel, so the probe reached the folder through a spike-only `temporary-exception.files.absolute-path` entitlement instead of a user-selected bookmark. The mark comes from the process being sandboxed, so I expect the same result through the open panel, but that is not proven here. Apple DTS says `user-selected.executable` only helps for files saved through the save panel; the probe could not test that path.
- Not covered in this PR (rest of the M0-11i plan row): login shell, `~/.zshrc`, open panel. PR 29 already showed that `git` runs inside the sandbox.

## Side finding (follow-up for Karthik, not part of this spike)

- When the file was deleted outside the app and IYAL saves it again, the new file gets mode `600` (staged file is created with `0o600`, and no old file exists to copy the mode from). Other apps usually give `644`.

## Questions for the owner (not decided here; they change D-06 / sandbox and permission defaults)

**Answered 2026-12-19: option 2, turn the sandbox OFF for the direct-download build (SBX-OFF-001).** Follow-up task M1-35.

Q-SBX-1. With the sandbox ON, IYAL cannot stop the quarantine mark, and scripts it saves cannot be run directly from Terminal. What should we do?
1. **(Recommended) Keep the sandbox ON (XC-REAL-001).** Accept the mark for documents. Add a follow-up: Nila designs a clear notice when the user saves an executable file in IYAL, and the help text explains the fix (`xattr -d com.apple.quarantine <file>`, or run it with `sh <file>`). No entitlement change.
2. Turn the sandbox OFF for the direct-download build (D-06). No mark at all, scripts keep working, but we lose sandbox safety for every file on the Mac.
3. Keep the sandbox ON and add `com.apple.security.files.user-selected.executable`. It did not help in this test, App Review checks it closely, and it may only work through the save panel. Not recommended.
4. Keep the sandbox ON and move file writes into a separate helper process that is not sandboxed. No mark, but a big design change with its own security review.
