#!/bin/bash
# SPK-SBX quarantine probe runner (M0-11i). Runs on a GitHub-hosted macOS runner only (spk-sbx.yml).
# Builds Spikes/SPK-SBX/probe/main.swift with the real Apps/macOS/IYAL/WorkspaceFiles.swift (IYAL SafeSave),
# signs one ad-hoc copy per variant, prepares files with the runner shell (outside any sandbox) and runs it.
# Writes only under $OUT (default: $RUNNER_TEMP/spk-sbx) and /private/tmp/iyal-spk-sbx. Never in the checkout.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${OUT:-${RUNNER_TEMP:-/tmp}/spk-sbx}
WS_BASE=/private/tmp/iyal-spk-sbx
rm -rf "$OUT" "$WS_BASE"
mkdir -p "$OUT" "$WS_BASE"

sw_vers; uname -m; swift --version 2>&1 | head -1
swiftc -O -o "$OUT/probe" "$REPO/Spikes/SPK-SBX/probe/main.swift" "$REPO/Apps/macOS/IYAL/WorkspaceFiles.swift"

# name|sandbox|LSFileQuarantineEnabled (empty = key absent)|extra entitlement
VARIANTS="sbx-default|1||
sbx-lsfq-false|1|false|
sbx-user-selected-exec|1||com.apple.security.files.user-selected.executable
nosbx-reference|0||"

make_app() { # name sandbox lsfq extra
  local name=$1 sbx=$2 lsfq=$3 extra=$4 app="$OUT/$1.app"
  mkdir -p "$app/Contents/MacOS"
  cp "$OUT/probe" "$app/Contents/MacOS/probe"
  {
    echo '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>'
    echo "<key>CFBundleIdentifier</key><string>io.github.rmaheedharan.iyal.spk-sbx.$name</string>"
    echo '<key>CFBundleExecutable</key><string>probe</string><key>CFBundlePackageType</key><string>APPL</string>'
    if [ -n "$lsfq" ]; then echo "<key>LSFileQuarantineEnabled</key><$lsfq/>"; fi
    echo '</dict></plist>'
  } > "$app/Contents/Info.plist"
  {
    echo '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>'
    if [ "$sbx" = 1 ]; then
      # Same entitlements as Apps/macOS/IYAL/IYAL.entitlements, plus a spike-only folder exception that stands in
      # for the folder the user picks in the open panel (CI cannot click the panel).
      echo '<key>com.apple.security.app-sandbox</key><true/>'
      echo '<key>com.apple.security.files.user-selected.read-write</key><true/>'
      echo '<key>com.apple.security.files.bookmarks.app-scope</key><true/>'
      echo "<key>com.apple.security.temporary-exception.files.absolute-path.read-write</key><array><string>$WS_BASE/</string></array>"
    fi
    if [ -n "$extra" ]; then echo "<key>$extra</key><true/>"; fi
    echo '</dict></plist>'
  } > "$OUT/$name.entitlements"
  codesign --force --sign - --options runtime --entitlements "$OUT/$name.entitlements" "$app"
  codesign -d --entitlements - "$app" 2>/dev/null | tr -d '\0' | { grep -o 'com.apple.security[a-z.-]*' || echo "(no entitlements)"; } | sort | tr '\n' ' '; echo
}

prepare() { # dir
  local ws=$1
  mkdir -p "$ws"
  for f in plain.md downloaded.md inplace.md strip.md clear.md; do printf 'made by runner shell\n' > "$ws/$f"; done
  printf '#!/bin/sh\necho original\n' > "$ws/script.sh"; chmod 755 "$ws/script.sh"
  # Controls: never touched by the probe.
  printf 'control, made by runner shell\n' > "$ws/control.md"
  printf '#!/bin/sh\necho control-ran\n' > "$ws/control.sh"; chmod 755 "$ws/control.sh"
  # As from a browser download: flags 0083, agent Safari (made by the shell, not by the probe).
  xattr -w com.apple.quarantine "0083;$(printf '%x' "$(date +%s)");Safari;" "$ws/downloaded.md"
}

state() { # label dir
  local f
  for f in "$2"/*; do
    printf '%s %s mode=%s q=%s\n' "$1" "$(basename "$f")" "$(stat -f %Lp "$f")" \
      "$(xattr -p com.apple.quarantine "$f" 2>/dev/null || echo none)"
  done
}

gatekeeper() { # dir
  local f
  for f in control.md plain.md script.sh downloaded.md new.md; do
    [ -e "$1/$f" ] || continue
    local r; r=$(spctl --assess --type open --context context:primary-signature -vv "$1/$f" 2>&1 | tr '\n' ' ') || true
    echo "spctl-open $f: $r"
  done
  run_sh() { # label file
    local o rc=0; o=$("$2" 2>&1) || rc=$?
    echo "exec-from-shell $1: rc=$rc out=${o##*/}"
  }
  run_sh control.sh "$1/control.sh"
  run_sh script.sh "$1/script.sh"
  local o rc=0; o=$(/bin/sh "$1/script.sh" 2>&1) || rc=$?
  echo "sh-script.sh (interpreter called directly): rc=$rc out=$o"
  # Cause check: the runner shell (not sandboxed) removes the mark, then runs the script again.
  if xattr -d com.apple.quarantine "$1/script.sh" 2>/dev/null; then
    run_sh "script.sh-after-shell-removed-mark" "$1/script.sh"
  else
    echo "shell-remove-mark script.sh: no mark to remove"
  fi
}

echo "$VARIANTS" | while IFS='|' read -r name sbx lsfq extra; do
  echo "=== variant $name (sandbox=$sbx LSFileQuarantineEnabled=${lsfq:-absent} extra=${extra:--})"
  make_app "$name" "$sbx" "$lsfq" "$extra"
  ws="$WS_BASE/$name"
  prepare "$ws"
  state before "$ws"
  "$OUT/$name.app/Contents/MacOS/probe" "$ws" || echo "probe exit $?"
  state after "$ws"
  gatekeeper "$ws"
done 2>&1 | tee "$OUT/spk-sbx-log.txt"
