#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
starfield_tmp=$(mktemp -d)
server_pid=
observer_pid=
proxy_pid=
reference="$starfield_tmp/generated_reference"
cleanup() {
  for child in "$observer_pid" "$proxy_pid" "$server_pid"; do
    if [[ -n "$child" ]]; then
      kill "$child" 2>/dev/null || true
      wait "$child" 2>/dev/null || true
    fi
  done
  if [[ -f "$starfield_tmp/observer.log" ]]; then
    cat "$starfield_tmp/observer.log"
  fi
  rm -rf "$starfield_tmp"
}
trap cleanup EXIT
source scripts/server.sh
publish_fixture catalog starfield-catalog
publish_fixture telemetry starfield-telemetry

for fixture in catalog telemetry; do
  curl -fsS "$server_url/v1/database/starfield-$fixture/schema?version=9" > "$starfield_tmp/$fixture.json"
done
spacetime describe --server "$server_url" --anonymous --json starfield-catalog > "$starfield_tmp/cli-catalog.json"

consumer="$starfield_tmp/consumer"
mkdir -p "$consumer/src" "$starfield_tmp/package"
tar -xOf "$root/build/starfield-0.1.0.tar" contents.tar.gz | tar -xz -C "$starfield_tmp/package"
cat > "$consumer/gleam.toml" <<'TOML'
name = "starfield_consumer"
target = "erlang"

[dependencies]
gleam_stdlib = ">= 1.0.0 and < 2.0.0"
gleam_erlang = ">= 1.3.0 and < 2.0.0"
starfield = { path = "../package" }
TOML
generate() {
  local fixture=$1 schema="$starfield_tmp/$1.json"
  python3 "$starfield_tmp/package/priv/starfield_generate.py" "$schema" "$consumer/src"
  cp "$consumer/src/starfield_bindings.gleam" "$starfield_tmp/$fixture-first.gleam"
  python3 "$starfield_tmp/package/priv/starfield_generate.py" "$schema" "$consumer/src"
  cmp "$starfield_tmp/$fixture-first.gleam" "$consumer/src/starfield_bindings.gleam"
}
generate catalog
cp examples/catalog/src/starfield_catalog.gleam "$consumer/src/"
(cd "$consumer" && gleam run -m starfield_catalog)

# Restore the initial state so the official observer sees the documented fixture.
spacetime call --server "$server_url" --anonymous starfield-catalog assign_quantity 1 10

python3 tests/drop_proxy.py "$starfield_tmp" &
proxy_pid=$!
spacetime generate --lang typescript --module-path fixtures/catalog --out-dir "$reference" --yes
ln -s "$root/fixtures/catalog/node_modules" "$starfield_tmp/node_modules"
cp fixtures/catalog/reference.mjs "$starfield_tmp/reference.mjs"
npm exec --prefix fixtures/catalog -- tsx "$starfield_tmp/reference.mjs" \
  "$server_url" "$starfield_tmp/official-ready" "$starfield_tmp/done" >"$starfield_tmp/observer.log" 2>&1 &
observer_pid=$!
for ((attempt = 0; attempt < 100; attempt++)); do
  if [[ -f "$starfield_tmp/official-ready" && -f "$starfield_tmp/proxy-ready" ]]; then break; fi
  kill -0 "$observer_pid"
  kill -0 "$proxy_pid"
  if ((attempt == 99)); then exit 1; fi
  sleep 0.1
done

rm "$consumer/src/starfield_catalog.gleam"
mv "$consumer/src/starfield_bindings.gleam" "$consumer/src/catalog_bindings.gleam"
generate telemetry
mv "$consumer/src/starfield_bindings.gleam" "$consumer/src/telemetry_bindings.gleam"
cp tests/catalog_live.gleam tests/starfield_test_ffi.erl "$consumer/src/"
if [[ -f tests/telemetry_live.gleam ]]; then
  cp tests/telemetry_live.gleam "$consumer/src/"
fi
(
  cd "$consumer"
  export STARFIELD_TEST_CONTROL="$starfield_tmp"
  gleam build
  gleam run -m catalog_live
  if [[ -f src/telemetry_live.gleam ]]; then gleam run -m telemetry_live; fi
)
touch "$starfield_tmp/done"
wait "$observer_pid"
observer_pid=

cat > "$consumer/src/invalid_call.gleam" <<'GLEAM'
import starfield
import catalog_bindings
pub fn wrong(client: starfield.Client) {
  catalog_bindings.call_assign_quantity(client, "wrong type", 10)
}
GLEAM
if (cd "$consumer" && gleam check) >"$starfield_tmp/wrong.log" 2>&1; then
  echo "The intentionally invalid example compiled" >&2
  exit 1
fi
grep -q 'Type mismatch' "$starfield_tmp/wrong.log"
grep -q '"wrong type"' "$starfield_tmp/wrong.log"
printf '%s\n' 'Incorrect reducer argument rejected by the Gleam compiler'
