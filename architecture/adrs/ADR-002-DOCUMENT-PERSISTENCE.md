# ADR-002: Document Persistence and Markdown Round-Tripping

- Status: Proposed
- Date: 2026-12-05

## Context
Markdown is the source of truth, but the editor needs a rich structured model. A naive parse/edit/serialize pipeline can destroy unsupported syntax or create noisy Git diffs.

## Proposed direction
Use a structured editing model with lossless source preservation. Define an explicit Markdown compatibility profile. Preserve unknown syntax as opaque nodes/source segments. Serialize deterministically and avoid rewriting unchanged content.

## Requirements
- Standard Markdown constructs only in the portable core.
- Mermaid uses standard fenced blocks.
- SVG is stored as a separate asset referenced by a relative Markdown image link.
- No mandatory custom tags.
- Unsupported syntax must survive open/save.
- External file changes must be detected before save.

## Consequences
- More complex parser/serializer.
- Need robust fixture and property-based testing.
- Must define conflict resolution.
- Some rich editor features may need to be excluded if they cannot be represented portably.

## Validation
Create fixtures covering CommonMark/GFM, tables, task lists, nested lists, code fences, HTML blocks, Mermaid, images, links, Unicode, and unknown extensions. Verify semantic and source preservation.
