#!/bin/bash
# Builds and runs the Swift mapper fuzzer: swiftc -sanitize=fuzzer,address over the wrapper, mapper and SPKMD scanner
# sources (one module; no SwiftPM). Run from the cmark/ spike directory.
#   fuzz/build-and-run-mapper.sh SECONDS CORPUS_DIR ARTIFACT_DIR [SEED_DIR]
set -euo pipefail
SECS=${1:-60}; CORPUS=${2:-fuzz-corpus-mapper}; ART=${3:-fuzz-artifacts}; SEEDS=${4:-}
mkdir -p "$CORPUS" "$ART/obj" "$ART/modmap"
[ -z "$SEEDS" ] || cp -n "$SEEDS"/* "$CORPUS"/ 2>/dev/null || true
R=Sources/CCmarkGFM
for f in $R/upstream/src/*.c $R/upstream/extensions/*.c $R/shim/iyal_cmark.c; do
  clang -fsanitize=fuzzer-no-link,address,undefined -fno-sanitize-recover=undefined -g -O1 \
    -I$R/include -I$R/upstream/src -I$R/upstream/extensions -I$R/gen -c "$f" -o "$ART/obj/$(basename "$f").o"
done
cat > "$ART/modmap/module.modulemap" <<MM
module CCmarkGFM { header "$PWD/$R/include/iyal_cmark.h" export * }
MM
swiftc -sanitize=fuzzer,address -parse-as-library -Onone -g -module-name MapperFuzz -swift-version 5 \
  -Xcc -fmodule-map-file="$ART/modmap/module.modulemap" -I "$ART/modmap" \
  Sources/CmarkGFMWrapper/*.swift ../Sources/SPKMD/*.swift fuzz/fuzz_mapper.swift "$ART"/obj/*.o -o "$ART/fuzz_mapper" -lpthread
"$ART/fuzz_mapper" "$CORPUS" -max_total_time="$SECS" -max_len=300001 -timeout=30 -rss_limit_mb=6144 \
  -artifact_prefix="$ART/" -print_final_stats=1
