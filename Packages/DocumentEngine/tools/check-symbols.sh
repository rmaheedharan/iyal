#!/bin/bash
# Duplicate cmark symbol check (SPK-MD-05, Yazhini 4; DR-K8-PARSER-003 condition 2). Run from Packages/DocumentEngine
# after `swift build -c release`:   tools/check-symbols.sh [SCRATCH_DIR]   (default .build)
# Hidden visibility does NOT prevent a duplicate-definition link error between two static copies; for that the only
# real fix is symbol prefixing (build flag -Dcmark_=iyal_cmark_ style renaming) or a single copy.
# One cmark per process: a second copy of cmark (for example swift-cmark through swift-markdown) would define the same
# cmark_* symbols. Checks (1) no cmark_* symbol is defined in more than one object file of the build, and
# (2) upstream symbols have hidden visibility (gen/cmark-gfm_export.h); only iyal_cmark_* is visible.
# The app binary check (final app and every linked framework) is added when the app links this package (M1-17 part 2).
set -euo pipefail
fail=0
scratch="${1:-.build}"
dir=$(find -L "$scratch" -maxdepth 2 -type d -name release | head -1)
[ -n "$dir" ] || { echo "::error::no release build under .build (run swift build -c release first)"; exit 1; }
objs=$(find -L "$dir/CCmarkGFM.build" -name '*.o' | LC_ALL=C sort)
[ -n "$objs" ] || { echo "::error::no CCmarkGFM object files under $dir"; exit 1; }
# (1) each cmark_*/houdini_* symbol is defined in exactly one object file
dups=$(for o in $objs; do nm -g --defined-only "$o" 2>/dev/null | awk '$2 ~ /^[TDBRSC]$/ && $3 ~ /^_?(cmark_|houdini_)/ {print $3}' | sort -u; done | sort | uniq -d)
if [ -n "$dups" ]; then echo "::error::cmark_ symbols defined more than once:"; echo "$dups" | head -20; fail=1; fi
# (2) allowlist: the ONLY symbols with default visibility may be iyal_cmark_* (any other prefix fails). Weak symbols count:
#     Linux binding GLOBAL or WEAK with any visibility other than HIDDEN or INTERNAL (so PROTECTED counts as exported), macOS "external" including "weak external".
if [ "$(uname)" = "Darwin" ]; then
  vis=$(for o in $objs; do nm -m "$o" | awk '/\(__TEXT|\(__DATA/ && / external / && !/non-external/ && !/private external/ {print $NF}'; done | sort -u)
else
  vis=$(for o in $objs; do readelf -sW "$o" | awk '($5=="GLOBAL" || $5=="WEAK") && $6!="HIDDEN" && $6!="INTERNAL" && $7!="UND" {print $8}'; done | sort -u)
fi
leak=$(echo "$vis" | grep -v '^$' | grep -Ev '^_?iyal_cmark_' || true)
if [ -n "$leak" ]; then echo "::error::symbols with default visibility that are not on the iyal_cmark_* allowlist:"; echo "$leak" | head -20; fail=1; fi
echo "symbols: $(echo "$objs" | wc -l | tr -d ' ') object files; default-visibility symbols: $(echo "$vis" | tr '\n' ' ')"
echo "$vis" | grep -q 'iyal_cmark_parse' || { echo "::error::iyal_cmark_parse is not visible: the check itself is broken"; fail=1; }
[ "$fail" -eq 0 ] && echo "symbols: OK" || { echo "symbols: FAILED"; exit 1; }
