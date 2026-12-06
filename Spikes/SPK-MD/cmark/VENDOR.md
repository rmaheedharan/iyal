# Vendored parser: github/cmark-gfm

| Item | Value |
|---|---|
| Upstream | https://github.com/github/cmark-gfm |
| Tag | `0.29.0.gfm.14` |
| Tag object (annotated tag) | `cdd54abd9650088247ba86c259a61cc97ab655bb` |
| Commit the tag points to | `7fe8904ee31fa24b772ae565c4908b1394850de6` (2026-11-18, "Merge pull request #403 ...") |
| Tree of that commit | `51ed4fdea1b06cc1d4e2a381a218c6342154642b` |
| Fetched | 2026-12-06 with `git clone --branch 0.29.0.gfm.14 --depth 1` over the network |
| Licence | `COPYING` (BSD-2-Clause for cmark; MIT parts for `houdini*` and `scanners`, text is in COPYING) |
| Decision | DR-K8-PARSER-001, PROVISIONAL until corpus, fuzz and 1 MB checks pass on the macOS runner |

Note: PARSER-AUDIT.md and the handoff say "commit cdd54ab". `cdd54ab` is the annotated TAG object, not a commit. The commit is `7fe8904`. Both are recorded here; `git ls-remote` shows `refs/tags/0.29.0.gfm.14` = cdd54ab and `refs/tags/0.29.0.gfm.14^{}` = 7fe8904.

## What is vendored (unmodified, read-only)

- `COPYING`
- `Sources/CCmarkGFM/upstream/src/` : every `*.c`, `*.h`, `*.inc` from upstream `src/` except `main.c` (the command-line tool).
- `Sources/CCmarkGFM/upstream/extensions/` : every `*.c`, `*.h` from upstream `extensions/` (table, strikethrough, autolink, tasklist, tagfilter, core-extensions, ext_scanners).

63 files under `upstream/`. Not vendored: tests, `spec.txt` (CC-BY-SA), fuzz, bench, wrappers, man pages, CMake files, `*.re` and `*.in` sources (the generated `scanners.c` and `ext_scanners.c` are in upstream and are used as is). No file is over 2 MB (largest is under 500 KB).

SHA-256 of the vendored tree: `3d0dc26ce24a4f5ccd4fc89a635c2060503b8ad8a26b3fea8d60ad79e3f916a9`

Definition: SHA-256 of the sorted list of lines `<sha256 of file>  <path>` for `COPYING` and all files under `Sources/CCmarkGFM/upstream`. Recompute with `tools/hash-vendor.sh` (run in this directory). Any change to a vendored file changes the hash and must be a new decision.

## IYAL-authored files (not upstream)

- `Sources/CCmarkGFM/gen/` : replacements for files CMake generates: `config.h` (from `config.h.in`, cmakedefines on), `cmark-gfm_version.h` (from the `.in`, version 0.29.0.gfm.14), `cmark-gfm_export.h`, `cmark-gfm-extensions_export.h`.
- `Sources/CCmarkGFM/include/iyal_cmark.h` and `shim/iyal_cmark.c` : thin C shim. Swift sees only this header, never upstream headers. It registers the extensions once under a pthread mutex (upstream `cmark_gfm_core_extensions_ensure_registered` uses a plain static flag, which is a data race if two threads call it first), enforces the 2 MiB input cap and depth 128, and names footnote nodes (upstream `cmark_node_get_type_string` returns `<unknown>` for them).
- `Sources/CmarkGFMWrapper/` : Swift wrapper (`CmarkGFM.parse`, `CmarkGFM.preflight`).

## Package rules check

No external dependencies, no plugins, no `unsafeFlags`, no binary targets, no resources. Only `headerSearchPath` settings and one `exclude` list.
