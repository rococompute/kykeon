#!/bin/sh
set -eu
node=$1
export NEXT_TELEMETRY_DISABLED=1
"$node" node_modules/next/dist/bin/next build --webpack
"$node" node_modules/typescript/bin/tsc --noEmit
"$node" --test smoke.test.mjs
echo 'Kykeon Next.js guest smoke passed'
