# Product Requirements Document (PRD)

**Version:** 0.2  
**Status:** Baseline for discovery and implementation planning  
**Initial platform:** macOS

## 1. Product summary

Create a Mac-first, local-first visual documentation application. Users create professional documents using a rich WYSIWYG editor, create diagrams through direct manipulation, and collaborate with AI agents. The application stores content in ordinary Markdown, Mermaid, SVG, and asset files.

## 2. Goals

1. Deliver an exceptionally polished macOS writing and visual-design experience.
2. Eliminate the need for users to know Markdown, Mermaid, or SVG.
3. Preserve user ownership through portable filesystem-based content.
4. Integrate local and external AI providers behind a common capability interface.
5. Support agentic workflows that create, modify, review, and validate documents and diagrams.
6. Establish platform-independent domain contracts so web and Windows can reproduce the experience later.

## 3. Non-goals for initial release

- Real-time multi-user collaborative editing.
- A hosted cloud document platform.
- A proprietary document format as the source of truth.
- Full Word feature parity (advanced page layout, macros, mail merge, etc.).
- Arbitrary editing of every possible Mermaid diagram type in the first release.
- Full-featured general-purpose vector illustration comparable to professional design suites.
- Mandatory account creation or mandatory cloud AI.
- Mobile application.

## 4. Core personas and jobs

### Engineering lead / architect
Needs to produce architecture descriptions, decision records, sequence diagrams, data models, and operational documentation. Wants diagrams to remain editable and versionable.

### Technical writer
Needs a reliable rich editor, structured content, consistent presentation, reusable templates, and export.

### Professional knowledge worker
Needs to write polished documents, add visual explanations, and use AI without learning markup.

### AI-assisted author
Needs agents to create and modify content while retaining control, review, and undo.

## 5. Primary user journeys

1. Create a workspace and first document.
2. Write and format a document without source syntax.
3. Insert a Mermaid-backed diagram through a visual editor.
4. Insert or create an SVG illustration.
5. Ask AI to draft a section or generate a diagram.
6. Review and selectively accept AI changes.
7. Save and reopen the project with no content loss.
8. Commit or share the folder through Git.
9. Export a document to PDF or DOCX.

## 6. Functional requirements

Priority: P0 = release-blocking foundation; P1 = first usable release; P2 = later enhancement.

### Workspace and files
- P0: Open/create a local workspace folder using native macOS file selection.
- P0: Browse folders and supported document/assets.
- P0: Create, rename, move, and delete documents with confirmation and recovery safeguards.
- P0: Open multiple documents in tabs or an equivalent native-feeling model.
- P0: Autosave with visible save state and crash recovery.
- P1: Recent and pinned workspaces/documents.
- P1: Search filenames and document text.
- P1: Git status visibility and basic commit workflow.
- P2: Advanced Git branching, merge conflict UX, remote integrations.

### Document editor
- P0: WYSIWYG editing for paragraphs, headings, emphasis, links, lists, blockquotes, code blocks, and horizontal rules.
- P0: Undo/redo, selection, copy/paste, keyboard navigation, and native text editing conventions.
- P0: Markdown import/export with deterministic round-trip behavior for supported syntax.
- P0: Preserve unsupported Markdown constructs without destructive rewriting.
- P1: Tables, images, captions, callouts, task lists, footnotes where compatible, and math.
- P1: Document outline and section navigation.
- P1: Drag-and-drop images and local assets.
- P1: Internal document links and cross-references.
- P2: Templates, reusable snippets, advanced references and publishing features.

### Diagram editor
- P0: Insert and edit a supported subset of Mermaid flowcharts visually.
- P0: Persist semantic diagrams as standard Mermaid fenced blocks.
- P0: Preserve unknown Mermaid source if visual editing is unsupported.
- P1: Sequence diagrams, ER diagrams, state diagrams, class diagrams, and mind maps according to validated scope.
- P1: SVG asset insertion and preview.
- P1: Basic SVG visual editing: select, move, resize, text, shapes, connectors, grouping, alignment, layers.
- P2: Advanced paths, boolean operations, gradients, symbols, reusable components, and extensive vector tooling.
- P1: Embed diagrams in documents using standard Markdown image references for SVG and standard Mermaid fences for Mermaid.

