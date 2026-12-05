# UX-03: Main Workspace

## Purpose
Provide a calm, high-quality environment for navigating projects, editing documents, designing diagrams, and invoking AI.

## Layout
- Native macOS window and title bar.
- Leading sidebar: workspace navigation, folders, recent/pinned documents, optional outline.
- Main canvas: active document or diagram.
- Optional trailing inspector.
- Optional AI workspace.
- Native toolbar with only frequent actions.
- Standard menu bar for application commands.

## Behavior
- Sidebar and inspector visibility are independently controlled where feasible.
- Resizing must preserve a useful minimum document canvas.
- Tabs or document switching must preserve selection and scroll position.
- Window restoration must reopen the prior workspace safely.
- Focus mode hides nonessential chrome without hiding critical status or recovery information.

## Acceptance criteria
- Main canvas remains visually dominant.
- Sidebar does not become a second competing content canvas.
- No essential action is available only through an undiscoverable gesture.
- Window resizing and full-screen work correctly.
- Keyboard focus is predictable and restorable.
