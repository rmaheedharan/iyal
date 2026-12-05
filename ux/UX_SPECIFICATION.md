# UX Specification — Mac-first, platform-neutral

**Version:** 0.1

## 1. UX objective

Create a calm, focused, powerful writing and visual-design environment that feels native to macOS. The user interacts with rendered content and visual objects. Source formats remain hidden by default.

## 2. Design doctrine

Native by default. Better by design. Exceptional by execution.

- Use native macOS patterns for windowing, menus, file selection, toolbars, sidebars, keyboard conventions, accessibility, and system appearance.
- Custom UI is justified only when native controls cannot support the workflow.
- Custom components must respect native spacing, typography, focus, motion, selection, and accessibility conventions.
- Do not mimic macOS superficially with generic web UI.
- Do not add decorative chrome that competes with content.

## 3. Application information architecture

Primary areas:
1. Workspace navigation
2. Document canvas
3. Contextual inspector
4. AI assistant/workspace
5. Command/search entry point

The sidebar, inspector, and AI panel can be shown/hidden independently where this does not conflict with native platform conventions.

## 4. Primary workspace layout

### macOS window
- Use standard title bar and traffic-light controls.
- Respect native full-screen, tiling, resizing, and restoration behavior.
- Toolbar contains high-frequency actions only.
- Sidebar contains workspace/project navigation and document outline, with clear separation between navigation modes.
- Main canvas receives visual priority.
- Inspector is contextual and appears when useful.
- AI panel is optional and must not permanently consume the writing canvas.

### Layout modes
- Focus: document canvas dominates; navigation and inspector hidden.
- Writing: document plus outline/navigation.
- Design: document plus diagram/visual tools.
- AI: document plus contextual AI workspace.
- Workspace: full navigation, canvas, and optional inspector/AI panel.

Do not create separate modes that duplicate state or fragment the user's mental model. Layout modes are arrangements of the same workspace.

## 5. Navigation model

- Workspace is the top-level container.
- Projects/folders are filesystem-backed.
- Documents are ordinary Markdown files.
- Assets are ordinary files in project folders.
- Recent and pinned items are application metadata, not a replacement for the filesystem.
- Use native open/save dialogs and drag-and-drop where appropriate.
- Destructive operations require clear confirmation and recovery behavior.

## 6. Document editing model

- Continuous, readable canvas by default.
- Rendered rich text at rest; source syntax is not shown in normal editing.
- Selection and caret behavior should feel native.
- Formatting controls appear contextually and through a predictable toolbar/menu model.
- Slash insertion menu is a product-specific enhancement; it must be keyboard accessible and should not replace standard menus.
- Preserve standard text shortcuts and expected Mac editing behavior.
- Tables support intuitive cell navigation, resizing, insertion/deletion, and accessible alternatives.
- Images use ordinary relative asset references.
- Code blocks remain visibly code, with language selection and copy support.
- Unsupported syntax remains preserved and is represented safely, with a source-preserving fallback where necessary.

## 7. Diagram editing model

### Shared principles
- Diagrams are first-class document objects.
- Selection, focus, undo/redo, copy/paste, zoom, and keyboard behavior must be consistent.
- Users can move between document context and diagram editing without losing their place.
- The application must clearly identify whether a diagram is semantic Mermaid or freeform SVG.

### Mermaid semantic editor
- Manipulate semantic entities such as nodes, edges, participants, messages, states, and relationships.
- Use contextual properties for labels, direction, shape, style, and supported semantics.
- Validate generated source before save.
- Unsupported constructs remain source-preserved and read-only or use a safe fallback.
- Never silently downgrade a semantic diagram to a static image.

### SVG editor
- Support select, move, resize, rotate where appropriate, text, basic shapes, connectors, groups, layers, alignment, and distribution.
- Keep source syntax hidden.
- Preserve imported SVG features that are not editable by the initial toolset.
- Sanitize imported content.
- Provide a clear fallback when an object cannot be safely edited.

## 8. AI interaction model

