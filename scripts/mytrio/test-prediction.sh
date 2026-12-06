#!/usr/bin/env bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT
"${SWIFTC:-swiftc}" -D MYTRIO_PREDICTION_TEST -module-cache-path "$tmp_dir/cache" \
  Trio/MyTrio/Prediction/{PredictionSnapshot,PredictionFixtures,PredictionEvaluation}.swift \
  TrioTests/MyTrio/PredictionChecks.swift -o "$tmp_dir/check-prediction"
"$tmp_dir/check-prediction"
