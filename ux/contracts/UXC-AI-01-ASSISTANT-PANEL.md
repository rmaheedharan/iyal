# UXC-AI-01: Assistant Panel and Change Review (local model first)

**Author:** Nila (UX). **Date:** 2026-12-30. **Status:** DRAFT for Aravind (UI, task AI-2), Karthik (engine glue), Iniya (tests), Yazhini (privacy look).
**Refines:** `ux/screens/UX-09-AI-ASSISTANT.md` and `ux/screens/UX-10-AI-CHANGE-REVIEW.md`. **Does not** add, remove or change any requirement or acceptance criterion. AC IDs are for tracing only.
**Traces:** FR-AI-001..006, AC-AI-003..011, AC-SEC-004. Owner decision AI-LOCAL-FIRST-001 (first AI release is a local model, no key, no silent fallback to a remote provider).
**Engine facts used (read from main and PR 203, not guessed):** `ContextScope` (selection, block, document, project), `LocalAvailability` (ready, unavailable with reason, unknown), `LocalFallback` default `stop`, `EditProposal` (summary, numbered hunks, each with line, old text, new text), `apply(accepting:)` is one undo unit, a stale proposal is refused, `ProposalError` cases, a stopped request returns no part of the answer.
**Not in this note (later):** remote providers and their settings, API keys, agent tools and skills (FR-AI-007..009), "Ask" answers with no edits (see Q-engine below), saved conversations, Project scope sending.
**Facts not checked:** HIG points and shortcut conflicts are from working knowledge and must be checked on a Mac (marked P = proposal).

## 1. Where it lives

- AI-L01. The assistant is a **right-side panel** (inspector style) inside the workspace window. The terminal is the bottom panel (UXC-TERM-01); they can be open together.
- AI-L02. Default width 320 pt, minimum 260 pt, maximum half of the window. The divider is the system split view divider. Width is remembered per window in app-owned storage, never in the workspace.
- AI-L03. The panel header says **Assistant** (never "AI" alone, never "Terminal"). Under it, one identity line in secondary text, always visible: **On this Mac · local model** (`ai.provider`). If no model is ready it says **No local model** (see 5). The word "local" and "On this Mac" are always there. This is the AC-AI-003 and AC-AI-006 label. The model name follows after a dot when the engine gives one: `On this Mac · local model · <name>`.
- AI-L04. The editor keeps its state, scroll and selection when the panel opens, closes or is resized.
- AI-L05. Icon: SF Symbol `text.bubble` (P; not `sparkles`, to avoid looking like a system feature, and not `terminal`). Not shared with any other panel.
- AI-L06. Order of the panel from top to bottom: header and identity line, **context row** (scope picker and size), conversation area, prompt field and Send. Nothing else. No toolbar inside the panel.

## 2. Open, close, focus

| ID | Action | Behaviour |
|---|---|---|
| AI-A01 | View > Show Assistant / Hide Assistant, **Opt+Cmd+A** (P) | Shows or hides the panel. The title always says what the shortcut will do. If the panel is open but focus is elsewhere the item reads **Focus Assistant** and moves focus to the prompt field. |
| AI-A02 | Opening with menu, shortcut or toolbar button | Focus goes to the prompt field. Closing returns focus to where it was (the editor selection is unchanged). |
| AI-A03 | Hide Assistant | Hides only. A request that is running keeps running and its answer waits in the panel. If the panel is hidden and an answer or a proposal is waiting, the toolbar button shows a small dot and its accessible value says "1 proposal waiting". No sound, no banner, no focus change. |
| AI-A04 | F6 / Shift+F6 region loop | Appended after the content area: Sidebar, Content, **Assistant**, Terminal (only the open ones). The panel is never a keyboard trap: Tab, Shift+Tab, F6 and Hide Assistant all leave it. Esc in the prompt field does nothing (it never hides the panel). |
| AI-A05 | AI menu | The **AI** menu exists only from the day the panel ships (UXC-SHELL-01-M00). Items: Show/Hide Assistant, New Conversation (Cmd+Opt+N, P), Stop (Cmd+.), Review Changes... (enabled only when a proposal waits). |
| AI-A06 | No workspace open | Panel is not available; the menu items are disabled, not hidden. |

## 3. Prompt, scope and what is sent

