# UX-09: AI Assistant and Agent Workspace

## Purpose
Make AI a contextual collaborator that can understand and operate on the current document and diagrams.

## Context scopes
- Current selection
- Current block
- Current diagram
- Current document
- Selected project files
- Explicitly approved workspace scope

The active scope must be visible and changeable.

## Interactions
- Ask a question about selected content.
- Rewrite or expand selected content.
- Draft a section.
- Generate or modify a diagram.
- Review consistency across document sections.
- Invoke named skills/agents.
- Inspect agent plan and tool activity when useful.

## Trust model
- Read-only analysis can run without modifying the document.
- Content changes produce a previewable change set.
- Destructive filesystem operations require explicit confirmation.
- Remote provider transmission is disclosed before first use and according to user privacy settings.
- Agent tool access is scoped and auditable.

## Acceptance criteria
- AI never silently overwrites a document.
- User can inspect scope and provider.
- Multi-block changes can be selectively accepted/rejected.
- Failed AI operations leave the document unchanged.
- User can undo an accepted AI change.
