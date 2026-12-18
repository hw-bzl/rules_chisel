#!/usr/bin/env bash
set -euo pipefail

output="$("$1")"
grep -qx "library: marker plugin ran" <<<"$output"
grep -qx "binary: marker plugin ran" <<<"$output"