- AI-P01. **Prompt field:** multi-line, grows up to 6 lines then scrolls. Placeholder: "Ask for a change to your text". Label for VoiceOver: "Prompt".
- AI-P02. **Send: Cmd+Return** or the Send button. **Return inserts a new line.** Reason: Tamil and other input sources use Return to commit composed text, so a plain Return must never send. No text is taken from the field until composition is committed (AI-T01).
- AI-P03. **Scope picker** (`ai.scope`), a pop-up button with exactly the engine's scopes, in this order: **Selection**, **Block**, **Document**, **Project**. Default when the panel opens: Selection if the editor has a non-empty selection, otherwise Document. The choice is per window and stays until changed. It does not silently widen: if the user selects Selection and then clears the selection, the picker stays on Selection, and Send is disabled with the hint "Nothing is selected." (no jump to Document).
  - **Project is shown but disabled** with the note "Not available yet" in the first release (sending the whole project needs an explicit approved scope, UX-09 trust model). It is not hidden, so the user sees it exists.
  - "Current diagram" from UX-09: a diagram block is a Block. A separate diagram scope is later.
- AI-P04. **What will be sent, always visible** (`ai.context`), one line under the picker, updated live: `Sends: the selection · 1.2 KB · to the model on this Mac`. The size is in **bytes or KB, not characters** (Tamil takes 3 bytes per letter, so a character count would mislead). Rounded up, so the user never sees less than is sent (same rule as `Disclosure.message`). Nothing else is added to the request that the user cannot see here: no file names, no other documents, no terminal text, no history of other windows. The previous turns of this conversation are part of what is sent; the line then reads `Sends: the selection · 1.2 KB · and this conversation`.
- AI-P05. **Nothing remote.** The first release has no remote provider to pick, no key field and no fallback. A request goes to the local model only. If it cannot run, nothing is sent anywhere (section 5). The panel never shows a "Send to cloud" button. The disclosure sheet for a remote send (FR-AI-005, AC-AI-006) is **not** part of this release. When it is added it must use `Disclosure.message` and name provider, scope and size, with **Don't Send** as the default button.
- AI-P06. **Size limits:** if the chosen scope is larger than the engine allows, Send is disabled and the hint says: "This is too large to send (5.6 MB, limit 5 MB). Choose Selection or Block." The limit and size come from the engine, not from this note.
- AI-P07. **One request at a time** per window. While busy, the prompt field stays editable but Send is disabled (see 6).
- AI-P08. **Conversation area** (`ai.conversation`): the user's prompts and the assistant's replies in order, in the normal document look (system font, 13 pt, follows Make Text Bigger/Smaller when the panel has focus), selectable and copyable. The text is **plain text**. It is never rendered as Markdown, never shows remote images, and links in it are not clickable (model output is untrusted, AC-AI-013). Control and invisible characters are removed before showing (`DisplayText.safe`).
- AI-P09. **New Conversation** clears the area, any waiting proposal (after the confirm in 4.9 if one is waiting) and the stored turns. The conversation is **saved on this Mac** (AI-CHAT-SAVE-001, Q-keep answered): in OS application storage, never inside a workspace or repository, so it comes back when the window is opened again. New Conversation also deletes the saved turns. See AI-P11.
- AI-P11. **Saved history: privacy rules** (AI-CHAT-SAVE-001). (a) A **Clear AI History** control (in the panel menu and in settings) deletes every saved conversation after one confirm; it is reachable by keyboard and VoiceOver. (b) No secret is saved: no API key, token or credential; the stored turns hold only the user's prompts and the assistant's plain-text replies, with the scope label. (c) Stored in OS application storage only, never in the workspace; no app file and no `.gitignore` rule appears in the user's folder. (d) Nothing leaves the Mac because of saving; the file is local. (e) The panel shows a short line that history is kept on this Mac. Storage format, location, size cap and file protection are for Karthik and Yazhini to propose; no code here.
- AI-P10. The panel is **not** the terminal (AC-TERM-017). Different name, icon, field, transcript and look. Terminal text is never read as context. The assistant never runs a command. The terminal contract rules TERM-AI01..04 stand.

## 4. Answer, proposal and review

An answer from the model is read into typed edit proposals by the engine (`EditProposal.parse`). The UI never edits the document from model text directly.

- AI-R01. **A valid proposal** shows in the conversation as one card (`ai.proposal`): the model's summary (max 500 bytes, plain text), then "**3 changes** in this document", then a **Review Changes...** button and a **Reject** button. The document is **not changed**. The card says so: "Nothing has changed yet."
- AI-R02. **Review sheet** (`ai.review`), opened by Review Changes... or the menu item. A sheet on the window (not a new window). Because it is a sheet, the editor cannot be typed in while it is open, so the proposal cannot go out of date during review. Contents, top to bottom:
  1. Title "Review Changes", the summary, and "n of m changes selected".
  2. A list, one row per change in document order (`ai.review.row.<n>`). Each row: a checkbox (checked by default), "Line 12", a kind label (**Replace**, **Insert after**, **Insert before**, **Delete**), then the old text and the new text.
  3. Old text is shown with the label "Removed" and a strikethrough, new text with the label "Added" and an underline. **Meaning is never by colour alone.** Long text is cut in the middle with "Show All" on the row. Whitespace-only changes show visible markers.
  4. Highlights break only at **whole characters** (grapheme clusters), never inside a Tamil letter with its vowel sign or a joiner.
  5. Buttons: **Apply n Changes** (default, Return; the title shows the number selected; disabled with zero selected), **Select All / Select None** (one toggle), **Review Later** (Esc, closes the sheet, keeps the proposal waiting), and **Reject All** (not default).
