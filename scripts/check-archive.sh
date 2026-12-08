#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
archive="$root/build/starfield-0.1.0.tar"
tar -tf "$archive"
tar -xOf "$archive" contents.tar.gz | tar -tzf - | tee /tmp/starfield-archive-files
for expected in LICENSE README.md gleam.toml priv/starfield_generate.py src/starfield.gleam src/starfield_session.erl; do
  grep -Fxq "$expected" /tmp/starfield-archive-files
done
if grep -Eq '^(fixtures|examples|tests)/|__pycache__|node_modules|generated_reference' /tmp/starfield-archive-files; then
  printf '%s\n' 'Unexpected test, build, or third-party content in the release archive.' >&2
  exit 1
fi
