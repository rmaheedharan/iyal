# DocumentEngine

Markdown engine of IYAL. M1-17 brings in the parser only:

- `Sources/CCmarkGFM/`: upstream github/cmark-gfm 0.29.0.gfm.14, vendored read-only (`upstream/`), the CMake-generated
  headers (`gen/`) and the IYAL C shim (`shim/`, `include/iyal_cmark.h`). Provenance, licence and limits: `VENDOR.md`.
- `Sources/MarkdownParser/`: Swift wrapper (`CmarkGFM.parse`, `CmarkGFM.preflight`) and the position mapper
  (`CmarkGFM.parseMapped`), which maps cmark nodes back to exact source bytes or says why it cannot.
- `Tests/MarkdownParserTests/`: wrapper and mapper unit tests and the labelled corpus (200 generated documents plus the
  hand-written position cases). `Support/SpikeScanner.swift` is the spike tiling layer, used here only as a test oracle.
- `tools/`: `verify-provenance.sh` (blob IDs against the pinned upstream commit), `check-symbols.sh` (one cmark copy,
  only `iyal_cmark_*` visible), `check-app-symbols.sh` (the same rule on the built app), `hash-vendor.sh`, `hash-iyal.sh`.

Decisions: DR-K8-PARSER-003 (parser accepted with conditions), PARSER-MEM-001/002 (no memory limit), ADR-007.

    swift test                                     # unit tests and corpus
    bash tools/verify-provenance.sh                # needs network to github.com
    swift build -c release && bash tools/check-symbols.sh

Rules: no other code may call `cmark_*` directly, and the app must hold exactly one cmark copy. Runtime rules
(serial executor, never on the main actor, newest wins, watchdog) and the long fuzz campaign are M1-18.