- AI-R03. **Per-change selection:** the user can apply any subset (AC-AI-009). Changes are independent by construction (the engine refuses overlaps). A row never depends on another row, so no row is ever disabled because of another.
- AI-R04. **Apply** (AC-AI-007, AC-AI-010): the selected changes go to the editor as **one undo step**. The sheet closes. The card now says "**Applied 2 of 3 changes.** [Undo]" and the editor selection moves to the first applied change (scroll into view, VoiceOver announces "2 changes applied"). Unselected changes are dropped; the card says so ("1 change was not applied").
- AI-R05. **Undo:** Edit > **Undo AI Changes** (Cmd+Z, the title changes from "Undo" while this is the top undo step) takes back all applied changes at once and restores the exact bytes, including a byte order mark and the line endings (engine promise). Redo works. The card's **Undo** button does the same and only shows while that step is still the top of the undo stack; after the user types, the button is removed and the card says "Applied 2 changes." with no button (Cmd+Z then undoes the typing first, as everywhere).
- AI-R06. **Reject** (AC-AI-008): leaves the document exactly as it is. The card becomes "Rejected. Nothing was changed." There is no confirm question. Reject All in the sheet does the same.
- AI-R07. **Ask for a revision:** UX-10 lists it. The user types a new prompt in the same conversation; the previous proposal is marked "Replaced" when the next valid proposal arrives. No special button in this release.
- AI-R08. **Out of date:** if the document changed after the proposal was made (version or content differs) the card says "The text changed after this was made. Ask again." and Review Changes... and Apply are disabled. The proposal is never moved to the new text. (`staleProposal`, `documentChanged`.) Typing while a request is running also makes its answer out of date; the card appears already in this state.
- AI-R09. **New Conversation with a waiting proposal** asks once (sheet): "Discard the waiting changes?" Buttons **Discard** (destructive style) and **Cancel** (default).
- AI-R10. **Applied change is a normal edit.** Autosave and Save behave as for typing (UXC-AUTOSAVE-01). The panel never saves a file itself and never touches any file but the open document.
- AI-R11. **No file or folder operation from the assistant** in this release. The assistant cannot create, rename, delete or move files (AC-AI-012). If the model asks for that, it is refused as invalid output (section 5).

## 5. Error and unavailable states

Every failure leaves the document unchanged and says so in the same message. The wording is plain and has no document text in it. A failure is shown as a card with a red-free neutral look plus an icon and the words "Nothing was changed." (not colour alone). **The text never says "try the cloud".**

| ID | Cause (engine) | What the user sees | Button |
|---|---|---|---|
| AI-E01 | `LocalAvailability.unavailable(reason)` (no model, model not downloaded, system too old) | Identity line: **No local model**. Card: "The local model is not available: <reason, made safe>. Nothing was sent." Send is disabled. | **Check Again** |
| AI-E02 | `unknown` (not checked yet) | Identity line: "Checking local model..." Send disabled for up to 2 s, then E01 or ready. | none |
| AI-E03 | The local request fails or ends early | "The local model stopped with an error. Nothing was sent anywhere else. The document was not changed." | **Try Again** |
| AI-E04 | Fallback policy `.stop` (the only policy in this release) | Same as E03 or E01. There is **no** "Send to a remote provider instead" button. If a later setting offers a fallback (`.offer`), it must open the disclosure sheet of AI-P05 and never send without it. | none |
| AI-E05 | `outputTooLarge`, `notJSON`, `wrongShape`, `tooDeep`, `tooManyChanges`, `noChanges` | "The answer was not in a form IYAL can use, so it was not applied. Nothing was changed." | **Try Again** |
| AI-E06 | `notFound`, `ambiguous`, `overlap`, `emptyFind`, `badOperation`, `missingText`, `emptyText`, `unexpectedText`, `insideCharacter`, `limitExceeded`, `tooMuchWork` | "Some changes did not fit your text, so the whole answer was rejected. Nothing was changed." The whole answer is rejected, never a part (AC-AI-011). Detail "Change 2: the text to replace was not found" is under a **Show Details** disclosure, without document text. | **Try Again** |
| AI-E07 | `containsNul`, `controlCharacter` | "The answer had characters that are not safe to put in your text. It was rejected. Nothing was changed." | **Try Again** |
| AI-E08 | `documentTooLarge`, `documentNotText` | "This file is too large or is not plain text, so the assistant cannot work on it." Send is disabled for this document. | none |
| AI-E09 | `staleProposal`, `documentChanged` on Apply | As AI-R08. | **Ask Again** |
| AI-E10 | `ApplyError.editor(...)` (the edit would change how other blocks are read, or other editor refusal) | "This change could not be applied safely. Nothing was changed." | **Review Changes...** stays |
| AI-E11 | The text field has more than the engine prompt limit | Send is disabled, hint "The prompt is too long." with the size. | none |

