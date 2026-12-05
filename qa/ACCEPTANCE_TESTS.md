# Acceptance Test Specification

## 1. First-use journey
- Fresh install opens without account creation.
- User can create/select a local workspace.
- User can skip AI setup.
- User can create and save a document.
- Relaunch restores workspace safely.

## 2. Document editing
- Create headings, paragraphs, lists, links, code blocks, tables, and images.
- Use standard Mac text selection, copy/paste, undo/redo.
- Save, close, reopen, and compare semantic content.
- Open a document containing unsupported syntax; save without editing it; verify preservation.
- Edit one block in a document containing unknown syntax; verify unrelated source remains preserved.
- Simulate external file modification; ensure no silent overwrite.

## 3. Mermaid
- Create a basic flowchart visually.
- Connect, relabel, move, duplicate, and delete nodes.
- Save as a standard Mermaid fence.
- Validate with selected Mermaid version and GitHub-compatible profile.
- Reopen and edit; verify graph meaning.
- Open unsupported Mermaid; preserve source and offer safe fallback.

## 4. SVG
- Import safe SVG and preview.
- Import SVG containing scripts/event handlers/external references; sanitize or block safely.
- Edit supported shapes and save.
- Verify unsupported SVG structures are preserved or clearly identified.
- Confirm no script execution or unexpected network access.

## 5. AI
- Configure a provider and store credentials in Keychain.
- Use local model when available and selected.
- Verify graceful behavior when local model is unavailable.
- Ask AI to rewrite selected text; inspect and accept.
- Reject an AI proposal; verify source unchanged.
- Accept a proposal and undo; verify exact restoration.
- Verify remote data disclosure and consent behavior.
- Simulate malformed model output and tool failure; ensure no partial destructive mutation.

## 6. Workspace and Git
- Open projects with nested folders and assets.
- Rename/move files and verify relative references.
- Detect external changes.
- Verify stable, meaningful diffs after editing.
- Verify no API secrets or hidden proprietary content are committed.

## 7. Accessibility
- Complete core journeys with keyboard only.
- Inspect VoiceOver labels, roles, and focus order.
- Test Increase Contrast and system appearance.
- Test Reduce Motion.
- Ensure diagram has a non-canvas structural alternative.

## 8. Visual QA
Capture screenshots for:
- Compact MacBook window
- Typical MacBook window
- Large display
- Full-screen
- Light and Dark appearance
- Empty and populated workspace
- Document editing
- Diagram editing
- AI review

Review spacing, typography, alignment, focus, selection, clipping, scrolling, hierarchy, and native behavior.

## 9. Release blockers
Any data loss, silent lossy conversion, credential leakage, unapproved remote transmission, destructive AI action without review, or inaccessible core workflow blocks release.

## 9. Integrated terminal
- Launch a real PTY shell at workspace root.
- Launch terminal in active document folder.
- Run a deterministic full-screen TUI fixture and validate input/output behavior.
- Resize terminal and validate PTY dimensions.
- Run two independent sessions and validate isolation.
- Hide/show and detach/reattach without unexpected process termination.
- Test missing launch profile executable.
- Verify AI command approval before process spawn.
- Verify provider secrets are not inherited.
- Verify terminal I/O is not recorded by default.
- Modify an open document from terminal and verify external-change conflict handling.


## 10. Workspace cleanliness and app-state isolation

- Create a clean Git repository with no application-specific ignore rules; record `git status --porcelain`.
- Open and browse the workspace; verify no hidden app directory, database, lock, or metadata file appears.
- Exercise indexing, search, previews, thumbnail generation, AI context building, AI proposal/rejection, terminal launch/exit, preference changes, and workspace close; verify app-only activity leaves Git status clean.
- Verify all app-owned state is written under the platform app-data locations, not under the workspace root or descendants.
- Delete external derived indexes/caches and reopen; verify rebuild from source documents without modifying them.
- Move and clone a workspace; relink it; verify no repository marker file is created.
- Inject termination during each save phase; relaunch and verify valid document recovery and no persistent workspace artifacts.
- Test disk-full, permission-denied, concurrent external edit, and file replacement failure paths.
- Run on APFS and supported external/network filesystems; record atomic replacement guarantees and any limitations.
- Assert tests do not add `.gitignore` entries, ignore global Git excludes, or filter app-created files out of the test result.
- Verify app uninstall/upgrade/cache cleanup does not delete or mutate workspace content.
