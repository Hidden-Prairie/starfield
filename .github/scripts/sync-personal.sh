#!/usr/bin/env bash
set -euo pipefail

summary() {
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    printf '%s\n' "$@" >> "$GITHUB_STEP_SUMMARY"
  fi
}

fail() {
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    printf '::error title=Starfield sync::%s\n' "$1"
  else
    printf '%s\n' "$1" >&2
  fi
  summary "### Starfield sync stopped" "" "$1" ""
}

# Run from the root of the public repository with a checkout of the private
# repository as the only argument. Fetch locally so git apply can use the
# private file versions as a merge base without publishing private commits.
if ! git fetch --no-tags "${1:?path to source checkout required}" HEAD; then
  fail 'Could not fetch personal main from the source checkout. No changes were pushed.'
  exit 1
fi
tip=$(git rev-parse FETCH_HEAD)
base=$(git log --first-parent -n 1 --grep='^Starfield-Source: [0-9a-f]\{40\}$' \
  --format='%(trailers:key=Starfield-Source,valueonly)' HEAD)

if [[ ! "$base" =~ ^[0-9a-f]{40}$ ]]; then
  fail 'Organization main has no valid Starfield-Source checkpoint. No changes were pushed.'
  exit 1
fi
if ! git merge-base --is-ancestor "$base" "$tip"; then
  fail 'Personal main no longer contains the last published source commit. No changes were pushed.'
  exit 1
fi

patch=$(mktemp)
trap 'rm -f "$patch"' EXIT
git diff --binary --full-index --no-renames --no-ext-diff --no-textconv \
  "$base" "$tip" -- README.md LICENSE gleam.toml assets examples fixtures priv scripts site src test tests \
  ':(exclude,glob)**/.env*' > "$patch"

if [[ ! -s "$patch" ]]; then
  echo 'No new project changes to publish.'
  summary 'No new project changes to publish.'
  exit 0
fi

if ! git apply --quiet --3way --index "$patch"; then
  conflicts=$(git -c core.quotePath=true diff --name-only --diff-filter=U)
  if [[ -n "$conflicts" ]]; then
    fail 'Personal changes overlap with organization edits. No changes were pushed.'
    printf 'Conflicting files:\n%s\n' "$conflicts"
    summary 'Conflicting files:' '' "$(printf '%s\n' "$conflicts" | sed 's/^/    /')"
    summary '' 'See [the sync guide](https://github.com/Hidden-Prairie/starfield/blob/main/.github/STARFIELD-SYNC.md) for recovery steps.'
  else
    fail 'Git could not apply the project changes. See the publish step log. No changes were pushed.'
  fi
  exit 1
fi

subject='Sync project changes from personal main'
if git diff --cached --quiet; then
  subject='Record already published project changes'
fi

# Even an empty publication must advance the checkpoint if the personal patch
# was nonempty. Otherwise the next edit would merge against the old version.
git -c user.name='github-actions[bot]' \
    -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
    commit --allow-empty -m "$subject" -m "Starfield-Source: $tip"
