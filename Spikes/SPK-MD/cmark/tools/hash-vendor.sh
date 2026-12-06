#!/bin/sh
# Prints the SHA-256 of the vendored tree: sha256 of the sorted "<file sha256>  <relative path>" list
# for COPYING and everything under Sources/CCmarkGFM/upstream. Run from the cmark/ spike directory.
set -eu
LC_ALL=C
export LC_ALL
{ sha256sum COPYING; find Sources/CCmarkGFM/upstream -type f -print0 | sort -z | xargs -0 sha256sum; } | sort -k2 | tee /dev/stderr | sha256sum | cut -d' ' -f1
