#!/usr/bin/env python3
"""Compare all tracked paths to an official pin, including gitlinks and file modes."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys


def git(*args):
    return subprocess.check_output(["git", *args])


def tracked_tree(revision):
    tree = {}
    for record in git("ls-tree", "-r", "-z", revision).split(b"\0"):
        if not record:
            continue
        metadata, path = record.split(b"\t", 1)
        mode, _, object_id = metadata.decode("ascii").split()
        tree[path.decode("utf-8", "surrogateescape")] = f"{mode} {object_id}"
    return tree


def changes(reference, candidate):
    return {
        path: [reference.get(path), candidate.get(path)]
        for path in sorted(reference.keys() | candidate.keys())
        if reference.get(path) != candidate.get(path)
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidate", default="HEAD")
    parser.add_argument("--reference", help="Preview against a prospective upstream commit")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    os.chdir(root)
    policy = json.loads((root / "scripts/mytrio/upstream-policy.json").read_text(encoding="utf-8"))
    pinned = policy["commit"]
    if re.fullmatch(r"[0-9a-f]{40}", pinned) is None:
        raise ValueError("The official reference must be pinned to a full commit SHA")
    reference = git("rev-parse", "--verify", f"{args.reference or pinned}^{{commit}}").decode().strip()
    candidate = git("rev-parse", "--verify", f"{args.candidate}^{{commit}}").decode().strip()
    actual = changes(tracked_tree(reference), tracked_tree(candidate))
    # The policy cannot contain its own Git object ID. Review it separately.
    actual.pop("scripts/mytrio/upstream-policy.json", None)
    expected = policy["reviewed_differences"]
    approved = {path: exception["entries"] for path, exception in expected.items()}
    violations = sorted(path for path in actual.keys() | approved.keys() if actual.get(path) != approved.get(path))
    print(f"Reference: {reference} | Candidate: {candidate}")
    print(f"Tracked path differences: {len(actual)} | Reviewed exceptions: {len(approved)}")
    for path in violations:
        print(f"REVIEW REQUIRED {path!r}: actual={actual.get(path)!r}, reviewed={approved.get(path)!r}")
    if violations:
        return 1
    print("PASS: all other tracked files, Git submodule pins, links and modes are identical")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print(f"Integrity check could not run: {error}", file=sys.stderr)
        sys.exit(2)
