#!/bin/sh
# Runs with the native Soma executable or inside the guest with /usr/bin/awk.
set -eu
awk_bin=${1:-awk}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
program='/^page : string := / {sub(/^page : string := "/, ""); on=1} on {if (sub(/"\.$/, "")) {print; exit} print}'
cat > first <<'INPUT'
Import Sandbox.
page : string := "<html>
<body>A. B</body>
INPUT
cat > second <<'INPUT'
</html>".
answer := something_else.
INPUT
printf '%s\n' '<html>' '<body>A. B</body>' '</html>' > expected
"$awk_bin" "$program" first second never-opened > result
cmp result expected
cat first second | "$awk_bin" "$program" > result
cmp result expected
printf '%s\n' 'page : string := "one line".' | "$awk_bin" "$program" > result
printf '%s\n' 'one line' > expected
cmp result expected
if "$awk_bin" '{unsupported}' first > result 2> error; then exit 1; fi
test -s error
