#!/bin/bash
# Provenance check for the vendored cmark-gfm tree (SPK-MD-05, Yazhini 3). Run from Packages/DocumentEngine.
#   tools/verify-provenance.sh [UPSTREAM_DIR]
# UPSTREAM_DIR is a git checkout of github/cmark-gfm at the pinned commit. If omitted, the commit is fetched
# (public, unauthenticated) into a temporary directory. Checks:
#  1. the upstream checkout is exactly the pinned commit and tree;
#  2. every file under Sources/CCmarkGFM/upstream and COPYING has the same git blob ID as upstream at that commit;
#  3. every upstream file that is not vendored is on the documented exclusion list;
#  4. no non-regular file (symlink, device, fifo) and no executable file anywhere under Sources/CCmarkGFM;
#  5. no file outside the allowlist: upstream/{src,extensions}/*, the 4 gen headers, shim/iyal_cmark.c, include/iyal_cmark.h;
#  4b. no path component under Sources/CCmarkGFM starts with "." (dot-files are not compiled by SwiftPM but an Xcode
#     folder reference could pick them up). COPYING is a single fixed file name checked by blob ID in step 2, not scanned;
#  6. the IYAL-authored C files hash to the value recorded in VENDOR.md.
set -euo pipefail
PIN_COMMIT=7fe8904ee31fa24b772ae565c4908b1394850de6
PIN_TREE=51ed4fdea1b06cc1d4e2a381a218c6342154642b
ROOT=Sources/CCmarkGFM
fail=0
err() { echo "::error::$*"; fail=1; }

up="${1:-}"
if [ -z "$up" ]; then
  up="$(mktemp -d)/upstream"
  mkdir -p "$up"
  git -C "$up" init -q
  git -C "$up" fetch -q --depth 1 https://github.com/github/cmark-gfm.git "$PIN_COMMIT"
  git -C "$up" checkout -q --detach FETCH_HEAD
fi
[ "$(git -C "$up" rev-parse HEAD)" = "$PIN_COMMIT" ] || err "upstream commit is not $PIN_COMMIT"
[ "$(git -C "$up" rev-parse 'HEAD^{tree}')" = "$PIN_TREE" ] || err "upstream tree is not $PIN_TREE"

# 4. non-regular and executable files
bad=$(find "$ROOT" COPYING ! -type f ! -type d -print; find "$ROOT" COPYING -type f \( -perm -100 -o -perm -010 -o -perm -001 \) -print)  # BSD and GNU find (no GNU-only "/111")
[ -z "$bad" ] || err "non-regular or executable files: $bad"

# 4b. dot-files and dot-directories anywhere under the vendored tree
dots=$(find "$ROOT" -name '.*' -print)
[ -z "$dots" ] || err "path component starting with a dot: $dots"

# 5. allowlist
allowed_gen="cmark-gfm-extensions_export.h cmark-gfm_export.h cmark-gfm_version.h config.h"
while IFS= read -r f; do
  case "$f" in
    "$ROOT"/upstream/src/*|"$ROOT"/upstream/extensions/*) [ "$(dirname "$f")" = "$ROOT/upstream/src" ] || [ "$(dirname "$f")" = "$ROOT/upstream/extensions" ] || err "nested file under upstream: $f" ;;
    "$ROOT"/gen/*) case " $allowed_gen " in *" $(basename "$f") "*) ;; *) err "file not on the gen allowlist: $f" ;; esac ;;
    "$ROOT"/shim/iyal_cmark.c|"$ROOT"/include/iyal_cmark.h) ;;
    *) err "file outside the allowlist: $f" ;;
  esac
done < <(find "$ROOT" -type f | LC_ALL=C sort)

# 2. blob IDs against upstream
n=0
check_blob() { # <local path> <upstream path>
  local want got
  want=$(git -C "$up" rev-parse "$PIN_COMMIT:$2" 2>/dev/null) || { err "not in upstream: $2"; return; }
  got=$(git hash-object --no-filters "$1")   # --no-filters: compare the bytes on disk, not .gitattributes-converted bytes
  [ "$want" = "$got" ] || err "blob differs from upstream: $1 (local $got, upstream $want)"
  n=$((n+1))
}
check_blob COPYING COPYING
# The loop and the count come from find (dot-files included), not from a shell glob.
while IFS= read -r f; do
  rel=${f#"$ROOT/upstream/"}
  check_blob "$f" "$rel"
done < <(find "$ROOT/upstream" -type f | LC_ALL=C sort)
echo "provenance: $n vendored files compared against upstream $PIN_COMMIT"
# The fixed count is the independent check: a file added to or removed from upstream/ changes n and must be a reviewed edit here.
[ "$n" -eq 64 ] || err "expected 64 vendored files (63 + COPYING), found $n"

# 3. upstream files not vendored must all be on the documented exclusion list
while IFS= read -r p; do
  case "$p" in
    src/main.c|src/*.in|src/*.re|extensions/*.re|extensions/*.in|src/CMakeLists.txt|extensions/CMakeLists.txt) ;;
    src/*|extensions/*) [ -f "$ROOT/upstream/$p" ] || err "upstream file neither vendored nor on the exclusion list: $p" ;;
  esac
done < <(git -C "$up" ls-tree -r --name-only "$PIN_COMMIT" src extensions)

# 6. hash of IYAL-authored files
h=$(sh tools/hash-iyal.sh 2>/dev/null)
echo "IYAL-authored files hash: $h"
grep -q "$h" VENDOR.md || err "IYAL-authored files hash does not match VENDOR.md (update VENDOR.md in the same commit)"
[ "$fail" -eq 0 ] && echo "provenance: OK" || { echo "provenance: FAILED"; exit 1; }
