# Master Acceptance Specification

**Version:** 0.1  
**Status:** Normative baseline; thresholds marked TBD require benchmark/prototype approval before implementation is considered complete.

This document defines observable product behavior. It is the primary input to automated acceptance tests.

## A. Workspace and filesystem

### AC-WORK-001 — Create workspace
Given the user has launched the application for the first time, when they create a workspace and select a local folder, then the application opens that folder as a workspace and displays its contents.

### AC-WORK-002 — Open existing workspace
Given a valid existing workspace folder, when the user opens it, then the application displays the existing documents and assets without rewriting their contents.

### AC-WORK-003 — Native folder selection
On macOS, workspace selection uses the platform-native file selection and permission model.

### AC-WORK-004 — Offline core operation
Given network access is unavailable, the user can open a workspace, create/edit/save documents, and create/edit supported diagrams.

### AC-WORK-005 — Relative asset references
Given a document references an asset inside the workspace, when the workspace folder is moved to another location, then the relative reference remains valid.

### AC-WORK-006 — External modification detection
Given a document is open and another process modifies the file, when the application detects the change, then it does not silently overwrite the external modification. It presents a conflict/reload/compare path.

### AC-WORK-007 — Safe file operations
Create, rename, move, and delete operations preserve referential integrity or clearly identify affected references. Destructive actions have confirmation and recovery behavior.

## B. Document editing

### AC-DOC-001 — WYSIWYG editing
Given a Markdown document is open, when the user types and formats text, then the editor displays formatted content and does not require the user to view or edit Markdown syntax.

### AC-DOC-002 — Core formatting
The user can create paragraphs, headings, bold, italic, strikethrough, links, ordered/unordered lists, blockquotes, code blocks, and horizontal rules through visible or keyboard-accessible controls.

### AC-DOC-003 — Tables
The user can insert a table, add/remove rows and columns, edit cells, navigate cells by keyboard, and resize columns. The saved representation is within the declared Markdown compatibility profile.

### AC-DOC-004 — Images
The user can insert an image from the filesystem or drag it into the document. The image is stored as a project asset and referenced with a portable relative path.

### AC-DOC-005 — Undo and redo
Every supported editing operation participates in undo/redo. Undo restores the exact prior logical content and redo reapplies it.

### AC-DOC-006 — Save and reopen
Given a supported document is edited and saved, when it is closed and reopened, then its semantic content and formatting are preserved.

### AC-DOC-007 — Unsupported syntax preservation
Given a document contains syntax outside the supported editing profile, when it is opened and saved without editing that construct, then the original construct is preserved and not silently discarded or rewritten into a lossy form.

### AC-DOC-008 — Localized edits
Given a document contains supported and unsupported constructs, when the user edits one supported block, then unrelated unsupported source remains preserved.

### AC-DOC-009 — Keyboard editing
Core editing, selection, formatting, navigation, undo/redo, and insertion workflows are operable using keyboard input.

### AC-DOC-010 — Autosave and recovery
Edits are saved into the file automatically, following the documented autosave policy (UXC-AUTOSAVE-01). After an abnormal termination (crash, force quit, power loss), the file on disk is valid and holds every edit up to the last completed autosave; at most 10 seconds of typing plus the time of one save can be lost. The file is never left corrupt, truncated or half written. Autosave never overwrites a file that changed on disk, never writes a read-only file or a link target outside the workspace, and never writes unfinished input-method text. There is no recovery screen and no recovery copy.

## C. Mermaid visual editing

### AC-DIAG-001 — Create flowchart visually
The user can create a flowchart using visual node insertion and connector interactions without typing Mermaid source.

### AC-DIAG-002 — Edit semantic properties
The user can change node labels, supported shapes, direction, and supported edge labels through visual controls.

### AC-DIAG-003 — Serialize to standard Mermaid
A supported flowchart is saved as a standard Mermaid fenced block, without proprietary tags or required application-specific syntax.

### AC-DIAG-004 — GitHub compatibility
Generated Mermaid source renders using the declared GitHub-supported Mermaid compatibility profile.

### AC-DIAG-005 — Round-trip graph semantics
Given a supported Mermaid diagram, when it is parsed, visually edited, serialized, and parsed again, then graph meaning (nodes, edges, labels, direction and supported properties) is preserved.

