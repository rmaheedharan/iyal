# SPK-MD-05 parser packaging spike (cmark-gfm 0.29.0.gfm.14)

Disposable spike. See `VENDOR.md` for provenance and the tree hash.

    swift build -c release
    swift test
    .build/release/cmark-harness corpus [-v]     # 200 labelled documents (30 hand-written position cases)
    .build/release/cmark-harness fuzz --iterations 1000000 --max-seconds 600 --stall-dir DIR
    .build/release/cmark-harness bench           # 1 MB parse time

Limits enforced by the C shim: input at most 2 MiB (2097152 bytes), nesting depth at most 128, parses serialized by a lock (upstream has global tables, see the comment in `shim/iyal_cmark.c`). The harness flags any parse over 2 s (watchdog thread; hard exit after 30 s).
The CI run on macos-26 is `.github/workflows/spike-md-05.yml` (push to `spike/md-01` only).
