# Proposed Repository Structure

**Status:** Proposed starting point  
**Principle:** One product repository, a native macOS application, a small set of stable internal modules, and source-controlled specifications

## 1. Proposed layout

```text
visual-documentation/
├── README.md
├── CONTRIBUTING.md
├── LICENSE
├── NOTICE.md
├── product-spec/
│   ├── README.md
│   ├── product/
│   ├── ux/
│   ├── design-system/
│   ├── architecture/
│   │   └── adrs/
│   ├── acceptance/
│   ├── qa/
│   ├── automation/
│   ├── agents/
│   └── implementation/
├── VisualDocumentation.xcodeproj/
├── Apps/
│   └── macOS/
│       ├── Sources/VisualDocumentationApp/
│       ├── Resources/
│       └── Configuration/
├── Packages/
│   ├── AppDomain/
│   ├── WorkspaceAccess/
│   ├── DocumentEngine/
│   ├── DiagramEngine/
│   ├── AIOrchestration/
│   ├── TerminalEngine/
│   ├── AppInfrastructure/
│   └── DesignSystem/
├── Tests/
│   ├── Fixtures/{Markdown,Mermaid,SVG,AI,Terminal,Git}/
│   ├── Acceptance/
│   ├── Integration/
│   ├── Performance/
│   └── Security/
├── scripts/
│   ├── quality-gate
│   ├── validate-specs
│   ├── install-hooks
│   ├── generate-test-mapping
│   └── dev-environment-check
├── .githooks/
│   └── pre-commit
├── .github/workflows/
├── docs/
│   ├── architecture/
│   ├── decisions/
│   ├── development/
│   └── release/
└── tooling/
    ├── fixtures/
    └── configuration/
```

This is a logical target, not a mandate to create empty directories at bootstrap. Create a directory when real implementation or testing needs it.

## 2. Module responsibilities

### `AppDomain`
Platform-independent identifiers, value types, command contracts, errors and cross-feature domain types. Must not depend on SwiftUI, AppKit, WebKit, filesystem APIs, providers or terminal processes.

### `WorkspaceAccess`
Workspace roots, file reads/writes, file coordination, external-change detection, workspace security scope, file watching, safe save and conflict services. All features use this boundary rather than ad hoc filesystem writes.

### `DocumentEngine`
Markdown parsing, source-aware representation, edit operations, serialization, block identity during an editing session, document validation, round-trip behavior and compatibility profile.

### `DiagramEngine`
Mermaid semantic model and serializer, render adapter contract, SVG source model, sanitization, SVG edit operations and diagram validation. Keep Mermaid and SVG subdomains separate internally if needed; do not split packages until boundaries are real.

### `AIOrchestration`
Provider contracts, capability descriptors, context construction, tool schemas, agent runtime, skill loading, permission decisions, structured change sets and validation. Provider secrets use a credential abstraction backed by Keychain.

### `TerminalEngine`
PTY lifecycle, terminal session model, shell discovery, environment construction, resize/input/output, launch profiles, process exit and approval boundary. Terminal renderer is replaceable.

### `AppInfrastructure`
Preferences, external workspace registry, SQLite FTS index, cache management, diagnostics, logging, feature availability and platform adapters. It must never store app state in a user workspace.

### `DesignSystem`
Shared app-level visual tokens and reusable native controls. Prefer native controls unless a reusable pattern adds real value. Do not wrap every native control without need.

## 3. Dependency direction

```text
Apps/macOS
   ├── AppDomain
   ├── WorkspaceAccess
   ├── DocumentEngine
   ├── DiagramEngine
   ├── AIOrchestration
   ├── TerminalEngine
   ├── AppInfrastructure
   └── DesignSystem

Feature modules may depend on AppDomain.
AppInfrastructure implements interfaces declared by domain/service modules.
AppDomain does not depend on infrastructure or UI.
WorkspaceAccess does not depend on editor UI.
AIOrchestration does not directly mutate workspace files; it produces validated operations/change sets.
TerminalEngine does not depend on AIOrchestration; the app supplies any approval/launch contract.
```

No cyclic dependencies. Put the smallest stable shared contract in `AppDomain` or a dedicated contract target.

## 4. Test placement

- Unit tests live beside package modules or in package test targets.
- Cross-module tests live under `Tests/Integration`.
- User-visible acceptance tests live under `Tests/Acceptance`.
- Shared golden fixtures live under `Tests/Fixtures`.
- Performance tests use representative fixture sizes and explicit thresholds.
- Security fixtures are committed only when safe and legally appropriate.

Each test maps to stable acceptance or engineering IDs. Test names should include or be discoverable through those IDs.

## 5. Build artifact hygiene

- Place Xcode DerivedData outside the repository.
- Place local test reports and transient output in temporary or app-owned developer data outside the repository.
- Never commit caches, build output, generated indexes, secrets or user documents.
- Source-controlled fixtures, intentionally generated product source and approved golden screenshots are not caches.
- Do not use global Git excludes to mask repository pollution.
- Runtime app code must obey ADR-004; developer tooling should also avoid noisy generated output in the source tree by default.

## 6. Initial bootstrap scope

For M0, create only:
- Xcode project and macOS app target
- One or two real Swift packages to prove module boundaries
- README and contribution instructions
- Product specification copy or submodule strategy (choose one and document it)
- Test fixture layout
- Canonical quality gate and specification validator
- Git hook installer and CI workflow

Do not create every future package as an empty shell.
