# Platform Strategy

## Principle

Build the reference experience on macOS first, but define behavior and domain contracts independently from platform presentation.

## macOS
- Native SwiftUI/AppKit shell is the preferred prototype direction.
- Use native menus, file dialogs, window behavior, accessibility, and system appearance.
- Evaluate native vs embedded editing surfaces based on real UX prototypes.
- Integrate Apple-specific local model APIs through an isolated adapter.

## Web
- Reproduce information architecture, document interactions, diagram behavior, and AI contracts.
- Adapt browser-specific file access, menus, keyboard conventions, and window behavior.
- Do not force macOS-only visual conventions into the browser.

## Windows
- Preserve core interaction contracts while adopting Windows conventions.
- Evaluate WinUI/native shell versus Tauri/Electron using measured UX, performance, maintenance, and accessibility criteria.
- Avoid choosing Electron solely for familiarity or Tauri solely for bundle size.

## Shared conformance
Maintain platform-neutral test cases for:
- Document operations
- Markdown serialization
- Diagram semantic operations
- AI tool schemas
- Change-set acceptance/undo
- Keyboard command intent
- Accessibility requirements

Platform clients may differ in presentation, not in the meaning of core operations.
