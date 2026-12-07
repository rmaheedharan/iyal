#!/bin/bash
# Per-shape peak RSS monitor (SPK-MD-05, Yazhini 1b; owner decisions PARSER-MEM-001 and PARSER-MEM-002: NO memory limit).
# Each heavy 2 MiB shape runs in its OWN process, so the peak is not inherited from an earlier shape. The result is
# compared with the recorded baseline for this platform; above 1.3x the baseline a non-failing ::warning:: annotation is
# printed. This is monitoring only: the script exits non-zero only if the harness itself fails to run or no longer has the shape (never because of a memory figure).
# Run from the cmark/ spike directory after `swift build -c release`. Update the baselines in the same commit as a measured change.
set -uo pipefail
HARNESS=${HARNESS:-.build/release/cmark-harness}
# Baselines in MiB (peak RSS of the whole process, release build, one 2 MiB parse, no sanitizers).
# linux = Linux x86_64 (ubuntu-24.04). macos = macOS arm64 (macos-26, reference platform; measured per shape in its own process, run 47748837297; the 1508 MiB of run 47742488172 was a process-wide high-water mark inherited from earlier shapes).
# An empty baseline means "not recorded yet": the value is printed only.
# (No associative arrays: macOS ships bash 3.2.)
baseline() { # <platform> <shape>
  case "$1:$2" in
    linux:tbl-A) echo 886 ;; linux:tbl-B) echo 815 ;; "linux:rep !") echo 410 ;; "linux:rep ]") echo 410 ;;
    "linux:html blocks") echo 108 ;; "linux:refbomb unused defs") echo 39 ;;
    macos:tbl-A) echo 1007 ;; macos:tbl-B) echo 904 ;; "macos:rep !") echo 406 ;; "macos:rep ]") echo 406 ;;
    "macos:html blocks") echo 120 ;; "macos:refbomb unused defs") echo 27 ;;
    *) echo "" ;;
  esac
}
if [ "$(uname)" = "Darwin" ]; then plat=macos; else plat=linux; fi
shapes=("tbl-A" "tbl-B" "rep !" "rep ]" "html blocks" "refbomb unused defs")
status=0
for s in "${shapes[@]}"; do
  out=$("$HARNESS" scale --shape "$s" --sizes 2097152 --runs 1 2>&1) || { echo "::warning::rss monitor: harness failed or has no shape matching '$s' (renamed or removed?)"; echo "$out" | tail -5; status=1; continue; }
  # A shape that was renamed or removed makes the harness exit non-zero (no matching shape), reported by the line above.
  # Also require the shape's own row in the output, so a substring that matches nothing useful cannot pass silently.
  if ! echo "$out" | grep -q "^$s "; then echo "::warning::rss monitor: no row for shape '$s' in the harness output (shape renamed or removed?); the monitor is blind for it. Monitoring only."; fi
  rss=$(echo "$out" | sed -n 's/.*scale monitor: process peak RSS \([0-9]*\) MiB.*/\1/p')
  base=$(baseline "$plat" "$s")
  if [ -z "$rss" ]; then echo "::error::no RSS figure for shape $s"; status=1; continue; fi
  if [ -z "$base" ]; then echo "rss: $s: $rss MiB (no baseline recorded for $plat)"; continue; fi
  low=$(( base / 2 ))
  if [ "$rss" -lt "$low" ]; then echo "::warning::peak RSS of shape '$s' is $rss MiB, below 0.5x the $plat baseline of $base MiB: the shape may have changed or shrunk. Monitoring only."; fi
  limit=$(( base * 13 / 10 ))
  if [ "$rss" -gt "$limit" ]; then
    echo "::warning::peak RSS of shape '$s' is $rss MiB, above 1.3x the $plat baseline of $base MiB (limit $limit MiB). Monitoring only, not a failure (PARSER-MEM-002)."
  else
    echo "rss: $s: $rss MiB (baseline $base MiB, warn above $limit MiB)"
  fi
done
exit $status