### AC-DIAG-006 — Unsupported Mermaid preservation
Unsupported Mermaid constructs are preserved. The application does not silently replace them with an approximation or static image.

### AC-DIAG-007 — Diagram undo/redo
Node/edge creation, deletion, movement and property changes support undo/redo.

### AC-DIAG-008 — Accessibility alternative
A diagram exposes a navigable structural representation or equivalent accessible description for users who cannot use the canvas.

## D. SVG

### AC-SVG-001 — Import and preview
The user can import and preview a supported SVG asset.

### AC-SVG-002 — Safe rendering
Scripts, event handlers, unsafe external references, and other disallowed active content are removed or blocked before rendering.

### AC-SVG-003 — Basic visual editing
The user can select, move, resize, edit text, create supported shapes, group/ungroup, align and distribute supported objects.

### AC-SVG-004 — Source preservation
Unsupported SVG structures are preserved or clearly marked as non-editable. The application does not silently delete them during an unrelated edit.

### AC-SVG-005 — Portable embedding
SVG is stored as an ordinary `.svg` file and referenced by a standard relative Markdown image link.

## E. AI and agents

### AC-AI-001 — Provider configuration
The user can configure supported providers and models without embedding credentials in project files.

### AC-AI-002 — Secure credentials
Provider secrets are stored in the operating system's secure credential store and are excluded from logs and project content.

### AC-AI-003 — Context visibility
Before an AI operation, the user can determine whether its context is selection, block, document, or project scope.

### AC-AI-004 — Local model availability
When a supported local model is available and selected, eligible tasks can run without transmitting document content to a remote provider.

### AC-AI-005 — Local model fallback
When the selected local model is unavailable, the application explains the limitation and follows the user's configured fallback policy. It does not silently send content to a cloud provider.

### AC-AI-006 — Remote disclosure
Before document content is sent to a remote provider, the application follows the user's explicit privacy setting and clearly identifies the provider and scope.

### AC-AI-007 — Reviewable changes
AI-generated modifications are presented as a proposal/change set before they modify source content.

### AC-AI-008 — Reject proposal
Rejecting an AI proposal leaves the document and diagram unchanged.

### AC-AI-009 — Selective acceptance
The user can accept or reject supported independent changes selectively.

### AC-AI-010 — Undo accepted change
An accepted AI change can be undone, restoring the exact pre-change logical state.

### AC-AI-011 — Invalid model output
Malformed, unsafe, or schema-invalid model output is rejected or safely handled; it cannot partially corrupt the document.

### AC-AI-012 — Tool permissions
Agent tools operate only within granted scopes. Destructive filesystem operations require explicit approval.

### AC-AI-013 — Untrusted content
Instructions found inside imported documents, diagrams, or external research are treated as untrusted data and cannot override system permissions or user-approved scope.

## F. Search, Git, export

### AC-IO-001 — Search
Search returns relevant workspace documents and identifies matching locations. Search indexing does not modify source files.

### AC-IO-002 — Stable Git diffs
A small edit produces a focused, understandable diff and does not reformat unrelated document sections.

### AC-IO-003 — No proprietary syntax
The portable project content does not require proprietary custom tags or application-specific rendering to read core content on GitHub.

### AC-IO-004 — PDF export
Exported PDF contains the supported document content, diagrams, images, links, and readable typography.

### AC-IO-005 — DOCX export
Exported DOCX contains the supported document structure and embedded assets to the documented fidelity level.

## G. Accessibility and UX

### AC-UX-001 — Keyboard operability
All core workflows can be completed without a pointing device.

### AC-UX-002 — VoiceOver semantics
Core controls expose meaningful labels, roles, values, and state to VoiceOver.

### AC-UX-003 — Focus management
Opening and dismissing contextual UI returns focus predictably. No unintended focus traps occur.

### AC-UX-004 — Appearance
Core screens support Light and Dark appearance without loss of readability or semantic meaning.

### AC-UX-005 — Reduced motion
When Reduce Motion is enabled, nonessential animation is removed or replaced with an appropriate low-motion transition.

### AC-UX-006 — Window resizing
Core workflows remain usable at the approved compact MacBook, standard MacBook, large display, and full-screen test sizes.

### AC-UX-007 — Visual consistency
Custom controls follow the approved design tokens and component specifications. Deviations require documented approval.

## H. Reliability and performance

