# Technology Strategy and Evaluation

**Status:** Candidate direction; choices become binding only through accepted ADRs  
**Decision rule:** Prefer the simplest proven technology that satisfies native UX, file correctness, security, accessibility and maintainability

## 1. Technology principles

1. Native macOS behavior is a product requirement.
2. Use established platform frameworks before adding dependencies.
3. Prefer mature, actively maintained components for complex subsystems such as terminal emulation.
4. Keep dependencies replaceable behind narrow adapters.
5. Pin third-party versions and commit lockfiles.
6. Record license, maintenance, security, transitive dependencies, binary size and update policy before adoption.
7. Do not select technology from a demo alone; validate with real product workflows and automated tests.
8. Do not prematurely share UI code across macOS, web and Windows.
9. Do not let a package's model become the proprietary document format.
10. Re-evaluate material choices when platform requirements or upstream support changes.

## 2. Proposed candidate stack

| Concern | Candidate direction | Confidence | Decision method |
|---|---|---:|---|
| macOS app shell | SwiftUI + AppKit | High | Shell prototype; native menu/window/focus/accessibility |
| Language | Swift | High | Supported stable toolchain and concurrency checks |
| Build/project | Xcode project with local Swift packages | Medium-high | Keep first setup understandable |
| Document format | Markdown with declared GFM-oriented profile | High | Golden fixtures and GitHub rendering checks |
| Markdown parser | `swift-markdown` candidate | Medium | Parser/analysis dependency; not assumed lossless serializer |
| Source preservation | Custom source-aware representation and edit operations | High | Byte/semantic round-trip and minimal-diff tests |
| Rich editor | TextKit 2/AppKit vs structured editor in WKWebView | Open | Identical task prototypes and scorecard |
| Mermaid rendering | Pinned Mermaid JS in restricted WKWebView | Medium | Compatibility, sandboxing and security checks |
| Mermaid editing | Domain model for first supported diagram subset | High | Flowchart vertical slice; preserve unhandled constructs |
| SVG handling | Native XML parsing/sanitization + candidate native canvas | Medium | Security corpus, preservation, editing prototype |
| Terminal | SwiftTerm vs xterm.js surface + native PTY | Open | TUI conformance and performance tests |
| Search/index | SQLite FTS5 in Application Support | Medium-high | Rebuildability, migration and benchmarks |
| Workspace I/O | Foundation file APIs, NSFileCoordinator and watchers as appropriate | High | External writer, crash and race tests |
| Git | Git CLI adapter initially | Medium-high | Hooks/config/credentials and safe execution tests |
| AI transport | Provider adapters over URLSession or approved SDKs | Medium | Contract tests and provider-specific capabilities |
| AI structured output | Typed Swift models + schema validation | High | Reject malformed or unauthorized operations |
| Credentials | macOS Keychain | High | Security review and redaction checks |
| UI automation | XCTest/XCUITest | High | Native interaction and acceptance suites |
| Unit testing | Swift Testing and/or XCTest | High | One consistent convention per test layer |
| CI | macOS runner, protected branch and required checks | High | Enforce same canonical gate locally and in CI |

Confidence reflects direction, not a substitute for an accepted ADR.

## 3. Native application shell

Use SwiftUI and AppKit together. The shell should own app lifecycle, workspace/document windows, native menu bar and commands, toolbars, sidebar and inspector, file/folder selection, window restoration, full-screen behavior, keyboard routing, focus and accessibility.

Use AppKit directly where SwiftUI does not provide sufficiently reliable control over native behavior. Do not build a custom imitation of standard Mac controls.

The editor, diagram canvas and terminal may be embedded/specialized surfaces, but their surrounding behavior must feel integrated rather than like separate web apps.

## 4. Markdown engine

### 4.1 Compatibility profile

Declare a written Markdown profile. Start with CommonMark plus required GitHub Flavored Markdown constructs:
- Headings, paragraphs, emphasis
- Lists and nested lists
- Blockquotes
- Tables
- Fenced code blocks
- Mermaid fenced blocks
- Links and images
- Task lists
- Inline code and code blocks
- Escapes and entities

Do not add non-portable syntax merely because it is easy to implement.

### 4.2 Parser strategy

`swift-markdown` is a candidate because it parses/builds/analyzes Markdown and is based on cmark-gfm. However, an AST parse/build cycle alone is not accepted as proof of lossless round-trip behavior.

