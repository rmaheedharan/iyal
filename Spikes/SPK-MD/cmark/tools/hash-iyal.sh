#!/bin/sh
# SHA-256 of the IYAL-authored C files under Sources/CCmarkGFM (gen/ headers, shim, include header): sha256 of the
# sorted "<file sha256>  <relative path>" list. Run from the cmark/ spike directory. Works with sha256sum or shasum.
set -eu
LC_ALL=C
export LC_ALL
if command -v sha256sum >/dev/null 2>&1; then H="sha256sum"; else H="shasum -a 256"; fi
{ find Sources/CCmarkGFM/gen Sources/CCmarkGFM/shim Sources/CCmarkGFM/include -type f -print0 | sort -z | xargs -0 $H; } | sort -k2 | tee /dev/stderr | $H | cut -d' ' -f1