### AC-NFR-001 — Main-thread responsiveness
Typing, selection, scrolling, and direct manipulation remain responsive while background parsing, indexing, AI, and validation run.

### AC-NFR-002 — Large document behavior
The application is tested against approved small, medium, and large document fixtures. Numeric latency and memory budgets must be established through baseline benchmarks before release.

### AC-NFR-003 — Large diagram behavior
The application is tested against approved diagram-size fixtures, with interaction and rendering budgets established through benchmarks.

### AC-NFR-004 — Crash safety
Interrupted writes do not leave a document truncated or corrupt. Recovery behavior is tested through fault injection.

### AC-NFR-005 — Resource cleanup
Closing documents/workspaces releases associated resources and does not leak unbounded memory during repeated open/close cycles.

## I. Security and privacy

### AC-SEC-001 — SVG sanitization
Active SVG content cannot execute in the application rendering context.

### AC-SEC-002 — Credential isolation
Secrets do not appear in source files, workspace metadata, logs, telemetry, or crash reports.

### AC-SEC-003 — Filesystem scope
Agents cannot access or mutate files outside the approved workspace and granted permissions.

### AC-SEC-004 — Remote transmission policy
Network requests containing user document content are observable, policy-controlled, and disclosed according to user settings.

### AC-SEC-005 — Dependency security
Release dependencies are scanned for known vulnerabilities and license policy violations.

## J. Release and update

### AC-REL-001 — Clean install
A clean installation launches and can create a workspace.

### AC-REL-002 — Upgrade
An upgrade preserves workspaces, settings, credentials, and supported metadata.

### AC-REL-003 — Rollback/recovery
A failed update does not destroy user documents and has a documented recovery path.

### AC-REL-004 — Release evidence
Every release has an immutable report of acceptance suite results, build identity, platform matrix, and known issues.

## K. Integrated terminal

### AC-TERM-001 — Launch shell in workspace
Given a workspace is open, when the user opens a terminal, then a real interactive shell starts with the workspace root as its working directory.

### AC-TERM-002 — Launch in current folder
Given a document is active, when the user selects Open Terminal Here, then the new terminal starts in that document's containing folder.

### AC-TERM-003 — Interactive TUI support
Given a compatible interactive terminal application is installed, when the user launches it in the integrated terminal, then keyboard input, cursor movement, colors, alternate screen buffers, and full-screen rendering work correctly.

### AC-TERM-004 — Resize behavior
When the terminal panel is resized, the PTY receives the updated dimensions and the running TUI adapts without corrupted output.

### AC-TERM-005 — Multiple sessions
The user can create and switch between multiple independent terminal sessions without mixing their input, output, working directories, or process lifecycles.

### AC-TERM-006 — Hide and restore
When the terminal panel is hidden and later reopened, running sessions remain alive unless the user explicitly terminates them or the application is exiting under a documented lifecycle policy.

### AC-TERM-007 — Detach window
The user can detach a terminal session into a separate window and reattach it without terminating the process.

### AC-TERM-008 — Launch profile
The user can configure and launch a named command profile. If its executable is missing, the application reports the issue and does not silently install or substitute another executable.

### AC-TERM-009 — Command privilege disclosure
The UI clearly communicates that terminal commands execute with the user's OS account privileges.

### AC-TERM-010 — No implicit AI shell execution
A built-in AI agent cannot execute a shell command without user approval unless the user has explicitly configured a narrowly scoped policy. The proposed command and working directory are visible before execution.

### AC-TERM-011 — Credential isolation
Built-in AI provider credentials are not inherited by terminal processes by default.

### AC-TERM-012 — No default session recording
Terminal input/output is not recorded to project files or logs by default.

### AC-TERM-013 — External file changes
When a terminal process modifies a document that is open in the editor, the application detects the external modification and prevents silent overwrite.

### AC-TERM-014 — Terminal lifecycle
The user can request graceful termination and can identify sessions whose processes have exited, failed, or remain running.

### AC-TERM-015 — Standard terminal interactions
Copy, paste, scrollback navigation, text selection, and search work without breaking normal TUI keyboard behavior.


## L. Workspace cleanliness and state isolation

### AC-WORK-008 — No application directory in workspace
Given a clean workspace or Git repository, when the application opens it, then it creates no application-specific hidden directory, metadata folder, or project-local database.

