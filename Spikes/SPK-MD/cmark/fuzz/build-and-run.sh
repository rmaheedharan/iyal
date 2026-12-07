#!/bin/bash
# Builds and runs the libFuzzer target with clang (ASan + UBSan, no recovery). Run from the cmark/ spike directory.
#   fuzz/build-and-run.sh SECONDS CORPUS_DIR ARTIFACT_DIR [SEED_DIR]
# Seeds: pass SEED_DIR (for example the output of `cmark-harness writecorpus`). Crash, timeout and OOM inputs are kept
# in ARTIFACT_DIR (libFuzzer -artifact_prefix). Needs clang with the libFuzzer runtime (swift.org toolchain or LLVM).
set -euo pipefail
SECS=${1:-60}; CORPUS=${2:-fuzz-corpus}; ART=${3:-fuzz-artifacts}; SEEDS=${4:-}
mkdir -p "$CORPUS" "$ART"
[ -z "$SEEDS" ] || cp -n "$SEEDS"/* "$CORPUS"/ 2>/dev/null || true
R=Sources/CCmarkGFM
SAN="-fsanitize=fuzzer,address,undefined -fno-sanitize-recover=undefined -fno-omit-frame-pointer -g -O1"
clang $SAN -I$R/include -I$R/upstream/src -I$R/upstream/extensions -I$R/gen \
  $R/upstream/src/*.c $R/upstream/extensions/*.c $R/shim/iyal_cmark.c fuzz/fuzz_parse.c -o "$ART/fuzz_parse" -lpthread
# -rss_limit_mb: the known worst 2 MiB shape needs up to about 1.5 GB on macOS arm64 (reference), about 0.9 GB on Linux, without sanitizers (PARSER-MEM-002), more under ASan,
# so the limit is high; -timeout flags hangs; -max_len is the 2 MiB cap plus the selector byte.
"$ART/fuzz_parse" "$CORPUS" -max_total_time="$SECS" -max_len=2097153 -timeout=30 -rss_limit_mb=6144 \
  -artifact_prefix="$ART/" -print_final_stats=1
