

# UX-19: Integrated Terminal

## Purpose
Allow users to operate real interactive shell sessions and external AI TUIs inside the active project workspace.

## Entry points
- View menu / command palette.
- Workspace toolbar action.
- Keyboard shortcut defined in the approved shortcut map.
- Contextual action: Open terminal here.

## Layout
- Collapsible bottom panel by default.
- Optional detachable native window.
- Multiple sessions with names and running/exited status.
- Current working directory visible.
- Session output area uses a real terminal emulator.
- Main editor retains its state when the panel opens/closes.

## Functional behavior
- Spawn a PTY-backed shell using the configured user's shell.
- Send terminal resize events when panel dimensions change.
- Support interactive TUIs, alternate screen buffers, ANSI colors, cursor movement, and terminal input modes.
- Preserve independent session state.
- Support copy, paste, scrollback, search, clear, and graceful termination.
- Launch configured profiles such as Claude Code or OpenCode only when installed and available.
- Report missing executable clearly; do not silently install tools.
- Allow user to select workspace root or current document folder as working directory.

## Workspace interoperability
Terminal processes may change files while the app is open. File watching and conflict handling must detect these changes. The editor must not silently overwrite external changes.

## Security
- Shell runs with the user's OS account privileges.
- No hidden execution.
- Do not pass built-in AI provider secrets to shell processes by default.
- Do not record terminal I/O by default.
- Workspace launch profiles are executable configuration and require user trust/approval.
- Any built-in agent request to run a shell command must show command and working directory and obtain approval unless an explicit scoped policy applies.

## States
- No sessions
- Starting
- Running
- Exited successfully
- Exited with error
- Executable missing
- Permission denied
- Workspace unavailable
- Process unresponsive
- Termination requested
- Detached window
- External workspace changes detected

## Acceptance criteria
- User can launch a real shell in the active workspace.
- Full-screen TUI applications render and accept keyboard input.
- Terminal resize does not corrupt TUI layout.
- Multiple sessions remain independent.
- Hiding the panel does not unexpectedly terminate sessions.
- External file changes are detected and conflict-safe.
- Terminal command execution and built-in AI actions are visually distinct.