### AI
- P0: Provider abstraction and secure user-managed credentials.
- P0: Context-aware assistant for the current document/selection.
- P0: AI operations use typed tools and structured outputs.
- P0: Preview/diff and accept/reject for document-wide or multi-block changes.
- P0: Clear indication when content is sent to a remote provider.
- P1: Local model integration where the device and OS support it.
- P1: Agent and skill registry.
- P1: Generate document outlines, sections, and supported diagrams.
- P1: Review documents for clarity, consistency, and technical gaps.
- P2: MCP integrations, custom skills, multi-agent orchestration, and advanced research workflows.

### Export and compatibility
- P0: Save source files as Markdown, Mermaid, SVG, and ordinary assets.
- P0: GitHub-compatible Markdown profile and validation.
- P1: PDF export.
- P1: DOCX export.
- P1: Compatibility diagnostics for unsupported syntax.
- P2: Additional publishing targets.

## 7. Non-functional requirements

### Reliability and data integrity
- No silent loss of user content.
- Atomic or otherwise crash-safe writes.
- Autosave must not overwrite externally modified files without conflict handling.
- Unknown syntax and unsupported source must be preserved.
- Document migrations must be explicit, tested, and reversible where possible.

### Performance
Establish measured budgets through prototypes. Initial targets:
- App launch and workspace opening should feel responsive on supported Mac hardware.
- Typing and selection must remain responsive in representative large documents.
- Diagram interactions must remain smooth for the supported diagram-size envelope.
- Background indexing, AI, and rendering must not block the editor's main interaction thread.
- Define test fixtures for small, medium, and large documents and diagrams before setting hard numeric release budgets.

### Security and privacy
- Store API credentials in macOS Keychain.
- Never include credentials in project files, logs, crash reports, or agent prompts.
- Default to local processing when configured and available.
- Require clear consent before transmitting document content to a cloud provider.
- Treat imported documents, SVG, Markdown, and tool outputs as untrusted input.
- Sanitize SVG before rendering and prevent script execution or external resource loading unless explicitly permitted.
- Restrict agent filesystem access to approved workspace scopes.

### Accessibility
- VoiceOver labels and semantic control roles.
- Full keyboard operation for core workflows.
- Visible focus indicators.
- Dynamic Type/system text scaling where appropriate.
- Sufficient contrast and reduced-motion support.
- Do not encode meaning through color alone.

### Portability
- Project contents must remain useful outside the app.
- No mandatory custom tags or proprietary Markdown extensions.
- Keep app-specific metadata outside user-facing Markdown unless the user explicitly opts into a documented standard extension.
- Relative asset paths should be portable.

## 8. Product quality metrics

- First-time user can create and save a formatted document without reading documentation.
- First-time user can insert and edit a basic flowchart visually.
- No Markdown/Mermaid/SVG syntax knowledge is needed for core tasks.
- Supported documents round-trip without semantic loss.
- AI changes are inspectable and reversible.
- Core editing works offline.
- Git diffs are stable and understandable.
- Accessibility and visual QA pass release gates.

## 9. Open product questions

- Exact Markdown dialect and extension policy.
- Whether SVG diagrams are stored as standalone files or inline in Markdown (recommended: standalone files).
- Initial supported Mermaid diagram types.
- Whether document page layout is continuous canvas only or includes paginated print preview.
- Exact PDF/DOCX export fidelity expectations.
- Local model strategy: Apple Foundation Models, MLX, Core ML, or a layered capability approach.
- Initial Git feature depth.
- Licensing and distribution strategy.

## 10. Release definition

