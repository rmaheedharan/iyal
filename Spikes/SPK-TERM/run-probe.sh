#!/bin/bash
# SPK-TERM-01 PTY probe runner (M0-11f, TD-010; sandbox column for TD-015). GitHub-hosted macOS runner (spk-term.yml).
# Builds the FX-TERM-TUI fixture and the Swift probe, makes two ad-hoc signed app copies (sandbox OFF with hardened
# runtime, and sandbox ON with IYAL's real entitlements), and runs the same checks in both.
# Writes only under $OUT (default: $RUNNER_TEMP/spk-term) and /private/tmp/iyal-spk-term. Never in the checkout.
# For the login-shell check it appends one marker line to ~/.zprofile and ~/.bash_profile on the (throw-away) runner
# and restores them.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${OUT:-${RUNNER_TEMP:-/tmp}/spk-term}
SCRATCH=/private/tmp/iyal-spk-term
rm -rf "$OUT" "$SCRATCH"
mkdir -p "$OUT" "$SCRATCH"
LOG="$OUT/spk-term-log.txt"

{
sw_vers; uname -m; swift --version 2>&1 | head -1
echo "user shell (dscl): $(dscl . -read "/Users/$(id -un)" UserShell 2>/dev/null | awk '{print $2}')"
cc -O2 -Wall -Wextra -o "$OUT/fx-term-tui" "$REPO/Spikes/SPK-TERM/fixture/fx-term-tui.c"
cc -O2 -Wall -Wextra -o "$OUT/pty-exec-helper" "$REPO/Spikes/SPK-TERM/fixture/pty-exec-helper.c"
swiftc -O -o "$OUT/probe" "$REPO/Spikes/SPK-TERM/probe/main.swift"

# Marker in the login files of zsh and bash (the runner user shell may be either); restored on exit.
for f in .zprofile .bash_profile; do
  if [ -e "$HOME/$f" ]; then cp -p "$HOME/$f" "$OUT/$f.backup"; fi
  echo 'export IYAL_SPK_RC_MARK=read-by-login-shell' >> "$HOME/$f"
done
restore() {
  for f in .zprofile .bash_profile; do
    if [ -e "$OUT/$f.backup" ]; then cp -p "$OUT/$f.backup" "$HOME/$f"; else rm -f "$HOME/$f"; fi
  done
}
trap restore EXIT

make_app() { # name sandbox(0/1)
  local name=$1 sbx=$2 app="$OUT/$1.app"
  mkdir -p "$app/Contents/MacOS"
  cp "$OUT/probe" "$app/Contents/MacOS/probe"
  cp "$OUT/fx-term-tui" "$app/Contents/MacOS/fx-term-tui"
  cp "$OUT/pty-exec-helper" "$app/Contents/MacOS/pty-exec-helper"
  {
    echo '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>'
    echo "<key>CFBundleIdentifier</key><string>io.github.rmaheedharan.iyal.spk-term.$name</string>"
    echo '<key>CFBundleExecutable</key><string>probe</string><key>CFBundlePackageType</key><string>APPL</string>'
    echo '</dict></plist>'
  } > "$app/Contents/Info.plist"
  {
    echo '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>'
    if [ "$sbx" = 1 ]; then
      # Same entitlements as Apps/macOS/IYAL/IYAL.entitlements, plus a spike-only folder exception that stands in
      # for a folder the user picks in the open panel (CI cannot click the panel).
      echo '<key>com.apple.security.app-sandbox</key><true/>'
      echo '<key>com.apple.security.files.user-selected.read-write</key><true/>'
      echo '<key>com.apple.security.files.bookmarks.app-scope</key><true/>'
      echo "<key>com.apple.security.temporary-exception.files.absolute-path.read-write</key><array><string>$SCRATCH/</string></array>"
    fi
    echo '</dict></plist>'
  } > "$OUT/$name.entitlements"
  # The fixture is a child of the probe: in the sandbox it inherits the sandbox (it is signed without entitlements).
  codesign --force --sign - --options runtime "$app/Contents/MacOS/fx-term-tui"
  codesign --force --sign - --options runtime "$app/Contents/MacOS/pty-exec-helper"
  codesign --force --sign - --options runtime --entitlements "$OUT/$name.entitlements" "$app"
  codesign -d --entitlements - "$app" 2>/dev/null | tr -d '\0' | { grep -o 'com.apple.security[a-z.-]*' || echo "(no entitlements)"; } | sort | tr '\n' ' '; echo
}

for v in "nosbx|0" "sbx|1"; do
  name=${v%%|*}; sbx=${v##*|}
  echo "=== variant $name (sandbox=$sbx)"
  make_app "$name" "$sbx"
  mkdir -p "$SCRATCH/$name"
  # 600 s cap per variant: a hung check must not hang the job.
  perl -e 'alarm shift; exec @ARGV' 600 "$OUT/$name.app/Contents/MacOS/probe" \
    "$OUT/$name.app/Contents/MacOS/fx-term-tui" "$SCRATCH/$name" "$name" || echo "probe exit $?"
done
} 2>&1 | tee "$LOG"

fails=$(grep -c '^RESULT nosbx .* FAIL ' "$LOG" || true)
echo "nosbx FAIL lines: $fails (sandbox ON results are facts for TD-015, not pass/fail for this job)"
[ "$fails" = 0 ]
