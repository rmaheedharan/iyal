# Acceptance catalogue text hash (M0-14)

`spec/acceptance.toml` mirrors the approved prose. It stores a hash, never a second copy of the wording.

## Canonical hash rule (one rule for both catalogues; lead ruling 2026-12-06)

For a criterion with `source = { file, line, line_end }` (`line_end` defaults to `line`):

1. Read `source.file` as UTF-8 bytes. Split on `\n`.
2. Take lines `line` .. `line_end` (1-based, inclusive).
3. Strip trailing whitespace (spaces, tabs, `\r`) from each line.
4. Join with `\n`. No trailing newline.
5. `text_sha256` = lowercase hex SHA-256 of the UTF-8 bytes of that string.

No Unicode normalisation and no blank-line trimming. The ranges are chosen tight, so no range starts or ends on a blank line.

## What the range covers

- `AC-*`: the `### AC-… — title` heading line through the last non-blank line before the next heading. The title is part of the hashed text.
- `ENG-*`: the single table row in `implementation/QUALITY_ENGINEERING_PLAN.md` (`line == line_end`), including the evidence cell.

Any wording change, including title or table-cell edits, changes the hash. A hash change needs an `approvals.toml` entry (V-SPC-001). A pure line shift (text inserted above) changes `line` but not the hash. The validator should report that as a catalogue-staleness error, not as a spec change.

## Tooling (stdlib only)

```sh
python3 tooling/spec/hash_acceptance.py hash FILE LINE LINE_END   # print one hash
python3 tooling/spec/hash_acceptance.py check                     # recompute every hash in spec/acceptance.toml
python3 tooling/spec/gen_acceptance_toml.py > spec/acceptance.toml  # regenerate; hashes are never hand-typed
```

`gen_acceptance_toml.py` takes AC and ENG positions and hashes from the prose, automation class and fixtures from M0-07 §3–§4, and the requirement crosswalk from a fallback table. After the generator has run once, treat the TOML as the reviewed artifact. Editing metadata by hand is allowed. Hashes are only ever produced by the helper.

## Field notes

- `status` is `active`, `planned` or `retired`. Everything is `planned` now; items become `active` only when their task claims them.
- `priority` appears only where the approved prose states one: AC-WORK-008…015 and ENG-BOOT-001…010, both in `acceptance/TEST_MAPPING_AND_COVERAGE.md`. All other criteria omit it on purpose, so V-PRI-001 flags them.
- `requirement_ids` for AC-* come from Kaviya's crosswalk; ENG-* are mapped by Iniya (see TOML comments).
- `environments` may contain `personal-mac`. M0-07 §3 marks 13 of those provisional (`P?`); each is noted in a comment.
