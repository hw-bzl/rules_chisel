#!/usr/bin/env bash
set -euo pipefail

firtool="$1"
version="$2"

"$firtool" --version | grep -q "CIRCT firtool-${version}\$"
