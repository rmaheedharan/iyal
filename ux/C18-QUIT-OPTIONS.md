# C18 quit options: stuck network save, and logout/restart/shutdown

Owner: Nila. Status: DRAFT for owner choice. Source: Vignesh REVIEW 2 notes 2 and 3 (`implementation/audit/M0-09-GATE-OD-001-REVIEW-VIGNESH.md`), Karthik `C18-ANSWERS.md` (R-4, lines 21-24). Related: N1-SAVE (Cancel is default in multi-file save sheet).

Common facts for both cases: a recovery copy of every dirty buffer exists in app-owned storage before any quit decision. "Quit" never deletes the user's file and never deletes the recovery copy. Numbers are starting values (`terminationDrainBudget` 5 s local, 15 s network, from Karthik); they are not product promises.

Rule used for defaults (same spirit as N1-SAVE): the default button is the choice that cannot lose or change data and cannot trap the user.

---

## CASE A. Network save hangs during quit (user is at the Mac)

### A1 (RECOMMENDED): One sheet, Keep Waiting is default, Quit Anyway appears after a second budget
1. User quits. Drain runs. If saves finish within the budget, the app quits with no UI.
2. After the budget, one sheet on the front window:
   - Title: "Saving is taking longer than expected"
   - Text: "IYAL is still saving "Notes.md" to "TeamServer". Your changes are also kept safely on this Mac."
   - Buttons: **Keep Waiting** (default, Return and Esc), Quit Anyway (hidden while a file replace is in progress and the second budget has not ended; after that it appears and the text changes to: "The server is not answering. If you quit now, IYAL keeps your changes and offers them again next time you open it.")
   - Multiple files: the text becomes "IYAL is still saving 2 documents." with a short list (max 5, then "and 3 more").
3. Timing: sheet at budget 1 (5 s local / 15 s network). Quit Anyway at budget 2 (another 15 s). Keep Waiting restarts one budget and the sheet stays; no limit on waiting, the user decides.
4. Data: Quit Anyway ends the app; the file on the server is either old or fully new (atomic replace) or untouched; the recovery copy stays and shows on next launch.
- HIG: sheets for decisions tied to a window; safe default; button names are verbs that say the result; no "OK/Yes/No". Hiding the risky button until it is needed avoids early panic quits.
- Accessibility: sheet is a standard alert role; VoiceOver reads title, text, then default button. When Quit Anyway appears, post an accessibility announcement "Quit Anyway is now available". Tab order: Keep Waiting, Quit Anyway. Space/Return on focused button. No countdown text (noisy for VoiceOver); progress is an indeterminate spinner with label "Saving". Reduced motion: no animation on the button appearing.

### A2: Cancel the quit and keep the app open
- After budget 1: quit is cancelled (`reply(false)`), a non-modal banner in the window: "Couldn't finish saving "Notes.md" to "TeamServer". Still trying." Buttons: Show Details, Quit Anyway (in the banner after budget 2).
- Default: none. Data: same as A1.
- HIG: no modal blocking; but the user pressed Quit and the app stays open, which can look broken, and Cmd-Q again repeats the drain.
- Accessibility: banner is announced; focus not stolen.

### A3: Quit after budget 2 without asking
- No sheet. After two budgets the app quits and the next launch shows "Restored 1 unsaved document".
- Data: same as A1. But the user did not consent while the save was unfinished. Not recommended: it breaks "no data loss without consent" in spirit, even though the recovery copy exists.

Comparison: A1 gives control and never traps; A2 never loses a choice but is unusual for Quit; A3 is quiet but has no consent.

---

## CASE B. Logout, restart or shutdown (nobody may be at the Mac)

### B1 (RECOMMENDED): No sheet. Save what can be saved, keep recovery copies, then allow the logout
1. App detects power off/logout (`NSWorkspace.willPowerOffNotification`; Aravind/Karthik to verify the signal covers logout, restart and shutdown on macos-26).
2. Drain runs with a short hard cap (suggest 5 s total, local and network). No UI is shown.
3. At the cap, or when all saves land, reply `true`. Unsaved saves are not retried.
4. Next launch, a sheet or window banner: "IYAL kept your changes from before the restart. 2 documents have changes that were not saved to their files." Buttons: **Review Changes** (default), Later. Review opens a compare view; Discard is available only inside review, per document.
- Data: nothing is lost; no file is overwritten without the user seeing it. If a save was half done, file is old or new, recovery copy decides on next launch (see guarantees).
- HIG: system shutdown must not be blocked by a hidden modal; apps may not hold the logout for user input when unattended. Consent happens at the next launch, before recovery content replaces anything.
- Accessibility: next-launch notice is a standard alert; first focus on the title, then Review Changes. Keyboard: Return = Review Changes, Esc = Later (nothing is discarded by Esc).

### B2: Ask only if someone is there, with a timeout
- Short sheet "Save changes before logging out?" with 20 s auto-continue into B1 behaviour. Default: Save. Buttons: Save, Don't Save, Cancel Logout.
- Problem: a sheet that decides after a timer is surprising, can still delay logout 20 s, and a screen-locked Mac cannot show it. Cancel Logout stops restart for updates.
- Only choose B2 if the owner wants to give the user a chance to cancel.

### B3: Block the logout until the user answers (current design)
- Standard sheet; if nobody answers, the logout or restart is cancelled; the Mac may show "IYAL is preventing logout". Not recommended; this is Vignesh's note 3.

---

## What Karthik's design must guarantee for A1 and B1
1. A recovery copy of every dirty buffer is written and flushed to disk (F_FULLFSYNC where available) before the drain starts, before any save is attempted, and again when the buffer changes after that. Pick one point (Vignesh note 4) and give it its own budget. This is stated as a hard precondition: no code path replies `true` or shows Quit Anyway unless the copy is durable.
2. If the recovery copy cannot be written (disk full, permission), the app never auto-quits: A1 keeps Keep Waiting as the only button with a clear error ("Your changes could not be kept safely. Please save them to another location."); B1 replies `false` (logout may be cancelled) and logs why. This is the only allowed logout cancel.
3. Recovery copies live in OS app-owned storage, not in the workspace or on the stalled volume. They are removed only after a save is confirmed (read-back check or replace success) and never on quit.
4. Each copy stores a base fingerprint of the file as last read/saved. On next launch: file equals base: offer to apply; file equals recovery content: delete the copy silently; file changed otherwise: show the compare view and never overwrite.
5. A stalled replace must not block other work: one queue per volume (note 1), so the drain can still write recovery copies and save local files while the network file hangs. The "never reply true during replace" rule is replaced by: reply `true` during a replace only after Keep Waiting is declined (A1) or in B1 at the cap, because the recovery copy is durable.
6. Leftover temp files from an interrupted replace are named, found and offered for clean-up or ignored on next launch; they never appear as user documents. (Temp location must not add app-managed files inside the workspace permanently.)
7. The drain and the sheet are separate: the sheet is shown by the MainActor; the drain never waits on it (R-4). B1 never creates UI before reply.
8. Untitled and never-saved documents have recovery copies too.
9. Tests on macos-26 (C18 item 12): stalled SMB mount during replace, coordinated write held by another process, logout notification path, recovery copy write failure.

## Question for the owner (short form)
- A (user at the Mac, network save stuck): A1 Keep Waiting default, Quit Anyway after a second wait / A2 cancel the quit and show a banner / A3 quit without asking. Recommended A1.
- B (logout, restart, shutdown): B1 no question, keep changes safe, ask on next launch / B2 short sheet with timer / B3 block until answered. Recommended B1.
