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
spacetime describe --server "$server_url" --anonymous --json starfield-catalog >"$starfield_tmp/catalog.json"
curl -fsS "$server_url/v1/database/starfield-catalog/schema?version=9" > "$starfield_tmp/catalog-v9.json"
printf 'Canonical schema export keys: '
python3 -c 'import json, sys; print(", ".join(json.load(open(sys.argv[1])).keys()))' "$starfield_tmp/catalog-v9.json"
if [[ "${CI:-}" == true ]]; then
  printf 'Hex GET /api/packages/starfield status: '
  curl -sS -o /dev/null -w '%{http_code}\n' https://hex.pm/api/packages/starfield
fi
python3 priv/starfield_generate.py "$starfield_tmp/catalog-v9.json" "$starfield_tmp/bindings"
(cd examples/probe && STARFIELD_SERVER="$server_url" gleam run)
