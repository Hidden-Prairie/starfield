#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
archive="$root/build/starfield-0.1.0.tar"
listing=$(mktemp)
trap 'rm -f "$listing"' EXIT
tar -tf "$archive"
tar -xOf "$archive" contents.tar.gz | tar -tzf - | tee "$listing"
for expected in LICENSE README.md gleam.toml priv/starfield_generate.py src/starfield.gleam src/starfield_session.erl; do
  grep -Fxq "$expected" "$listing"
done
if grep -Eq '^(fixtures|examples|site|tests|\.starfield-examples)/|__pycache__|node_modules|generated_reference' "$listing"; then
  printf '%s\n' 'Unexpected test, build, or third-party content in the release archive.' >&2
  exit 1
fi
