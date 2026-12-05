# UX-10: AI Change Review

## Purpose
Make agentic document modification trustworthy and controllable.

## Change set model
An AI operation produces a structured proposal:
- Target document and blocks
- Proposed operations
- Rationale/summary
- Validation results
- Source/provider metadata
- Reversibility information

## UX
- Show concise summary first.
- Allow per-block or per-operation review.
- Highlight additions, removals, and modifications.
- Show diagram changes visually where possible.
- Accept all, accept selected, reject, or ask AI to revise.
- Preserve original content until acceptance.
- On acceptance, create one logical undo unit where feasible.

## Acceptance criteria
- User can identify exactly what will change.
- Rejected proposals do not mutate source.
- Partial acceptance is supported for independent changes.
- Undo restores the exact pre-acceptance state.
- Validation failures are visible and cannot be mistaken for success.