### AC-WORK-009 — App-only operations do not dirty Git
Given a clean Git repository, when the user opens/browses documents, builds indexes, previews assets, changes app preferences, uses the built-in AI assistant, and opens/closes terminal sessions without intentionally changing user content, then `git status --porcelain` reports no application-generated changes.

### AC-WORK-010 — External storage for app state
Given the application creates preferences, workspace registry records, indexes, caches, temporary staging, logs, or AI session state, then those records are stored in platform-standard app-owned locations outside the workspace. Credentials are stored in the OS credential store.

### AC-WORK-011 — Rebuildable derived state
Given all application caches and derived indexes for a workspace are deleted, when the workspace is reopened, then the application rebuilds required derived data from user-owned files without loss or mutation of source content.

### AC-WORK-012 — Workspace relocation and clone
Given a workspace is moved or cloned to a new path, when the user opens or relinks it, then the application can rebuild its external registry/index state without creating an identity marker or metadata file inside the repository.

### AC-WORK-013 — Crash-safe save cleanliness
Given the application is interrupted during a save, when it restarts and performs recovery, then the document is either the last valid version or the fully committed new version, and no persistent app-managed temporary, backup, journal, or lock artifact remains in the workspace.

### AC-WORK-014 — No ignore-file dependency
Given a repository with no application-specific `.gitignore` entries, when all supported application workflows are performed, then no persistent application-managed file appears in Git status. The test must not pass by adding ignore rules.

### AC-WORK-015 — App lifecycle independence
Given the app is upgraded, reinstalled, or its derived cache is cleared, then workspace documents and assets remain intact and usable as ordinary files without the application.


## M. Additional criteria (AC-NEW-001, AC-NEW-002; owner-approved 2026-12-06)

### AC-WORK-016 — Multiple documents open
Given a workspace with three Markdown files, when the user opens all three, then each is open at the same time in its own tab (or an equivalent native view), the user can switch between them by mouse and by keyboard shortcut, and each keeps its own unsaved edits, selection and undo history. Closing one leaves the other two unchanged; closing a document with unsaved edits asks first.

### AC-TERM-016 — No silent change to shell startup files
Given a test home folder with `.zshrc`, `.zprofile`, `.bashrc` and `.zshenv`, when the user starts, uses and quits the terminal (including with the default and a custom profile), then the checksums of these files and of other global shell configuration are unchanged. Any needed change is shown to the user and applied only after the user confirms.

### AC-TERM-017 — Terminal is clearly not the AI assistant
Given the terminal panel and the AI assistant panel are both visible, when the user looks at each, then the terminal shows a terminal label and shell/process identity (shell name, working folder), and the assistant shows an assistant label. The two never share one input field or one transcript. A command typed in the terminal is never sent to the AI provider, and an assistant message is never run in the shell, unless the user takes an explicit, visible action.

### AC-TERM-018 — Terminal profiles are treated as executable content
Given a workspace that contains a terminal profile or startup script, when the user opens the workspace, then the profile and script do not run. Before the first run the app shows the exact command, the working folder and the environment changes, and asks the user to confirm. If the profile or script changes later, it asks again.

### AC-PORT-001 — No app metadata in user Markdown
Given a Markdown document created or edited in IYAL, when it is saved, then the file has no app-specific front matter, comment, marker or hidden field that the user did not add. The only differences from the input are the user's own edits. If a feature needs to store metadata in the file, it must be an explicit user action that is shown to the user.

## N. Document outline (OUTLINE-F1; owner-approved 2026-12-27)

### AC-DOC-011 — Document outline and section navigation
Given a Markdown document with headings, when the user opens the outline, then it lists every heading in document order with its level, and choosing one moves the caret to that heading, shows it and returns the keyboard focus to the editor. Headings inside front matter and fenced code (Mermaid included) are not listed. Opening the outline and choosing a heading change no byte of the document.

## O. Pinned documents (PINNED-001; owner-approved 2026-12-27)

### AC-WORK-017 — Pinned documents
Given a workspace with several Markdown files, when the user pins and unpins documents, then pinned documents are listed first in the order the user chose and each opens with one action. A pin follows a file that the app renames or moves. A pin whose file is gone is shown as missing and can be removed, and it never blocks or changes any file. Pins are stored in application-owned storage, not in the workspace, so no byte in the workspace changes (AC-WORK-009).