- AI-E12. A validation failure is **never** drawn like a success. No green, no check mark. Success cards use "Applied", failure cards use "Nothing was changed".
- AI-E13. Errors are announced politely to VoiceOver once, with the first sentence. They do not steal focus.

## 6. Busy and stop

- AI-B01. **Starting:** Send turns into **Stop**; the prompt text moves into the conversation as the user's message; the field clears. A row "Asking the model on this Mac..." with a progress indicator (`ai.busy`) shows at once.
- AI-B02. After 10 s the row adds the elapsed time ("12 s"), updated every 5 s, not every second (VoiceOver is not flooded).
- AI-B03. **Stop** (button, **Cmd+.**) ends the request. The answer, even a partial one, is **thrown away** (engine: a stopped request returns no part of the answer). The row says "Stopped. Nothing was changed." The user's prompt stays in the conversation and can be sent again with "Send Again".
- AI-B04. No automatic timeout in this release. The user decides with Stop. (If Karthik adds a limit, it ends as E03.)
- AI-B05. **Partial text is not shown while streaming.** The answer arrives as one card when it is complete and valid (it is a set of typed edits; half of one is not meaningful and could mislead). Reduce Motion: the progress indicator is not animated, it shows "Working..." as text.
- AI-B06. **Closing the window or quitting during a request:** the request is stopped (no question), nothing is changed. If a proposal is only waiting, no question either: the proposal is lost with the window (only prompts and replies are saved, AI-P09, AI-P11).
- AI-B07. **Editing while busy** is allowed; the answer then arrives out of date (AI-R08).

## 7. Keyboard (all of it works without a mouse)

| Keys | Action | Where |
|---|---|---|
| Opt+Cmd+A (P) | Show, focus or hide the panel | anywhere |
| Cmd+Return | Send | prompt field |
| Return, Shift+Return | New line | prompt field |
| Cmd+. | Stop | while busy |
| Tab / Shift+Tab | Prompt, scope, Send, conversation, card buttons, back | panel |
| F6 / Shift+F6 | Next / previous region | window |
| Space | Toggle the focused checkbox | review sheet |
| Return | Apply n Changes | review sheet |
| Esc | Review Later (close the sheet only) | review sheet |
| Cmd+Z / Shift+Cmd+Z | Undo / Redo the applied AI changes as one step | editor focus |
| Cmd+Opt+N (P) | New Conversation | anywhere |
| Cmd+A, Cmd+C | Select all / copy in the conversation | conversation focus |

No Ctrl+letter shortcut is used (UXC-SHELL-01-M00). Menu items exist for every action above, so a shortcut that conflicts on a Mac can change without changing this contract.

## 8. Accessibility

- AI-X01. Regions: panel is a group "Assistant"; the conversation is a list; each message has a role label ("You", "Assistant") before the text.
- AI-X02. VoiceOver names: prompt "Prompt, text field"; scope "Scope, Selection" (value is the current choice); context line is read as one sentence; Send "Send" (disabled state announced); Stop "Stop request".
- AI-X03. Announcements (polite, once): "Assistant is working", "3 changes proposed. Review Changes is available", "2 changes applied", "Nothing was changed. The answer was not usable". Focus does **not** move by itself, except into the review sheet when the user opens it and back to the **Review Changes...** button when the sheet closes (or to the editor selection after Apply).
- AI-X04. Review rows: each row is one element: "Change 2 of 3, line 12, replace. Removed: <old>. Added: <new>. Selected." The checkbox state is part of the value. Long text can be read in full through Show All.
- AI-X05. Contrast at least 4.5:1 for all text. Increase Contrast and Reduce Transparency: the panel and sheet backgrounds are opaque. Reduce Motion: no animated progress or sheet effects beyond the system ones.
- AI-X06. Status is never by colour alone (labels and icons carry meaning, AI-R02 and AI-E12). Text follows Make Text Bigger/Smaller when the panel has focus.
- AI-X07. Identifiers for Iniya: `ai.panel`, `ai.provider`, `ai.scope`, `ai.context`, `ai.prompt`, `ai.send`, `ai.stop`, `ai.busy`, `ai.conversation`, `ai.proposal`, `ai.proposal.review`, `ai.proposal.reject`, `ai.proposal.undo`, `ai.review`, `ai.review.row.<n>`, `ai.review.apply`, `ai.review.later`, `ai.review.rejectall`, `ai.error`, `ai.error.retry`, `ai.new`.

