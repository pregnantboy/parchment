#!/bin/bash
# The version a merge to main is released as: one after the last v* tag, or the MARKETING_VERSION in
# project.yml when that is higher. Prints nothing when the commit is already part of a release.
#
#   next-version.sh                  the version
#   next-version.sh notes <version>  its notes: .github/release-notes/<version>.md, else the
#                                    commits since the last release
set -euo pipefail
cd "$(dirname "$0")/.."

last=$(git tag --list 'v*' | { grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' || true; } | sort -V | tail -1)

if [ "${1-}" = notes ]; then
  file=".github/release-notes/$2.md"
  if [ -f "$file" ]; then cat "$file"; else git log --no-merges --format='- %s' ${last:+"$last.."}HEAD; fi
  exit
fi

[ -z "$last" ] || ! git merge-base --is-ancestor HEAD "$last" || exit 0
asked=$(sed -nE 's/^ *MARKETING_VERSION: *"?([0-9]+\.[0-9]+\.[0-9]+)"? *$/\1/p' project.yml)
[ -n "$asked" ] || { echo "project.yml has no MARKETING_VERSION like 2.0.0" >&2; exit 1; }
IFS=. read -r major minor patch <<< "${last#v}"
next="${major:-0}.${minor:-0}.$((${patch:-0} + 1))"
printf '%s\n' "$asked" "$next" | sort -V | tail -1
