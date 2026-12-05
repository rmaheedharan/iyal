# UX-04: Document Editor

## Purpose
Provide a professional rich-document editing experience whose source of truth is portable Markdown.

## Core behavior
- Rendered WYSIWYG editing; source syntax hidden by default.
- Native-feeling text selection, caret movement, clipboard, undo/redo, and keyboard shortcuts.
- Contextual formatting controls plus discoverable menu commands.
- Document outline synchronized with headings.
- Images stored as ordinary assets and referenced relatively.
- Mermaid fences rendered as interactive diagram objects when supported.
- SVG images previewed inline and opened in visual editor when editable.
- Code blocks remain visibly distinct and support language selection/copy.

## Supported baseline
Paragraphs, headings, bold, italic, strikethrough, links, ordered/unordered/task lists, blockquotes, code blocks, horizontal rules, tables, images, Mermaid fences, SVG references.

## Source preservation
- Maintain source ranges or equivalent preservation metadata for unsupported constructs.
- Do not normalize or rewrite unrelated source unnecessarily.
- If a construct cannot be edited safely, preserve it and show a safe fallback.
- Warn before any operation that would require lossy conversion.

## Acceptance criteria
- Normal editing never exposes Markdown syntax.
- Saving and reopening preserves supported content.
- Unsupported syntax survives open/save without semantic loss.
- Undo/redo covers formatting, insertion, deletion, and AI changes.
- No focus loss after toolbar/menu operations.
