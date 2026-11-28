#!/bin/sh
# Run the calculator on Linux ARM64 as a reference for future guest comparisons.
set -eu
if [ "$#" -ne 2 ]; then
    echo "usage: $0 VERIFIED_TOOLCHAIN OUTPUT_PARENT" >&2
    exit 2
fi
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
toolchain=$(CDPATH= cd -- "$1" && pwd)
run=$(mktemp -d "$2/typescript-reference.XXXXXX")
run=$(CDPATH= cd -- "$run" && pwd)
echo "Reference results: $run"
export PATH="$toolchain/node/node-v26.13.1-linux-arm64/bin:$PATH"
export npm_config_cache="$run/npm-cache" npm_config_update_notifier=false

(
    set -ex
    git -C "$here" rev-parse HEAD
    uname -sm
    sha256sum "$toolchain/typescript-toolchain.json"
    node --version
    node "$here/test/typescript/node-probe.mjs"
    npm --version
    cp -R "$here/test/typescript/calculator" "$run/calculator"
    cd "$run/calculator"
    npm cache add https://registry.npmjs.org/typescript/-/typescript-6.0.3.tgz
    npm ci --offline --ignore-scripts --no-audit --fund=false
    npm run typecheck
    npm run build
    test -s dist/calculator.d.ts
    npm test

    rm -r dist
    tsc7="$toolchain/typescriptLauncher/package/bin/tsc"
    node "$tsc7" --version
    node "$tsc7" --noEmit -p tsconfig.json
    node "$tsc7" -p tsconfig.json
    test -s dist/calculator.d.ts
    npm test

    rm -r dist
    cp calculator.ts calculator.ts.original
    printf 'export const broken: number = "wrong";\n' >> calculator.ts
    if npm run build > "$run/type-error-ts6.log" 2>&1; then
        exit 1
    fi
    grep -F TS2322 "$run/type-error-ts6.log"
    test ! -e dist
    if node "$tsc7" -p tsconfig.json > "$run/type-error-ts7.log" 2>&1; then
        exit 1
    fi
    grep -F TS2322 "$run/type-error-ts7.log"
    test ! -e dist
    mv calculator.ts.original calculator.ts

    npm run build
    cp calculator.test.mjs calculator.test.mjs.original
    sed 's/add(2, 3), 5/add(2, 3), 6/' calculator.test.mjs.original > calculator.test.mjs
    if npm test > "$run/test-error.log" 2>&1; then
        exit 1
    fi
    grep -F 'fail 1' "$run/test-error.log"
    mv calculator.test.mjs.original calculator.test.mjs
    npm test

    cp -R "$here/test/typescript/locked-dependency" "$run/locked-dependency"
    cd "$run/locked-dependency"
    if npm ci --offline --ignore-scripts --no-audit --fund=false > "$run/cache-miss.log" 2>&1; then
        exit 1
    fi
    grep -F ENOTCACHED "$run/cache-miss.log"
    npm cache add https://registry.npmjs.org/picocolors/-/picocolors-1.1.1.tgz
    npm ci --offline --ignore-scripts --no-audit --fund=false
    npm run typecheck
    npm run build
    npm test
) > "$run/reference.log" 2>&1
