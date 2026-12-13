# spec/ -- machine-readable specification layer

Decision D-02 (ACCEPTED): the current prose spec set is the baseline. Requirement IDs are **sidecar metadata**. The wording of `product/PRODUCT_REQUIREMENTS.md` is never changed to add IDs.

| File | Owner | Purpose |
|---|---|---|
| `requirements.toml` | Kaviya | One `[[requirement]]` per normative requirement (M0-14) |
| `acceptance.toml` | Iniya | AC and ENG criteria. The AC -> requirement link lives **only** in its `requirement_ids` field |
| `crosswalk-ac-to-req.md` | Kaviya | Hand-off table for Iniya; not a source of truth |

## requirements.toml fields

`id`, `kind`, `title` (derived from the source text, truncated; not normative), `priority` (P0/P1/P2 copied from the PRD tag; `unspecified` when the source bullet has no tag), `source = { file, anchor, line, line_end? }`, `text_sha256`, `status` (`active` | `retired` | `superseded`; `superseded` needs `superseded_by`), `release` (`TBD` until R1/R2/R3 are defined), `milestone` (extra, proposed, from M0-01 Appendix A; not approved scope), `td_refs`, `notes`.

`anchor` is `<h2-slug>/<h3-slug>` of the enclosing headings (GitHub-style slugs). It is informational; `file` + `line` are authoritative.

## Requirement text hash

`text_sha256` identifies the exact approved wording of one requirement. Rule (the single canonical rule, shared with `acceptance.toml`):

1. Take lines `source.line` through `source.line_end` (1-based, inclusive; `line_end` defaults to `line`) of `source.file`, read as UTF-8.
2. Strip trailing whitespace (spaces, tabs, `\r`) from each line. Leading whitespace and the bullet marker (`- P0: `) are kept.
3. Join the lines with `\n`. No trailing newline.
4. Encode as UTF-8 and compute SHA-256; store lowercase hex.

Independent check (shell): `sed -n 62p product/PRODUCT_REQUIREMENTS.md | sed 's/[ \t\r]*$//' | tr -d '\n' | sha256sum`.

Consequences: any wording change to a requirement line changes its hash (V-SPC-001 then needs an approval entry). Inserting or deleting lines above a requirement moves it and breaks `line`; that is a mechanical catalogue update, not a wording change, but the validator will flag it until `source.line` is updated and the hash re-verified.

## Helper

`tooling/spec/hash_requirements.py` (HELPER, Arul may replace). `python3 tooling/spec/hash_requirements.py` checks hashes, duplicate IDs and the PRD priority-tag scan (V-REQ-003); `--write` recomputes hashes in place. Hashes are never typed by hand.

## Scope notes

- IDs follow M0-01 Appendix A (`FR-WS`, `FR-DOC`, `FR-DIAG`, `FR-AI`, `FR-EXP`, `FR-TERM`) and Appendix B families (`REL`, `PERF`, `SEC`, `A11Y`, `PORT`, `TSEC`, `TINT`, `ISO`, `QM`) and the `GOV` family for team and governance requirements (REQGAP-ENG). The `UXR-` prefix is used for interaction requirements sourced outside the PRD. IDs are stable and never reused.
- `ISO-*` carry `priority = "P0"` because PRD line 217 states "This is a P0 product requirement" for the whole section; the bullets have no individual tag.
- Entries added beyond Appendix A/B: `FR-TERM-000` (PRD 181), `REL-GATE-001` (PRD 177), `UXR-001` (UX spec 151-156), `UXR-002` (design system 11).