A release candidate must pass the P0 requirements, data-integrity tests, compatibility tests, accessibility checks, screenshot-based design review, and end-to-end user journeys defined in `qa/ACCEPTANCE_TESTS.md`.

## 6A. Integrated terminal

The application must provide an integrated terminal panel/window that can launch user-selected command-line tools—including AI terminal user interfaces such as Claude Code and OpenCode—against the currently selected workspace.

### Functional requirements
- P0: Provide an integrated terminal backed by a real pseudo-terminal (PTY), not a simulated command output panel.
- P0: Launch the user's configured shell using the user's environment and working directory, subject to macOS security and permission behavior.
- P0: Open a terminal session rooted at the active workspace, with the ability to change directory.
- P0: Support interactive full-screen terminal applications, TUI rendering, keyboard input, resize events, colors, scrolling, and terminal control sequences.
- P0: Allow multiple terminal sessions with clear names/status and independent working directories.
- P0: Preserve terminal sessions when panels are hidden or the user switches documents, subject to app lifecycle and process policy.
- P0: Clearly distinguish terminal commands/processes from built-in application AI agents.
- P1: Provide configurable launch profiles for commands such as `claude`, `opencode`, and user-defined tools. Do not assume these tools are installed.
- P1: Allow users to choose whether a terminal starts in the workspace root, current document folder, or a configured directory.
- P1: Support copy/paste, select text, search within scrollback, clear screen, and open a new session.
- P1: Expose process exit status and allow graceful termination, with confirmation for processes that may have unsaved work.
- P1: Allow terminal panel placement as bottom panel, separate window, or tab where supported by native UX.
- P2: Configurable environment variables, startup commands, and workspace-specific profiles with safe secret handling.

### Security and trust requirements
- Terminal commands execute with the user's OS account privileges; the product must communicate this clearly.
- Never execute a command merely because an AI agent suggested it. User confirmation is required before built-in agents invoke shell commands unless the user has explicitly configured a narrowly scoped approval policy.
- Show the command, working directory, and relevant environment context before an AI-initiated command runs.
- Do not log terminal input/output by default. Any session recording must be explicit and visible.
- Do not expose application API keys or provider credentials to terminal processes unless the user explicitly configures this.
- Workspace terminal profiles and startup scripts are executable content and must be treated as untrusted until the user approves them.
- Do not silently modify shell startup files or global shell configuration.
- Provide a clear way to terminate a session and inspect running processes owned by the app.

### Interoperability requirements
- Terminal processes may modify workspace files independently of the application.
- The workspace service must monitor external file changes and apply the same conflict detection and preservation guarantees as edits made by other external tools.
- The application must never assume it is the only writer to workspace files.
- Concurrent edits by the built-in editor, an AI TUI, Git operations, and other external tools must not cause silent data loss.


## 7. Workspace cleanliness and application-state isolation

This is a P0 product requirement.

- The application MUST NOT create persistent application-managed files or directories inside a user workspace or Git repository.
- Users MUST NOT need to add application-specific `.gitignore` rules.
- All preferences, workspace registry records, indexes, caches, temporary staging, logs, AI session state, and credentials MUST live in platform-standard app-owned locations outside the workspace.
- The workspace contains only user-owned documents and assets that the user explicitly creates or imports.
- App-only operations such as opening, browsing, indexing, previewing, using AI, and opening a terminal must not dirty the repository.
- Application metadata must be disposable/rebuildable where possible and must never be the source of truth for document content.
- Workspace relocation or cloning must not cause the application to write marker files into the repository. The app may ask the user to relink a workspace and rebuild indexes.
- Save/recovery mechanisms must not leave persistent temporary, journal, backup, or lock files in the workspace.
- A transient filesystem swap artifact is permitted only if required by a verified atomic-replacement mechanism; it must be removed on success/failure and startup recovery, and must never require `.gitignore`.

See `architecture/adrs/ADR-004-WORKSPACE-STATE-ISOLATION.md`.
