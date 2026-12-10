#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

bash prepare.sh
gleam run -m lustre/dev build

# Lustre emits a root-relative bundle URL. Keep it relative to the HTML so
# the same build works at both / and a Pages project path like /starfield/.
sed -i.bak 's|src="/starfield_site.js"|src="./starfield_site.js"|' dist/index.html
rm dist/index.html.bak
if ! grep -Fq 'src="./starfield_site.js"' dist/index.html || [ ! -s dist/starfield_site.js ]; then
  printf '%s\n' 'The built page does not point to its JavaScript bundle.' >&2
  exit 1
fi
