#!/usr/bin/env bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT
"${SWIFTC:-swiftc}" -module-cache-path "$tmp_dir/cache" \
  Trio/MyTrio/MyTrioMode.swift TrioTests/MyTrio/MyTrioModeChecks.swift -o "$tmp_dir/check-mode"
"$tmp_dir/check-mode"
