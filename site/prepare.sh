#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Keep a still copy of the atlas without maintaining a second drawing.
sed '/<style>/,/<\/style>/d' site/assets/orbit.svg > site/assets/orbit-still.svg

gleam docs build

docs=site/assets/docs
rm -rf "$docs"
mkdir -p "$docs"
cp -R build/dev/docs/starfield/. "$docs/"

# Gleam expects HexDocs to supply this optional version selector script.
printf '%s\n' '// This site serves one version of the documentation.' > "$docs/docs_config.js"

# Gleam's source links target the release tag. Pages tracks the checked-out
# commit, which may predate the tag or contain changes since that release.
revision=$(git rev-parse HEAD)
find "$docs" -name '*.html' -exec sed -E -i.bak \
  "s|(https://github.com/Hidden-Prairie/starfield/blob/)v[0-9][^/\"]*/src/|\1${revision}/src/|g" {} +
find "$docs" -name '*.html.bak' -delete