Implement a source-aware layer that retains:
- Original source text/bytes
- Parsed semantic structure
- Source spans and offsets with a clearly defined encoding model
- Original trivia/whitespace where relevant
- Opaque source segments for unsupported syntax
- Stable in-memory identity for the current editing session

Apply minimal, explicit edits to source ranges or serialize only changed structures. Do not normalize the whole document after every keystroke.

### 4.3 Required proof

The spike must demonstrate:
- Parse → no-op serialize is byte-identical for the fixture corpus, or document narrowly unavoidable canonicalization and obtain approval.
- Edit one paragraph → unchanged neighboring blocks remain text-identical.
- Unknown extensions remain untouched.
- Unicode, emoji, CJK, combining characters and CRLF/LF are handled correctly.
- Images and links preserve relative paths.
- Mermaid fenced blocks preserve source.
- Large documents remain responsive.

If byte-identical no-op behavior is impossible for a construct, preserve its original source slice and explain how edits are constrained.

## 5. Rich editing surface

Prototype both options against the same tasks.

### Option A — TextKit 2 / AppKit
Evaluate native selection/insertion, rich inline/block formatting, tables/embeds/code, custom layout, undo/redo, VoiceOver and keyboard access, large-document performance, and mapping between visible formatting and source-preserving Markdown operations.

### Option B — Structured editor in WKWebView
Evaluate structured document model, editing and selection fidelity, native keyboard integration, drag/drop and pasteboard, accessibility/focus, context menus and spellcheck, memory/render performance, serialization/source preservation, security boundary and bridge complexity.

Use a fixed task script and score both. Do not select based on the prettiest prototype. Explain how the selected surface meets the native-quality bar and avoids becoming a disconnected web app.

## 6. Mermaid

Use Mermaid source in Markdown fenced blocks as the portable representation.

Recommended approach:
1. Pin a known Mermaid renderer version.
2. Render in an isolated/restricted surface with strict security settings.
3. Add an explicit compatibility profile and GitHub rendering fixtures.
4. Implement semantic editing for one diagram family first: flowcharts.
5. Generate Mermaid source from the app's flowchart model.
6. Preserve unknown or unsupported source without destructive parsing.
7. Add diagram families only after the first is stable.

Do not assume Mermaid has a stable public AST contract suitable for round-trip visual editing. Verify current parser APIs and licensing; if they are not adequate, implement a deliberately limited first-party flowchart model and retain original source outside that supported subset.

## 7. SVG

SVG is both a document format and an untrusted input surface.

Required safeguards:
- Disallow scripts, event-handler attributes and unsafe active content.
- Block or explicitly control external resource references.
- Use a documented allowlist/validation policy for editable constructs.
- Preserve original source for unsupported or unknown elements.
- Avoid silently removing definitions, styles, namespaces, transforms or metadata.
- Do not resolve external links or load external resources without explicit safe policy.
- Test entity handling, malformed XML, oversized files and deeply nested content.

The visual editor must be backed by a structured representation that can round-trip supported SVG constructs while retaining unmodified source for unsupported constructs.

## 8. Terminal

Build a genuine local PTY-backed terminal. Evaluate:
- SwiftTerm's current AppKit terminal frontend and emulator core.
- xterm.js embedded in WKWebView with a native PTY/process backend.
- An alternative only if it offers demonstrably better maintenance, compatibility and integration.

A candidate must pass shell prompt/input/output, ANSI color and Unicode, cursor movement/screen clearing, alternate screen, resize, `vim`-like screen behavior, deterministic full-screen TUI, Ctrl-C/Ctrl-D/signals, copy/paste, search, scrollback, keyboard focus, multiple sessions and high-volume output without freezing the app.

The PTY process manager and terminal emulator are separate components. Never mistake a visual terminal widget for a PTY backend.

## 9. Workspace and file I/O

All content operations go through a `WorkspaceAccess` boundary. No feature writes documents independently.

Responsibilities: path validation, workspace scoping, file coordination, external-change detection, file fingerprints, conflict detection/resolution, verified atomic replacement, watcher lifecycle, security-scoped bookmarks, and clear error mapping.

The app must not promise atomicity on a filesystem until the save strategy is tested there. Never silently overwrite newer external content.

## 10. App-managed data and search

