#!/bin/sh
set -eu
node=$1
export NEXT_TELEMETRY_DISABLED=1
if [ "${2:-}" = typecheck ]; then
  "$node" node_modules/typescript/bin/tsc --noEmit
  echo 'Kykeon Next.js guest typecheck passed'
  exit 0
fi
"$node" node_modules/next/dist/bin/next build --webpack
"$node" node_modules/typescript/bin/tsc --noEmit
"$node" --test --test-isolation=none smoke.test.mjs
echo 'Kykeon Next.js guest smoke passed'
