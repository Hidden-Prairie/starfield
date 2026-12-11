#!/usr/bin/env bash
set -euo pipefail

# Run from the root of the public repository with a checkout of the private
# repository as the only argument. Fetch locally so git apply can use the
# private file versions as a merge base without publishing private commits.
git fetch --no-tags "${1:?path to source checkout required}" HEAD
tip=$(git rev-parse FETCH_HEAD)
base=$(git log --first-parent -n 1 --grep='^Starfield-Source: [0-9a-f]\{40\}$' \
  --format='%(trailers:key=Starfield-Source,valueonly)' HEAD)

if [[ ! "$base" =~ ^[0-9a-f]{40}$ ]] || ! git merge-base --is-ancestor "$base" "$tip"; then
  echo 'Cannot find the last published source commit in the history of personal main.' >&2
  exit 1
fi

patch=$(mktemp)
trap 'rm -f "$patch"' EXIT
git diff --binary --full-index --no-renames --no-ext-diff --no-textconv \
  "$base" "$tip" -- README.md LICENSE gleam.toml assets examples fixtures priv scripts site src test tests \
  ':(exclude,glob)**/.env*' > "$patch"

if [[ ! -s "$patch" ]]; then
  echo 'No new project changes to publish.'
  exit 0
fi

if ! git apply --3way --index "$patch"; then
  echo 'Project changes conflict with the organization branch; no changes were pushed.' >&2
  exit 1
fi

if git diff --cached --quiet; then
  echo 'The project changes are already published.'
  exit 0
fi

git -c user.name='github-actions[bot]' \
    -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
    commit -m 'Sync project changes from personal main' -m "Starfield-Source: $tip"