- Workspace registry and preferences: outside workspaces.
- SQLite FTS5 and derived metadata: Application Support.
- Thumbnails/regenerable caches: Caches.
- Temporary conversion/staging: app-owned/system temporary storage.
- Credentials: Keychain.
- Logs: no document bodies, secrets or sensitive prompts by default.
- Search indexes: disposable and rebuildable from source files.

A cache/index failure must not make source documents unreadable.

## 11. AI architecture

### 11.1 Provider model

Create a provider-neutral protocol with provider/model identifiers, context limits, capability flags, structured output/tool calling, streaming, image/file input where supported, local/remote classification, privacy/data-transmission descriptor, cancellation/timeouts and normalized errors/rate limits.

Implement provider adapters incrementally. Candidate providers include OpenAI, Anthropic, Gemini, Azure-hosted models, Ollama/local runtimes and OpenAI-compatible endpoints. Validate current API capabilities and terms before implementation.

### 11.2 On-device models

Implement Apple Foundation Models as an optional adapter after runtime availability checks. Check OS/device/language/feature availability and actual capabilities. Do not silently route a local-model request to a remote provider.

Keep an adapter boundary so MLX/Core ML/local runtime options can be added without changing the agent or document model.

### 11.3 Tool safety and change sets

AI tools are typed operations, for example insert block, replace selected text, update heading, add link/image, create Mermaid flowchart, modify a supported node/edge, and create supported SVG primitives.

Each operation includes target scope, preconditions, expected source version/hash, arguments and validation requirements.

Workflow:
1. Build context from selected scope.
2. Request structured operations.
3. Validate schema and target references.
4. Apply to an isolated draft.
5. Parse/validate the draft.
6. Show human-readable diff/preview.
7. Let the user accept/reject.
8. Persist accepted changes with conflict checks.
9. Support undo/recovery.

Model output is untrusted until validated.

## 12. Git integration

Use a dedicated `GitService` boundary. Git CLI is the initial candidate because it preserves user Git configuration, hooks and credential helpers. However:
- Discover the Git executable explicitly; GUI apps may have a different PATH than shells.
- Execute arguments without shell interpolation.
- Respect repository configuration and user consent.
- Do not rewrite `.gitignore`.
- Do not add global Git excludes.
- Never hide app-generated files from cleanliness tests.
- Keep Git metadata under the normal `.git` directory managed by Git.

## 13. Build and test system

Candidate stack: Xcode and Swift Package Manager; Swift unit/component tests; XCUITest for native UI acceptance; scripted integration harnesses for Git/filesystem/PTY; deterministic fake provider and fake TUI for commit tests; screenshot capture and visual regression for critical UI states; macOS CI runners with protected branches.

Minimum macOS version and Xcode/Swift toolchain are open decisions and must be settled before production code. Do not target the newest OS blindly if the audience requires broader support.

## 14. Dependency approval checklist

Before adding a dependency, record purpose and platform API alternative, upstream, license/notices, release cadence/maintenance, security advisories, transitive dependency graph, minimum OS/toolchain, bundle size, accessibility impact, data/network behavior, replacement strategy and upgrade policy.

## 15. Technical references

Current reference set to re-check when making decisions (reviewed 2026-12-05):
- Apple AppKit: https://developer.apple.com/documentation/appkit
- SwiftUI: https://developer.apple.com/documentation/swiftui/
- SwiftUI/AppKit integration: https://developer.apple.com/documentation/swiftui/appkit-integration
- Apple HIG — Designing for macOS: https://developer.apple.com/design/human-interface-guidelines/designing-for-macos/
- Apple Foundation Models: https://developer.apple.com/documentation/FoundationModels/
- Apple coordinated filesystem access: https://developer.apple.com/documentation/Foundation/improving-performance-and-stability-when-accessing-the-file-system
- Swift Markdown: https://github.com/swiftlang/swift-markdown
- Mermaid usage/security: https://mermaid.js.org/config/usage
- GitHub diagram compatibility: https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/creating-diagrams
- SwiftTerm: https://github.com/migueldeicaza/SwiftTerm
- xterm.js: https://github.com/xtermjs/xterm.js
- xterm.js docs: https://xtermjs.org/docs/

Upstream status, APIs and supported platforms change. Re-check them when creating each ADR; this list is not a permanent guarantee.
