# Architecture Overview

**Status:** Proposed architecture; validate through spikes and ADRs.

## 1. Architecture goals

- Native-quality macOS UX.
- Portable document and diagram files.
- Shared domain contracts for future web and Windows clients.
- Safe, extensible AI integration.
- Reliable local-first persistence.
- Testable modules and autonomous-agent-friendly boundaries.

## 2. Recommended architectural direction

### macOS reference client
Prototype a native SwiftUI + AppKit application. Use native controls and platform services where appropriate. Do not assume all complex editing surfaces must be implemented in SwiftUI; evaluate embedded web technology or specialized native canvases for rich text and diagram surfaces.

### Shared core
Keep platform-independent contracts and business logic separate:
- Document AST/domain model
- Markdown parser/serializer
- Diagram domain models
- Mermaid serializer/validator
- SVG document handling and sanitization
- AI tool schemas and change-set model
- Workspace/project metadata contracts
- Compatibility test fixtures

Possible implementation choices:
- Swift packages for the initial Mac product if they provide the best native integration.
- Rust or another shared core only where cross-platform reuse and safety justify the complexity.
- Avoid premature multi-language architecture. Choose the smallest architecture that protects future portability.

### Future clients
- Web: likely React/TypeScript.
- Windows: evaluate native WinUI, Tauri, or another shell based on fidelity/performance evidence.
- Shared contracts and conformance tests are more important than forcing one UI framework everywhere.

## 3. Logical components

1. Application shell: windows, menus, commands, lifecycle, preferences.
2. Workspace service: file access, project tree, recent workspaces, security-scoped access.
3. Document engine: parse, model, edit operations, serialize, source preservation.
4. Diagram engine: semantic graph model, Mermaid import/export, SVG model/rendering.
5. Asset service: import, path management, validation, thumbnails.
6. AI orchestration: provider adapters, model routing, tools, agents, skills.
7. Change-set service: proposals, diff, acceptance, rollback.
8. Search/indexing: local document indexing and incremental updates.
9. Git service: status, diff, commit, conflict detection.
10. Export service: PDF/DOCX and compatibility validation.

## 4. Persistence model and workspace isolation

A project is an ordinary folder containing user-owned content:
- `.md` files for documents
- `.svg` files for vector assets
- ordinary image files and other explicitly user-created assets

**Never create persistent application-managed state inside a workspace.** No hidden app directory, project-local database, index, thumbnail cache, settings file, AI history, provider credential, terminal log, persistent lock, autosave, recovery, or staging file may be required or automatically created there. Users must never need an application-specific `.gitignore` entry.

Store app-owned data in platform-standard locations outside the workspace:
- Durable preferences and workspace registry: macOS Application Support (or the app sandbox container equivalent).
- Per-workspace derived indexes and metadata: an app-owned subdirectory in Application Support, keyed by an external workspace identity.
- Regenerable caches: macOS Caches.
- Temporary staging: app-owned/system temporary storage.
- Logs: macOS Logs / unified logging, with sensitive content excluded by default.
- Provider credentials: macOS Keychain.

Document and asset files in the workspace remain the sole source of truth. Indexes, thumbnails, caches, and app metadata are derived and rebuildable. Do not store workspace identity markers in repositories. If a moved/cloned workspace cannot be confidently matched to an external registry entry, ask the user to relink it and rebuild derived state.

Saving must be crash-safe and must not leave persistent app-managed artifacts in the repository. Prefer coordinated/atomic replacement APIs and test their behavior. If a filesystem operation requires a transient same-directory swap file, it must be short-lived, cleaned on all outcomes and at startup after crashes, and must never become persistent state or require an ignore rule. Detect external changes before replacement and never silently overwrite newer content.

See ADR-004 for the binding decision, storage taxonomy, relocation behavior, crash recovery requirements, and validation plan.

## 5. Document model and source preservation

The editor needs a structured internal representation, but Markdown remains the persistence format.

