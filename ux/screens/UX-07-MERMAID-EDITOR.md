# UX-07: Mermaid Visual Editor

## Purpose
Allow users to create and modify supported semantic diagrams through direct manipulation while storing standard Mermaid source.

## Initial scope
Flowcharts first. Other diagram types follow only after interaction and serialization contracts are validated.

## User experience
- Open as an embedded editor or focused diagram workspace.
- Canvas with pan/zoom and fit-to-content.
- Node insertion through toolbar, contextual menu, or keyboard.
- Connect nodes by dragging connectors.
- Edit labels inline.
- Change supported shape, direction, and style through inspector.
- Multi-select, align, distribute, duplicate, delete, and group only where semantics permit.
- Diagram outline/list alternative for accessibility.
- Validation feedback should identify the relevant object and offer a repair path.

## Semantic integrity
- The internal model represents Mermaid concepts, not just arbitrary canvas coordinates.
- Layout coordinates may be editor metadata only if they are not required for rendering in GitHub.
- Do not serialize unsupported visual semantics into nonstandard Mermaid extensions.
- If a requested visual layout cannot be represented by Mermaid, offer SVG conversion explicitly rather than silently changing formats.

## Acceptance criteria
- User can create a basic flowchart without source editing.
- Saved source is a valid standard Mermaid fenced block.
- GitHub-compatible rendering is validated.
- Reopen/edit round-trip retains graph meaning.
- Unsupported source is preserved and never silently replaced.
