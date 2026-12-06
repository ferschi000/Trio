#!/usr/bin/env bash
# Creates a candidate ref and incremental bundle locally without pushing or building the app.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
tag=${1:?Supply the official release tag}
output=${2:?Supply a report directory outside the checkout}
git check-ref-format "refs/tags/$tag"
mkdir -p "$output"
output=$(cd "$output" && pwd)
if [[ "$output" == "$PWD" || "$output" == "$PWD/"* ]]; then
    echo "Use a report directory outside the checkout." >&2
    exit 2
fi
if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
    echo "Use a clean index and working tree for integration." >&2
    exit 2
fi
base=$(git rev-parse HEAD)
# A private namespace avoids collisions with local tags from the fork.
git fetch --no-tags https://github.com/nightscout/Trio.git "refs/tags/$tag:refs/mytrio/official/$tag"
official=$(git rev-parse "refs/mytrio/official/$tag^{commit}")
branch="mytrio-integration/$tag-${base:0:12}"
printf 'Tag: %s\nUpstream: %s\nFork: %s\nCandidate branch: %s\n' "$tag" "$official" "$base" "$branch" > "$output/report.txt"
pinned=$(python3 -c 'import json; print(json.load(open("scripts/mytrio/upstream-policy.json"))["commit"])')
if ! git merge-base --is-ancestor "$pinned" "$official"; then
    echo "Official tag does not descend from the current approved upstream pin." | tee -a "$output/report.txt"
    exit 1
fi
git diff --name-status "$pinned" "$official" > "$output/upstream-paths.txt"
if git merge-base --is-ancestor "$official" "$base"; then
    echo "The official commit is already in the fork history." | tee -a "$output/report.txt"
    python3 scripts/mytrio/check-integrity.py 2>&1 | tee "$output/integrity.txt"
    bash scripts/mytrio/test-mode.sh 2>&1 | tee "$output/tests.txt"
    exit 0
fi
if ! git merge-tree --write-tree "$base" "$official" > "$output/merge.txt" 2>&1; then
    echo "Merge conflicts or merge error. No branch or bundle created." | tee -a "$output/report.txt"
    exit 1
fi
tree=$(head -n 1 "$output/merge.txt")
candidate=$(git -c user.name="myTrio integration" -c user.email="mytrio-integration@users.noreply.github.com" \
    commit-tree "$tree" -p "$base" -p "$official" -m "Prepare official Trio $tag ($official)")
git branch "$branch" "$candidate"
git bundle create "$output/integration.bundle" "$branch" "^$base" "^$official"
git bundle verify "$output/integration.bundle" >> "$output/report.txt" 2>&1
# A prospective reference never updates the reviewed policy automatically.
integrity_status=0
python3 scripts/mytrio/check-integrity.py --candidate "$candidate" --reference "$official" 2>&1 | tee "$output/integrity.txt" || integrity_status=$?
# Compile the candidate's committed presentation test inputs without executing candidate scripts.
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
git archive "$candidate" Trio/MyTrio/MyTrioMode.swift TrioTests/MyTrio/MyTrioModeChecks.swift | tar -x -C "$scratch"
"${SWIFTC:-swiftc}" -module-cache-path "$scratch/module-cache" \
    "$scratch/Trio/MyTrio/MyTrioMode.swift" "$scratch/TrioTests/MyTrio/MyTrioModeChecks.swift" \
    -o "$scratch/check-mode" 2>&1 | tee "$output/tests.txt"
"$scratch/check-mode" 2>&1 | tee -a "$output/tests.txt"
exit "$integrity_status"