Requirements:
- Define the exact Markdown dialect.
- Preserve source spans/trivia or equivalent untouched source segments.
- Use deterministic serialization.
- Avoid rewriting unchanged blocks.
- Keep unknown syntax as opaque source nodes.
- Detect external file changes and avoid overwriting them silently.
- Maintain stable block identifiers only in app metadata unless a portable standard mechanism is agreed.

Do not assume a generic AST serializer automatically guarantees lossless round-tripping. Prove this with fixtures and property-based tests.

## 6. Diagram architecture

### Mermaid
- Parse supported syntax into a semantic graph model.
- Maintain source for unsupported constructs.
- Generate only syntax supported by the declared compatibility profile.
- Validate generated source with the selected Mermaid version and GitHub compatibility tests.
- Keep layout metadata separate unless standard Mermaid can represent it.

### SVG
- Treat SVG as untrusted input.
- Sanitize scripts, event handlers, external references, and unsafe constructs.
- Preserve original source for unsupported features.
- Visual editing must not destroy unknown SVG structures.
- Store as standalone `.svg` files referenced from Markdown.

## 7. AI architecture

Define a provider interface independent of any one model vendor.

Core concepts:
- Provider adapter
- Model capability descriptor
- Task router
- Context builder
- Agent runtime
- Skill registry
- Typed tool registry
- Permission and confirmation policy
- Structured change-set output
- Validation and rollback

AI must manipulate documents through typed operations whenever possible, not by directly rewriting arbitrary Markdown strings.

### Local AI on macOS
Investigate:
- Apple Foundation Models framework availability and capabilities.
- MLX and Core ML options for other local models.
- Model readiness, device compatibility, memory constraints, and offline behavior.
- Swift bridge boundary if the main app uses another language.

Do not assume Apple Intelligence is available on every Mac or for every language/region. Feature-detect at runtime and provide graceful alternatives.

## 8. Security boundaries

- API keys in macOS Keychain.
- No secrets in project files or logs.
- Workspace-scoped filesystem permissions.
- Explicit remote transmission consent.
- SVG and imported document sanitization.
- Tool execution allowlists and confirmation policies.
- Protect against prompt injection in imported files and external content.
- Treat all model outputs as untrusted until validated.

## 9. Performance boundaries

- Never block the main UI thread for parsing large files, indexing, AI, or diagram validation.
- Use incremental parsing and rendering where appropriate.
- Debounce background work without delaying visible user input.
- Establish representative benchmark fixtures.
- Profile memory and rendering for large documents and diagrams.

## 10. Required architecture spikes

1. Native shell and windowing.
2. Markdown lossless round-trip.
3. Rich text editor integration.
4. Mermaid visual editor and serializer.
5. SVG editing/sanitization.
6. Apple Foundation Models bridge.
7. Cross-platform contract strategy.
8. Git external-change and conflict handling.

## 11. Integrated terminal subsystem

The integrated terminal is a first-class subsystem.

### Required architecture
- PTY process/session manager.
- Terminal emulator renderer with xterm-compatible behavior.
- Shell/environment discovery and launch.
- Session lifecycle manager.
- Resize and input/output transport.
- Workspace working-directory integration.
- Launch profile registry.
- Security/approval boundary for AI-triggered shell commands.

### macOS implementation
Evaluate native PTY/process APIs and a mature terminal emulation engine. The UI may use a specialized terminal rendering surface if a native text view cannot correctly support full-screen TUIs and terminal control sequences. The surrounding panel/window/session management should remain native.

### Interoperability
Terminal processes are external writers to workspace files. The workspace service must coordinate file watching, document dirty state, external modification detection, and conflict resolution. Do not assume the built-in editor is the only writer.

### Security
A terminal is intentionally powerful because it runs commands as the user. It must not be sandboxed cosmetically or described as harmless. Keep shell execution separate from built-in AI tools and require explicit approval for AI-initiated commands by default.

### Portability
Define platform-neutral terminal session and launch-profile contracts. Implement OS-specific PTY/process handling per platform. Web may offer a different remote/container terminal capability later; do not assume local browser shell access.
