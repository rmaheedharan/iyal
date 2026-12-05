# Screen Inventory and Specification Checklist

Every screen must have a dedicated specification using `SCREEN_SPEC_TEMPLATE.md`.

| ID | Screen | Priority | Main outcomes |
|---|---|---:|---|
| UX-01 | First launch and onboarding | P0 | Understand product, choose workspace, configure AI/privacy |
| UX-02 | Home / recents | P0 | Resume work, create document, open workspace |
| UX-03 | Main workspace | P0 | Navigate files and work across documents |
| UX-04 | Document editor | P0 | Create and edit rich Markdown-backed content |
| UX-05 | Document outline | P0 | Navigate and reorganize sections |
| UX-06 | Insert menu / command palette | P0 | Discover and invoke actions |
| UX-07 | Mermaid flowchart editor | P0 | Create and edit a semantic flowchart visually |
| UX-08 | Diagram inspector | P0 | Edit selected semantic object properties |
| UX-09 | AI assistant | P0 | Ask contextual questions and request changes |
| UX-10 | AI change review | P0 | Inspect, accept, reject, and undo changes |
| UX-11 | SVG editor | P1 | Create and modify basic vector content |
| UX-12 | Provider and model settings | P0 | Configure local/cloud providers and privacy |
| UX-13 | Asset browser | P1 | Find and manage project assets |
| UX-14 | Search | P1 | Search files and document contents |
| UX-15 | Git status / commit | P1 | Review and commit local changes |
| UX-16 | Export | P1 | Export PDF/DOCX and validate Markdown |
| UX-17 | Recovery and conflict resolution | P0 | Recover unsaved work and resolve external changes |
| UX-18 | Preferences | P1 | Appearance, shortcuts, behavior, accessibility |

## Required screen states

For every screen, document:
- Initial/empty state
- Normal populated state
- Hover and focus
- Selection
- Loading/progress
- Error
- Disabled/permission denied
- Narrow window
- Large window
- Keyboard-only use
- VoiceOver behavior
- Reduced motion behavior

| UX-19 | Integrated terminal | P0 | Run interactive shells and external AI TUIs in the active workspace |
