#!/bin/bash
# SPK-TERM-02 Ghostty (libghostty-vt) probe runner. GitHub-hosted macOS runner only (spk-ghostty.yml). Spike only:
# nothing here is linked into the app.
#
# 1. Downloads libghostty-vt $VT_VERSION from the only official release host, checks the minisign signature of
#    SHA256SUMS with Ghostty's published release key, then the SHA-256 of every file, then our own pins below.
# 2. Downloads Zig $ZIG_VERSION, checks its minisign signature with the Zig release key.
# 3. Builds libghostty-vt from the signed source tarball, offline (--system deps, empty Zig cache).
# 4. Builds the probe against the source build AND the prebuilt XCFramework and runs it on our own PTY
#    (pty-exec-helper and fx-term-tui from SPK-TERM-01, PR #63, at a pinned commit).
# 5. Builds a tiny Swift program against the XCFramework module map with swiftc (Swift import check).
#
# Writes only under $OUT (default: $RUNNER_TEMP/spk-ghostty). Never in the checkout.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
SPK=$REPO/Spikes/SPK-TERM-02
FIX=${FIX:?set FIX to the SPK-TERM-01 fixture folder}
OUT=${OUT:-${RUNNER_TEMP:-/tmp}/spk-ghostty}
rm -rf "$OUT"
mkdir -p "$OUT/dl" "$OUT/scratch"
LOG="$OUT/spk-ghostty-log.txt"

VT_VERSION=1.1.0
ZIG_VERSION=0.17.1
GHOSTTY_PUBKEY=RWQlAjJC23149WL2sEpT/l0QKy7hMIFhYdQOFy0Z7z7PbneUgvlsnYcV   # PACKAGING-LIBGHOSTTY.md, same key as Ghostty releases
ZIG_PUBKEY=RWSGOq2NVecA2UPNdBUZykf1CCb147pkmdtYxgb3Ti+JO/wCYvhbAb/U       # ziglang.org/download
BASE=https://release.files.ghostty.org/libghostty-vt/$VT_VERSION
SRC=libghostty-vt-$VT_VERSION.tar.gz
DEPS=libghostty-vt-$VT_VERSION-deps.tar.gz
XCF=ghostty-vt-$VT_VERSION.xcframework.zip
ZIG_TAR=zig-aarch64-macos-$ZIG_VERSION.tar.xz

# Our own pins, taken from run 50577771923 after the minisign checks passed. A later change of upstream bytes fails the job.
PIN_SRC=${PIN_SRC:-e6bc7f1299b57c74c61fbf8d8a05cc102974d0a848731dae568bb7a362eee570}
PIN_DEPS=${PIN_DEPS:-a4165a3ad16193a0740eb77d1b1379d43cfd90f42d42a89bf74ce21794eb5ac8}
PIN_XCF=${PIN_XCF:-b5f38b438b152a9814ecb17b97b8303e61a56533613034f4486af4395def236a}
PIN_ZIG=${PIN_ZIG:-75f1bc7a1e9852f17ec9a0c1895f767c4ec56d46bc8a834920eece1d0359dd8d}

step() { echo; echo "=== $* ==="; }
sha() { shasum -a 256 "$1" | awk '{print $1}'; }
pin() { # file pin
  local got; got=$(sha "$1")
  if [ -z "$2" ]; then echo "PIN-UNSET $(basename "$1") sha256=$got"; return 0; fi
  if [ "$got" = "$2" ]; then echo "PIN-OK $(basename "$1") sha256=$got"; else echo "PIN-MISMATCH $(basename "$1") got=$got want=$2"; return 1; fi
}

