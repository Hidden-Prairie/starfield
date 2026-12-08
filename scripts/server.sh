#!/usr/bin/env bash
# Source this file from the repository root. The caller owns the EXIT trap.
server_version=2.17.0
server_url=http://127.0.0.1:3456
if ! command -v spacetime >/dev/null && [[ "${CI:-}" == true ]]; then
  curl --fail --silent --show-error https://install.spacetimedb.com | sh -s -- --yes
  export PATH="$HOME/.local/bin:$PATH"
fi
if ! command -v spacetime >/dev/null; then
  printf '%s\n' 'Install the SpacetimeDB CLI before running this script.' >&2
  exit 1
fi
if [[ "${CI:-}" == true ]]; then
  if ! spacetime version list | grep -Fq "$server_version"; then
    spacetime version install "$server_version"
  fi
  spacetime version use "$server_version"
fi
cli_version=$(spacetime --version 2>&1)
printf '%s\n' "$cli_version"
if ! grep -Fq "$server_version" <<<"$cli_version"; then
  printf 'Activate SpacetimeDB %s before running the suite.\n' "$server_version" >&2
  exit 1
fi
if curl -fsS --max-time 1 "$server_url/v1/ping" >/dev/null 2>&1; then
  printf '%s\n' 'Port 3456 already has a running SpacetimeDB server. Stop it before running the isolated suite.' >&2
  exit 1
fi
spacetime start --listen-addr 127.0.0.1:3456 --data-dir "$starfield_tmp/data" >"$starfield_tmp/server.log" 2>&1 &
server_pid=$!
for ((attempt = 0; attempt < 50; attempt++)); do
  if curl -fsS "$server_url/v1/ping" >/dev/null 2>&1; then
    break
  fi
  if ! kill -0 "$server_pid" 2>/dev/null || ((attempt == 49)); then
    cat "$starfield_tmp/server.log" >&2
    exit 1
  fi
  sleep 0.2
done

publish_fixture() {
  local fixture="$1" name="$2"
  (cd "fixtures/$fixture" && npm install --no-audit --no-fund)
  spacetime publish --server "$server_url" --anonymous --yes --module-path "fixtures/$fixture" "$name"
}