- AI is contextual, not a detached chatbot.
- Context may include selected text, current block, current document, linked project files, or explicitly selected scope.
- Always show the scope being used.
- AI suggestions are non-destructive by default.
- Multi-block or document-wide changes appear as a reviewable change set.
- User can accept all, accept selected, reject, or undo.
- Clearly disclose when content will leave the device.
- Local/cloud model choice and privacy policy must be discoverable.
- Agent activity must show what is being read, changed, or invoked without overwhelming the user.

## 9. Command and insertion patterns

- Use native menus and menu-bar commands for standard application actions.
- Provide a command palette for discoverability and power users.
- Slash menu is contextual insertion, not a replacement for menu-bar commands.
- Search should distinguish commands, documents, and content results.
- All custom menus must support keyboard navigation, Escape dismissal, focus restoration, and VoiceOver.

## 10. Interaction states

Every interactive component must specify:
- Default
- Hover
- Focus
- Pressed
- Selected
- Disabled
- Loading
- Error
- Empty
- Dragging/drop target (if applicable)

## 11. Motion

- Motion communicates hierarchy, continuity, and state changes.
- Use short, restrained transitions.
- Avoid animation that delays user input.
- Respect Reduce Motion.
- Avoid parallax, gratuitous spring effects, or motion used only for decoration.
- Define durations and easing in design tokens after prototype testing.

## 12. Accessibility

- Full keyboard access for core workflows.
- VoiceOver semantics and labels.
- Logical focus order.
- No focus traps.
- High-contrast support.
- Dynamic text support where practical.
- Reduced motion.
- Accessible diagram alternatives: outline/tree/list representation and meaningful descriptions.

## 13. Responsive behavior

Initial target is MacBook. Define and test:
- Compact MacBook window
- Typical laptop window
- Large external display
- Full-screen
- Split View / tiled windows

Panels should collapse or adapt without making core editing inaccessible. Avoid fixed layouts that break at smaller window widths.

## 14. UX acceptance standard

A screen is not approved because it matches a static mockup. It must pass:
- Interaction review
- Keyboard and accessibility review
- Resizing and state review
- Error/empty/loading review
- Screenshot comparison at defined viewport sizes
- End-to-end usability review

## 15. Integrated terminal experience

The terminal is a first-class workspace capability, not a developer-only debug console.

### Product intent
Allow users to launch existing command-line tools and AI TUIs (for example Claude Code and OpenCode) in the same workspace as the visual document editor. The terminal must behave like a real terminal and support interactive full-screen TUIs.

### UX principles
- Native Mac window/panel behavior.
- Clearly visible workspace and current working directory.
- Terminal sessions are distinct from the built-in AI assistant and its agents.
- Do not disguise shell execution as a safe built-in AI action.
- Preserve session state when changing workspace layout where technically possible.
- Make file changes from terminal processes visible to the document workspace.
- Avoid cluttering the main writing canvas; terminal is collapsible and can open in a separate window.

### Placement
- Optional bottom panel in the main workspace.
- Option to detach into a separate native window.
- Multiple sessions presented as tabs or a session list.
- Main document canvas remains usable when terminal is hidden.

### Core interactions
- Open terminal in workspace root.
- Open terminal in current document's folder.
- Create a new session.
- Rename a session.
- Switch sessions.
- Copy/paste and search scrollback.
- Resize panel.
- Detach/reattach terminal.
- Terminate session, with confirmation when appropriate.
- Launch a configured tool profile.

### Launch profiles
A profile contains:
- Display name
- Executable/command
- Arguments
- Working-directory policy
- Optional environment variables
- Approval/permission notes

Profiles must not execute automatically on workspace open unless the user explicitly enables that behavior and understands the risk.

### Trust and security
- Display the shell and working directory.
- Clearly indicate that commands run with the user's OS account privileges.
- No hidden command execution.
- No default recording of terminal input/output.
- No silent modification of shell configuration.
- AI-initiated shell execution requires explicit user approval or a deliberately configured policy.

### Acceptance criteria
See `acceptance/ACCEPTANCE_SPECIFICATION.md`, terminal section.
