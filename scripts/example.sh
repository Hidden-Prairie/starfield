#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

usage() {
  printf '%s\n' 'Usage: bash scripts/example.sh {stockroom_transfer|backstage_cue_board|cold_chain_monitor|starcatchers} [--reset]' >&2
  exit 2
}

example=${1:-}
case "$example" in
  stockroom_transfer) module=fixtures/catalog ;;
  backstage_cue_board|cold_chain_monitor|starcatchers) module="examples/$example/module" ;;
  *) usage ;;
esac
reset=()
case "${2:-}" in
  '') ;;
  --reset) reset+=(--delete-data=always) ;;
  *) usage ;;
esac
(( $# <= 2 )) || usage

server=${STARFIELD_SERVER:-http://127.0.0.1:3456}
if [[ ! "$server" =~ ^http://127\.0\.0\.1:[0-9]+$ ]]; then
  printf '%s\n' 'Use STARFIELD_SERVER=http://127.0.0.1:PORT for these local demos.' >&2
  exit 2
fi
port=${server#http://127.0.0.1:}
database="starfield-${example//_/-}"
# A server-issued owner can republish or reset this demo. Keep that login
# separate from the user's normal CLI profile, and make the files private.
config=${STARFIELD_EXAMPLE_CONFIG:-"$PWD/.starfield-examples/$port/cli.toml"}
schema=$(mktemp)
trap 'rm -f "$schema"' EXIT

(cd "$module" && npm install --no-audit --no-fund)
(
  umask 077
  mkdir -p "$(dirname "$config")"
  spacetime --config-path "$config" publish --server "$server" --yes ${reset[@]+"${reset[@]}"} \
    --module-path "$module" "$database"
)
spacetime --config-path "$config" describe --server "$server" --anonymous --json "$database" >"$schema"
python3 priv/starfield_generate.py "$schema" "examples/$example/src"
gleam format "examples/$example/src/starfield_bindings.gleam"