{
step "runner"
sw_vers; uname -m; xcodebuild -version | head -1; swift --version 2>&1 | head -1
echo "minisign: $(minisign -v 2>&1 | head -1)"

step "download libghostty-vt $VT_VERSION (official host only)"
cd "$OUT/dl"
for f in SHA256SUMS SHA256SUMS.minisig "$SRC" "$SRC.minisig" "$DEPS" "$DEPS.minisig" "$XCF" "$XCF.minisig"; do
  curl -fsSL --retry 3 -o "$f" "$BASE/$f"
done
ls -l

step "signatures and checksums (libghostty-vt)"
minisign -V -P "$GHOSTTY_PUBKEY" -m SHA256SUMS
for f in "$SRC" "$DEPS" "$XCF"; do minisign -V -P "$GHOSTTY_PUBKEY" -m "$f"; done
grep -E " ($SRC|$DEPS|$XCF)\$" SHA256SUMS | shasum -a 256 -c -
pin "$SRC" "$PIN_SRC"; pin "$DEPS" "$PIN_DEPS"; pin "$XCF" "$PIN_XCF"

step "download and check Zig $ZIG_VERSION"
curl -fsSL --retry 3 -o "$ZIG_TAR" "https://ziglang.org/download/$ZIG_VERSION/$ZIG_TAR"
curl -fsSL --retry 3 -o "$ZIG_TAR.minisig" "https://ziglang.org/download/$ZIG_VERSION/$ZIG_TAR.minisig"
minisign -V -P "$ZIG_PUBKEY" -m "$ZIG_TAR"
pin "$ZIG_TAR" "$PIN_ZIG"
tar -xJf "$ZIG_TAR"
ZIG=$OUT/dl/zig-aarch64-macos-$ZIG_VERSION/zig
"$ZIG" version

step "build libghostty-vt from the signed source, offline"
tar -xzf "$SRC"; tar -xzf "$DEPS"
cd "libghostty-vt-$VT_VERSION"
grep minimum_zig_version build.zig.zon
start=$(date +%s)
DESTDIR="$OUT/src-install" ZIG_GLOBAL_CACHE_DIR="$OUT/zig-cache-empty" \
  "$ZIG" build --prefix /usr --system "../libghostty-vt-$VT_VERSION-deps" \
  -Doptimize=ReleaseFast -Demit-xcframework=true
echo "source build seconds: $(( $(date +%s) - start ))"
SRC_XCF=$(find "$OUT/src-install" -maxdepth 4 -name '*.xcframework' -type d | head -1)   # installed as <prefix>/lib/ghostty-vt.xcframework
echo "source xcframework: $SRC_XCF"
du -sh "$SRC_XCF" "$OUT/src-install/usr/lib/"* 2>/dev/null || true
ls -l "$OUT/src-install/usr/lib" || true

step "prebuilt xcframework"
mkdir -p "$OUT/prebuilt" && cd "$OUT/prebuilt" && unzip -q "$OUT/dl/$XCF"
PRE_XCF=$(find "$OUT/prebuilt" -maxdepth 2 -name '*.xcframework' -type d | head -1)
echo "prebuilt xcframework: $PRE_XCF"; du -sh "$PRE_XCF"
find "$PRE_XCF" -maxdepth 2 | sed "s#$OUT/##"
for x in "$PRE_XCF" "$SRC_XCF"; do
  lib=$(find "$x" -path '*macos*' -name '*.a' | head -1)
  echo "macOS slice: ${lib#$OUT/}  size=$(stat -f %z "$lib") archs=$(lipo -archs "$lib")"
done

step "fixtures from SPK-TERM-01 (PR #63)"
cc -O2 -Wall -Wextra -o "$OUT/fx-term-tui" "$FIX/fx-term-tui.c"
cc -O2 -Wall -Wextra -o "$OUT/pty-exec-helper" "$FIX/pty-exec-helper.c"

overall=0
for kind in source prebuilt; do
  if [ "$kind" = source ]; then x=$SRC_XCF; else x=$PRE_XCF; fi
  slice=$(dirname "$(find "$x" -path '*macos*' -name '*.a' | head -1)")
  hdr=$(find "$slice" -maxdepth 2 -type d -name Headers | head -1)
  step "probe against the $kind build"
  cc -O2 -Wall -Wextra -I"$hdr" -o "$OUT/probe-$kind" "$SPK/probe/ghostty-probe.c" "$slice"/*.a -lc++
  echo "probe binary size: $(stat -f %z "$OUT/probe-$kind") bytes"
  "$OUT/probe-$kind" "$OUT/pty-exec-helper" "$OUT/fx-term-tui" "$OUT/scratch" || overall=1
done
cc -O2 -o "$OUT/probe-baseline" -x c - <<'EOF'
int main(void){return 0;}
EOF
echo "empty C binary size (baseline): $(stat -f %z "$OUT/probe-baseline") bytes"

step "Swift import check (swiftc + the XCFramework module map; no package manifest)"
slice=$(dirname "$(find "$PRE_XCF" -path '*macos*' -name '*.a' | head -1)")
hdr=$(find "$slice" -maxdepth 2 -type d -name Headers | head -1)
ls "$hdr"
swiftc -O -I "$hdr" -o "$OUT/swift-import-check" "$SPK/swift-import-check/main.swift" "$slice"/*.a -lc++ \
  && "$OUT/swift-import-check" || overall=1

step "done"
echo "OVERALL $([ $overall = 0 ] && echo PASS || echo FAIL)"
exit $overall
} 2>&1 | tee "$LOG"
exit "${PIPESTATUS[0]}"
