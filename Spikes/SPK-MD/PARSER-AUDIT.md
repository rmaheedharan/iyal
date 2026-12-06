# SPK-MD-01 parser audit (DR-K8, ADR7-C4)

Author: Karthik. Date: 2026-12-06. Reviewer: Vignesh (pending).
Scope: choose a CommonMark/GFM parser for Swift on macOS that gives exact source spans.
Rule from ADR-007: our own byte spans tile the file, so a library never needs to be round-trip faithful. The parser is read-only: it is used for inline analysis, conformance of block edge cases and the INV-5 gate. We never write the file from a parser tree.

How I checked: `git ls-remote`, shallow clones of the sources, and the repo files (Package.swift, LICENSE, changelog, headers). I did NOT build anything and did NOT run any parser on our corpus. Anything not read from those files is marked UNVERIFIED. The GitHub API was not available for these repos, so star counts, issue counts and maintainer lists are UNVERIFIED.

## Summary table

| | A. swift-markdown | B. swift-cmark (cmark-gfm) direct | C. Own scanner only | D. Down | E. md4c |
|---|---|---|---|---|---|
| Licence | Apache-2.0 with Runtime Library Exception (file header); NOTICE present | BSD-2-Clause (COPYING, John MacFarlane); some files under other permissive terms listed in COPYING (not fully read) | ours | MIT | MIT |
| Last release | semver tag 0.9.0, 2026-09-21; also a `swift-6.4.x-RELEASE` tag per toolchain | upstream cmark-gfm tag 0.29.0.gfm.14 (security fix); swift-cmark tags are `swift-6.4.x-RELEASE`; swift-cmark `gfm` branch last commit 2026-10-29; swift-cmark changelog top is gfm.13 | n/a | v0.9.5; last commit 2021-10-18 | v0.6.0; last commit 2026-10-19 |
| Upkeep | Swift project (Apple); last commit 2026-11-02; very few commits in 2026 (one author seen in shallow log; UNVERIFIED for full team) | Swift project keeps a fork of GitHub cmark-gfm; cmark-gfm last commit 2026-11-18, few authors (mostly security fixes) | us | stale (5 years) | single maintainer (Martin Mitas), active |
| Exact source spans | line and column only. Column is bytes in UTF-8 (SourceLocation.swift). No absolute byte offset. We build a line-start table to get offsets. End position exact for blocks; inline positions from cmark: UNVERIFIED for every construct | same C data: `start_line/column`, `end_line/column` per node with `CMARK_OPT_SOURCEPOS`; no byte offsets; same line table | exact by design (tiling) | cmark data only; no byte offsets | no node positions; callbacks give text pointers, so offsets can be computed from pointers; block start/end is not reported for every block |
| GFM coverage | tables (with spans), strikethrough, task lists. In source, only these three extensions are attached (CommonMarkConverter.swift). NO autolink extension, NO footnotes enabled | all cmark-gfm extensions exist in the package: table, strikethrough, tasklist, autolink, tagfilter; `CMARK_OPT_FOOTNOTES` exists in the header, so footnotes can be enabled by us (UNVERIFIED that it works in the swift-cmark build) | whatever we write; today: no inline, no tables beyond block start | CommonMark 0.29 only, no GFM extensions | tables, strikethrough, task lists, permissive autolinks, www autolinks (flags in md4c.h); no footnotes found |
| Mermaid fence | fenced code block, info string `mermaid`, literal text, start/end lines: fine | same | our scanner already handles it | same as cmark | block callback gives info string and text: fine |
| Unknown-construct preservation | none: the tree is a normalised view; invalid UTF-8 and NUL are not kept (cmark behaviour; UNVERIFIED for each case). Fine for us because tiling keeps the bytes | same | by design: unknown text stays inside a tiled span | same | same |
| Cost to embed | one SwiftPM package that itself depends on `swift-cmark` branch `gfm` (a branch, not a version) plus `swift-docc-plugin`; tools-version 6.2 and `swiftLanguageModes: [.v5]` (Swift 5 mode inside the package). Gives a Swift AST and visitors; no wrapper code | one SwiftPM package (`swift-cmark`, tools-version 5.3), C code. We write a thin Swift wrapper with `Sendable` value output (UNVERIFIED size: I expect a few hundred lines) | none | C sources; needs a wrapper; old | C library; needs a wrapper and our own tree builder |
| Main risk | no footnotes, no autolinks; branch dependency; Apple can change API | wrapper work is ours; C memory safety (cmark-gfm had use-after-free and polynomial-time advisories, fixed in gfm.12 and gfm.14); the swift-cmark fork may lag upstream | conformance bugs in lists, lazy continuation, HTML blocks; no inline model; we maintain it forever | stale, no GFM | no footnotes, no tree, single maintainer |

## Notes

- Not checked and not recommended (cost to embed too high for a Swift macOS app, UNVERIFIED facts): Rust parsers (comrak, pulldown-cmark) behind a C bridge; tree-sitter-markdown. Both add a second toolchain.
- Security: cmark-gfm advisories (polynomial time, use-after-free in inline footnote parsing) show the parser must run with an input size cap and a time cap in our app (INV-8 / ADR7-C6), and the revision we pin must include the gfm.12 and gfm.14 fixes. UNVERIFIED which swift-cmark revision includes gfm.14. Its changelog top entry is gfm.13.
- INV-5 needs footnote labels. Option A does not parse footnotes at all. Option B can. That is the main reason B is ahead of A.
- cmark does not export its link reference map. For INV-5 we compare the resolved or unresolved state of each link, plus our own label table (see C18-ANSWERS.md, section 3).
- A dependency is a "major dependency" decision for the human owner (CLAUDE.md). This file only recommends.

## Recommendation

**Recommended: B. Use cmark-gfm directly through the `swift-cmark` package, pinned to an exact revision, behind our own thin wrapper that returns `Sendable` value data. Keep our own scanner as the tiling layer.**
Why: same C core as A, but we can switch on footnotes and autolinks, and we control the output type and limits. Cost is one wrapper.

**Alternative 1: A, swift-markdown.** Fastest start and a ready Swift AST. Accept that footnotes and autolink literals are not parsed until we or upstream enable them.

**Alternative 2: C, own scanner only (no dependency).** No new dependency, but conformance and the INV-5 gate on the production parser stay weak. Needs a bigger hand-labelled corpus (ADR7-C4 asks for 200 documents).

Question for the owner: "May we add one dependency, the Swift-project `swift-cmark` package pinned to a commit (recommended), or use `swift-markdown` (faster, no footnotes), or write our own parser (no dependency, more risk)?"

Before the owner decides, still open: build both A and B on the macOS runner, run the 200-document labelled corpus, and measure the 1 MB parse time (ADR7-C5).