## 9. Tamil and other scripts

- AI-T01. **Input sources (IME):** in the prompt field composition text shows with the marked-text underline and is **not sent, counted or validated** until committed. Return and Cmd+Return while text is marked only commit it (Cmd+Return does not send mid-composition). Must be checked on a Mac with a real Tamil input source.
- AI-T02. **Fonts and line height:** system fonts with the system's Tamil fallback. Line height is never fixed in a way that clips Tamil marks above or below the line, in the prompt field, conversation and review rows. Rows grow to fit.
- AI-T03. **Text direction:** natural per paragraph. Mixed Tamil and English in one line is normal and must wrap and select correctly.
- AI-T04. **Characters:** all counts shown to the user are in **bytes or KB**, never characters (AI-P04). Highlights, cuts in the middle ("Show All") and selection in the review sheet use whole grapheme clusters (AI-R02). A change that would start or end inside a character is refused by the engine (`insideCharacter`) and shown as E06.
- AI-T05. **The assistant answers in the language of the prompt** only as far as the model does. IYAL does not translate the model's answer and does not promise a language. The panel's own labels are English in this release (localisation is a separate item).
- AI-T06. **Normalisation:** the app never rewrites Tamil text the user typed or the model returned (no Unicode normalisation of the document). A change keeps the exact bytes the model gave after the engine's checks.

## 10. States at a glance

| ID | State | Panel shows |
|---|---|---|
| AI-S01 | First open, model ready, empty | Identity "On this Mac · local model", scope and context line, conversation shows a short hint: "Ask for a change to your text. Nothing is sent until you press Send, and it goes only to the model on this Mac." |
| AI-S02 | Busy | AI-B01 |
| AI-S03 | Proposal waiting | AI-R01 card, toolbar dot if hidden |
| AI-S04 | Applied | AI-R04 card with Undo (while top of undo stack) |
| AI-S05 | Rejected, stopped, failed | "Nothing was changed." card |
| AI-S06 | No local model | AI-E01 |
| AI-S07 | No document open (workspace has none selected) | Scope picker disabled, Send disabled, hint "Open a file to ask for changes." |
| AI-S08 | Read-only file (not UTF-8 or locked) | Send disabled, hint "This file is read only." (STATUS-ENC shows the reason) |

## 11. Questions for the owner

- **Q-keep (answered, owner, 2026-12-31):** save on this Mac, in app-owned storage (AI-CHAT-SAVE-001). Privacy rules in AI-P11.
- **Q-engine (technical, for Karthik and Arul, not the owner).** The engine in PR 203 only returns edit proposals, and `EditProposal.parse` refuses an answer with no changes (`noChanges`). So a plain **question with a text answer** (UX-09 "Ask a question about selected content") is not possible yet. This contract covers **edit requests** only. If the owner wants questions in the first release, AI-2 needs a second answer type, a read-only text answer shown as plain text (AI-P08), with the same scope and context line. Kaviya to decide if it needs a task.
- **Proposed shortcuts** (Opt+Cmd+A, Cmd+Opt+N, F6 order) are P and need a conflict check on a Mac (OI-4 of UXC-SHELL-01).

## 12. Traceability

| Contract IDs | Supports |
|---|---|
| L03, P03, P04 | AC-AI-003 (scope visible) |
| L03, P05, E01..E04 | AC-AI-004, AC-AI-005, AC-AI-006, AC-SEC-004 (no remote, no silent fallback) |
| R01, R02 | AC-AI-007 |
| R06 | AC-AI-008 |
| R02, R03, R04 | AC-AI-009 |
| R04, R05 | AC-AI-010 |
| E05..E10, B03 | AC-AI-011 |
| P08, R11 | AC-AI-012, AC-AI-013 (model text is data) |
| P10 | AC-TERM-017 (terminal is not the assistant) |
| X01..X07, T01..T06 | A11Y and Tamil requirements |
