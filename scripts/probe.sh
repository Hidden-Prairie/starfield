#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
starfield_tmp=$(mktemp -d)
server_pid=
cleanup() {
  if [[ -n "$server_pid" ]]; then
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
  fi
  if [[ -n "${CI:-}" && -f "$starfield_tmp/server.log" ]]; then
    cp "$starfield_tmp/server.log" /tmp/starfield-server.log
  fi
  rm -rf "$starfield_tmp"
}
trap cleanup EXIT
if ! command -v spacetime >/dev/null && [[ "${CI:-}" == true ]]; then
  curl --fail --silent --show-error https://install.spacetimedb.com | sh -s -- --yes
  export PATH="$HOME/.local/bin:$PATH"
fi
source scripts/server.sh
publish_fixture catalog starfield-catalog
spacetime_version describe --server "$server_url" --anonymous --json starfield-catalog >"$starfield_tmp/catalog.json"
(cd examples/probe && STARFIELD_SERVER="$server_url" gleam run)
