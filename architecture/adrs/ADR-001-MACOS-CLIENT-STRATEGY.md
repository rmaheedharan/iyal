# ADR-001: macOS Client Strategy

- Status: Proposed
- Decision owner: Product/architecture
- Date: 2026-12-05

## Context
The product must feel genuinely native on macOS, while future web and Windows clients should reuse product behavior and domain contracts.

## Options
1. SwiftUI/AppKit native Mac client.
2. Tauri + web frontend.
3. Electron + web frontend.
4. Hybrid native shell with embedded web editing surfaces.

## Proposed direction
Prototype SwiftUI/AppKit as the macOS shell and native application layer. Evaluate specialized embedded surfaces only where they materially improve rich text or diagram editing. Keep domain models, serialization, AI tool contracts, and conformance tests independent of the shell.

## Rationale
Native menus, window behavior, accessibility, file handling, and Apple model integration are central product requirements. A shared UI framework should not compromise these.

## Consequences
- More platform-specific UI implementation.
- Need explicit cross-platform domain contracts.
- Need to evaluate language/runtime boundaries carefully.
- Must avoid duplicating business logic in the native client.
- Decision must be revisited after a vertical-slice prototype.

## Validation
Build a small prototype with native window/sidebar/toolbar, rich text surface, and one diagram surface. Compare native feel, performance, accessibility, and implementation complexity.
