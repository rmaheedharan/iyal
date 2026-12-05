# IYAL — Product Vision

## Working description

**Product name:** IYAL (இயல்)

An AI-native visual documentation workspace where people write naturally, design visually, and use AI collaborators—while retaining ownership of portable, standards-based files.

## Product promise

**Think in ideas, documents, and diagrams. Never think in Markdown, Mermaid, or SVG syntax.**

The product should combine the clarity and polish of a first-class Mac productivity app with the expressive power of technical documentation tools.

## Design doctrine

**Native by default. Better by design. Exceptional by execution.**

1. Adopt established macOS patterns when they serve the user well.
2. Improve a native pattern only when a real product workflow exposes a limitation.
3. Preserve platform conventions: menus, keyboard behavior, window management, accessibility, file operations, drag and drop, and system appearance.
4. Do not introduce novelty for novelty's sake.
5. Keep the interaction model portable even when platform-specific presentation differs.

## Product principles

### User-facing principles
- WYSIWYG first: users manipulate rendered content, not source syntax.
- Direct manipulation: diagrams and document objects are selected and edited visually.
- Progressive disclosure: simple actions are obvious; advanced controls appear contextually.
- Reversible actions: meaningful edits are undoable and AI changes are reviewable.
- Local ownership: users own their files and can work offline.
- Trustworthy AI: no silent destructive edits or unexpected external data transfer.
- Accessible by design: keyboard, VoiceOver, contrast, focus, and reduced motion are first-class.
- Craft matters: typography, spacing, animation, responsiveness, and details receive deliberate attention.

### Technical principles
- Standards-based persistence, not proprietary document files.
- Deterministic serialization and meaningful Git diffs.
- Explicit capability boundaries for Markdown, Mermaid, and SVG.
- Preserve unsupported source rather than damaging it.
- Separate platform UI from shared domain models and contracts.
- AI operates through typed tools and validated document operations, not arbitrary string mutation as its primary mechanism.

## Target users

Initial focus:
- Software engineers
- Solution and software architects
- Technical leads
- Technical writers
- Product and operations professionals creating structured documentation

Broader ambition:
- Anyone who creates professional documents and wants visual composition and AI assistance without learning markup languages.

## Differentiation

The product is not simply a Markdown editor with an AI chat panel. Its differentiation is the integrated experience of:
- Professional rich-document editing
- Semantic visual diagram editing
- Freeform SVG authoring
- Context-aware AI agents and skills
- Local-first files and Git-friendly workflows
- Native-feeling desktop UX

## Success statement

A first-time user can create a polished document and a useful diagram without knowing Markdown, Mermaid, or SVG, and can later open the resulting files in ordinary tools without losing the core content.
