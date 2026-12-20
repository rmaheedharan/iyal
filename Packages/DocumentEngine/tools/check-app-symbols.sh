#!/bin/bash
# One cmark per app (DR-K8-PARSER-003 condition 2; M1-17 part 2). Runs on macOS against a BUILT app bundle:
#   tools/check-app-symbols.sh APP_PATH [--require-one]
# Checks every Mach-O file inside the bundle (main executable, IYAL.debug.dylib in Debug, Frameworks/*, plug-ins):
#  1. no image exports a cmark_* or houdini_* symbol (upstream symbols are hidden; only iyal_cmark_* may be global);
#  2. with --require-one (use on an unstripped Debug build): exactly one definition of cmark_parser_new exists in
#     the whole bundle, so exactly one cmark copy is linked. Zero means the parser is not linked (the check would
#     prove nothing); two or more means a second cmark copy (for example swift-cmark) shares the process.
set -euo pipefail
app="${1:?usage: check-app-symbols.sh APP_PATH [--require-one]}"
require_one=0
[ "${2:-}" = "--require-one" ] && require_one=1
[ -d "$app" ] || { echo "::error::app bundle not found: $app"; exit 1; }
fail=0
images=0
defs=0
while IFS= read -r -d '' f; do
  kind=$(file -b "$f")   # no pipe into grep -q: under pipefail an early grep exit can SIGPIPE `file` (review N2)
  [[ "$kind" == *Mach-O* ]] || continue
  images=$((images+1))
  exported=$(nm -gU "$f" 2>/dev/null | awk '{print $NF}' | grep -E '^_?(cmark_|houdini_)' || true)
  if [ -n "$exported" ]; then
    echo "::error::$f exports upstream cmark symbols (must be hidden):"; echo "$exported" | head -20; fail=1
  fi
  n=$(nm -U "$f" 2>/dev/null | awk '{print $NF}' | grep -cE '^_?cmark_parser_new$' || true)
  [ "$n" -gt 0 ] && echo "cmark_parser_new defined $n time(s) in ${f#"$app"/}"
  defs=$((defs+n))
done < <(find "$app" -type f -print0)
echo "app symbols: $images Mach-O image(s); cmark_parser_new definitions: $defs"
[ "$images" -gt 0 ] || { echo "::error::no Mach-O image found in $app"; fail=1; }
if [ "$require_one" = 1 ] && [ "$defs" -ne 1 ]; then
  echo "::error::expected exactly one cmark copy in the app, found $defs"; fail=1
fi
[ "$fail" -eq 0 ] && echo "app symbols: OK" || { echo "app symbols: FAILED"; exit 1; }
