# M0-24 Draft acceptance criteria (REQGAP-A-E)

**Status: PROPOSED — HUMAN APPROVAL REQUIRED**
**Authors:** Kaviya (draft), with Iniya's test approach. Date: 2026-12-06.
The owner accepted REQGAP-A-E: draft P0 criteria now. The wording below is NOT approved. Nothing here is in `spec/acceptance.toml`, and no requirement or existing criterion changes. If the owner approves the wording, the criteria go into `acceptance/ACCEPTANCE_SPECIFICATION.md` first, then into the catalogue (with hashes and approvals).

Proposed IDs follow the existing pattern. All five are proposed as P0. PORT-003, TSEC-006 and TSEC-007 have no stated priority in the PRD, so P0 for them is my judgement (product invariants and security defaults) and needs the owner's approval too.

## AC-WORK-008 — Multiple documents open (FR-WS-004, P0, target M1)
Given a workspace with three Markdown files, when the user opens all three, then each is open at the same time in its own tab (or an equivalent native view), the user can switch between them by mouse and by keyboard shortcut, and each keeps its own unsaved edits, selection and undo history. Closing one leaves the other two unchanged; closing a document with unsaved edits asks first.
**Iniya tests it:** XCUITest on macOS: open 3 files, type in each, switch 10 times, assert text, selection and undo stack per document; close with unsaved edits and assert the prompt. VoiceOver check by hand for tab labels (manual, release candidate).

## AC-TERM-014 — Terminal is clearly not the AI assistant (FR-TERM-007, P0, target M6)
Given the terminal panel and the AI assistant panel are both visible, when the user looks at each, then the terminal shows a terminal label and shell/process identity (shell name, working folder), and the assistant shows an assistant label. The two never share one input field or one transcript. A command typed in the terminal is never sent to the AI provider, and an assistant message is never run in the shell, unless the user takes an explicit, visible action.
**Iniya tests it:** UI test asserts distinct accessibility labels and distinct input views. Network-capture test (fake provider): type 20 shell commands, assert zero provider requests. Send 20 assistant messages, assert the PTY receives zero bytes. Visual and VoiceOver check by hand.

## AC-PORT-005 — No app metadata in user Markdown (PORT-003, P0)
Given a Markdown document created or edited in IYAL, when it is saved, then the file has no app-specific front matter, comment, marker or hidden field that the user did not add. The only differences from the input are the user's own edits. If a feature needs to store metadata in the file, it must be an explicit user action that is shown to the user.
**Iniya tests it:** portable test: for every fixture, open, make one edit, save; diff the file. Fail on any added front matter, HTML comment or unknown token outside the edited span. Repeat with no edit and assert the bytes are unchanged. Runs on Linux and on the macOS runner.

## AC-TERM-015 — Terminal profiles are treated as executable content (TSEC-006, P0, target M6)
Given a workspace that contains a terminal profile or startup script, when the user opens the workspace, then the profile and script do not run. Before the first run the app shows the exact command, the working folder and the environment changes, and asks the user to confirm. If the profile or script changes later, it asks again.
**Iniya tests it:** fixture workspace with a profile that writes a marker file. Open it; assert no marker. Confirm; assert the marker and the displayed command equal the real command. Edit the script (hash change); assert a new prompt. Decline; assert nothing runs.

## AC-TERM-016 — No silent change to shell startup files (TSEC-007, P0, target M6)
Given a test home folder with `.zshrc`, `.zprofile`, `.bashrc` and `.zshenv`, when the user starts, uses and quits the terminal (including with the default and a custom profile), then the checksums of these files and of other global shell configuration are unchanged. Any needed change is shown to the user and applied only after the user confirms.
**Iniya tests it:** hash the files in a sandboxed `HOME` before and after launching, running commands and quitting; assert equal. Also run with the app's shell integration turned on. Runs on the macOS runner with a temporary `HOME`.

## Questions for the owner
1. Approve the wording of all five (recommended), approve with changes, or reject any?
2. Approve P0 for AC-PORT-005, AC-TERM-015 and AC-TERM-016 (their requirements have no stated priority)?
3. Are the proposed IDs acceptable? If not, I will renumber.
