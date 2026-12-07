#!/bin/sh
# Model-free native coverage of the migrated parser, words and scanners.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
run=$here/build/soma-shell-native
mkdir -p "$run"
cat > "$run/check.sh" <<'GUEST'
set -eu
test "$(command echo direct)" = direct
test "$(command -p echo via-path)" = via-path
test "$(command -v printf)" = printf
test "$(command -V printf)" = 'printf is a shell builtin'
test "$(printf '%*.*s' 5 2 abcdef)" = '   ab'
test "$(printf '%*s' -4 x)" = '   x'
test "$(printf '%+05d:%#06x' 3 15)" = '+0003:0x000f'
test "$(printf '%s,' one two three)" = 'one,two,three,'
test "$(printf '%b ignored' 'done\cafter')" = done
test "$(printf 'done\cafter %s' ignored)" = done
test "$(printf '%u' -1)" = -1
test "$(printf '%.2f:%.2E:%.2G' 1.25 1.25 1.25)" = '1.25:1.25E+00:1.2'
test "$(printf '\123\0123\x41')" = SSA
set +e
numeric_output=$(printf '%d:%d' nope 2 2>/tmp/printf-errors)
numeric_status=$?
set -e
test "$numeric_output" = '0:2'
test "$numeric_status" -eq 1
test "$(cat /tmp/printf-errors)" = 'printf: nope: invalid number'
command -p
command ''
scoped=outside
scoped_function() {
  local scoped=inside temporary_local
  temporary_local=created
  test "$scoped" = inside
  test "$temporary_local" = created
}
scoped_function
test "$scoped" = outside
test "${temporary_local+present}" = ''
saved_flags=$-
(set +eu; set -o pipefail; :)
test "$-" = "$saved_flags"
set -- one 'two words' three
shift -1
test "$#" -eq 3
shift 1
test "$1" = 'two words'
set +e
set -o pipefail
false | true
pipeline_status=$?
set +o pipefail
test "$pipeline_status" -eq 1
trap_output=$(sh -c 'trap "printf trapped" EXIT; exit 5')
trap_status=$?
test "$trap_output" = trapped
test "$trap_status" -eq 5
sh -c 'exit -1'
negative_exit=$?
test "$negative_exit" -eq 255
set -e
value='a b'
value+=' c'
test "$value" = 'a b c'
answer=$(printf '%s' 'quoted ) ${literal}')
test "$answer" = 'quoted ) ${literal}'
unset outer inner
answer=${outer:-${inner:-nested}}
test "$answer" = nested
quote=$(printf '%q' "$value")
eval "roundtrip=$quote"
test "$roundtrip" = "$value"
value=$(printf 'line\n\ttab\047quote\\slash')
quote=$(printf '%q' "$value")
eval "roundtrip=$quote"
test "$roundtrip" = "$value"
test $'\x41\101' = AA
HOME=/tmp
test ~ = /tmp
value=~:/bin
test "$value" = /tmp:/bin
x=7
test "$((x+=(x=4)))" -eq 8
test "$((x++ + ++x))" -eq 18
test "$x" -eq 10
test "$((0 && (x=99,1/0)))" -eq 0
test "$((1 || (x=99,1/0)))" -eq 1
test "$x" -eq 10
test "$((1<<64))" -eq 1
test "$((-1>>64))" -eq -1
test "$((2**3**2))" -eq 512
test "$((16#FF))" -eq 255
unset parameter_default
answer=${parameter_default:=fallback}
test "$answer" = fallback
test "$parameter_default" = fallback
parameter='Abc abc.txt'
test "${parameter//abc/X}" = 'Abc X.txt'
test "${parameter^^}" = 'ABC ABC.TXT'
test "${parameter:1:3}" = 'bc '
test "${parameter#* }" = abc.txt
test "${parameter%.*}" = 'Abc abc'
x=0
test "${parameter:(x=2,1/0):3}" = Abc
test "$x" -eq 2
indirect=parameter
test "${!indirect}" = "$parameter"
set -- one 'two words' ''
set -- "$@"
test "$#" -eq 3
test "$2" = 'two words'
test "$3" = ''
IFS=:
fields=':a::b:'
set -- $fields
test "$#" -eq 4
test "$1" = ''
test "$2" = a
test "$3" = ''
test "$4" = b
unset IFS
fields=''
set -- $fields
test "$#" -eq 0
set -- "$fields"
test "$#" -eq 1
test "$(printf 'a\nb\n\n')" = $'a\nb'
set -- one 'two words' last
test "${@:2:1}" = 'two words'
emit() {
  for item in one two; do
    case "$item" in
      one) printf '%s' A ;;
      two) printf '%s' B ;;
    esac
  done
}
test "$(emit)" = AB
cat <<'EOF' > /tmp/literal
literal ${value} )
EOF
test "$(cat /tmp/literal)" = 'literal ${value} )'
heredoc_value=expanded
cat <<EOF > /tmp/soma-unquoted-heredoc
$heredoc_value \$heredoc_value
EOF
test "$(cat /tmp/soma-unquoted-heredoc)" = 'expanded $heredoc_value'
test "$(basename -s .txt /tmp/example.txt)" = example
test "$(dirname /tmp/example.txt)" = /tmp
test "$(type -t printf)" = builtin
soma_lookup_function() { :; }
test "$(type -t soma_lookup_function)" = function
test -e "$(which sh)"
test "$(printf first | tee /tmp/soma-tee)" = first
printf second | tee -a /tmp/soma-tee > /tmp/soma-tee-output
test "$(cat /tmp/soma-tee)" = firstsecond
test "$(cat /tmp/soma-tee-output)" = second
printf 'one\ntwo\n' > /tmp/soma-numbered
test "$(nl /tmp/soma-numbered)" = $'     1\tone\n     2\ttwo'
test "$(yes repeated | wc -l)" -eq 1000
source_before=outside
test "$(env -i source_before=inside printenv source_before)" = inside
test "$source_before" = outside
printf 'source_value=$1; return 3\n' > /tmp/soma-source
set -- saved-position
set +e
source /tmp/soma-source sourced-position
source_status=$?
set -e
test "$source_status" -eq 3
test "$source_value" = sourced-position
test "$1" = saved-position
mkdir -p /tmp/soma-directory/child
test "$(cd /tmp/soma-directory; cd child; pwd)" = /tmp/soma-directory/child
test "$(cd /tmp/soma-directory; cd child; cd -)" = /tmp/soma-directory
test "$(uname -s)" = Linux
test "$(uname -m)" = aarch64
test "$(whoami)" = agent
test "$(hostname)" = mirage
test "$(nproc)" = 1
test "$(id -un)" = agent
test "$(timeout -s TERM 1 printf timed)" = timed
test "$(command time -p printf measured 2>/tmp/soma-time)" = measured
grep -q real /tmp/soma-time
sleep 0
mkdir -p /tmp/globs/sub
touch /tmp/globs/one.ml /tmp/globs/two.txt /tmp/globs/sub/deep.ml
test "$(printf '%s' /tmp/globs/*.ml)" = /tmp/globs/one.ml
touch /tmp/globs/.hidden.ml
test "$(printf '%s' /tmp/globs/*/)" = /tmp/globs/sub/
test "$(printf '%s' /tmp/globs/*/*.ml)" = /tmp/globs/sub/deep.ml
test "$(printf '%s' /tmp/globs/.*.ml)" = /tmp/globs/.hidden.ml
filename=abc.txt
test "${filename%.*}" = abc
test "${filename#*.}" = txt
case "$filename" in [[:alpha:]]*.txt) : ;; *) exit 1 ;; esac
case x in
  "$(printf x; printf a > /tmp/case-expanded)"|"$(printf y; printf b >> /tmp/case-expanded)") case_result=matched ;;
  "$(touch /tmp/case-unvisited; printf x)") exit 1 ;;
esac
test "$case_result" = matched
test "$(cat /tmp/case-expanded)" = ab
test ! -e /tmp/case-unvisited
redirect_output=$({ printf out; printf err >&2; } 2>&1 > /tmp/redirect-order)
test "$redirect_output" = err
test "$(cat /tmp/redirect-order)" = out
{ printf out; printf err >&2; } > /tmp/redirect-shared 2>&1
test "$(cat /tmp/redirect-shared)" = outerr
test "$(find /tmp/globs -name '*.ml' | wc -l)" -eq 3
test "$(printf 'aZ9' | tr '[:lower:]' '[:upper:]')" = AZ9
test "$(printf 'a\nb\na\n' | sed -n '0,/b/p')" = $'a\nb'
test "$(printf 'ab ab\n' | sed -E 's/(a)(b)/\U\2\1\E/g')" = 'BA BA'
test "$(printf 'ab\n' | sed 's/x*/_/g')" = '_a_b_'
test "$(printf 'a\nb\n' | sed -n '1h;2{H;g;p}')" = $'a\nb'
test "$(printf 'a\nb\n' | sed -n 's/a/A/;t done;d;:done;p')" = A
test "$(printf 'a\n' | sed -n 's/a/A/gpw /tmp/sed-written')" = A
test "$(cat /tmp/sed-written)" = A
test "$(printf 'a\nb\n' | sed '2c changed')" = $'a\nchanged'
printf 'a\na\nb\nc\n' > /tmp/textutil-left
printf 'a\nc\nd\n' > /tmp/textutil-right
test "$(head -n -1 /tmp/textutil-left | tail -n +2)" = $'a\nb'
test "$(uniq -d /tmp/textutil-left)" = a
test "$(printf 'a:b:c\nx:y:z\n' | cut -d : -f 1,3)" = $'a:c\nx:z'
test "$(printf 'abbaac\n' | tr -s ab XY)" = $'XYXc'
test "$(printf 'ab\ncd' | rev)" = $'ba\ndc'
test "$(tac /tmp/textutil-right)" = $'d\nc\na'
test "$(paste -s -d , /tmp/textutil-right)" = 'a,c,d'
test "$(comm -12 /tmp/textutil-left /tmp/textutil-right)" = $'a\nc'
cmp -s /tmp/textutil-left /tmp/textutil-left
test "$(wc -l < /tmp/textutil-left)" -eq 4
test "$(printf 'x 10\ny 2\nz 02\n' | sort -s -k 2,2n)" = $'y 2\nz 02\nx 10'
test "$(printf 'v10\nv2\nv01\n' | sort -V)" = $'v01\nv2\nv10'
test "$(expr 2 + 3 '*' 4)" -eq 14
test "$(expr substr abcdef 2 3)" = bcd
[[ ab12 =~ ([a-z]+)([0-9]+) ]]
test "${BASH_REMATCH[0]}" = ab12
test "${BASH_REMATCH[1]}" = ab
test "${BASH_REMATCH[2]}" = 12
eager_predicate=0
if [[ '' && eager_predicate=7 -eq 7 ]]; then exit 1; fi
test "$eager_predicate" -eq 7
test -f /tmp/literal
test /tmp/literal -ef /tmp/literal
printf 'a\nb\nc\n' > /tmp/diff-old
printf 'a\nB\nc\n' > /tmp/diff-new
set +e
diff_output=$(diff /tmp/diff-old /tmp/diff-new)
diff_status=$?
set -e
test "$diff_status" -eq 1
test "$diff_output" = $'2c2\n< b\n---\n> B'
test "$(diff -U0 /tmp/diff-old /tmp/diff-new | grep '^@@')" = '@@ -2 +2 @@'
test "$(diff -i /tmp/diff-old /tmp/diff-new)" = ''
mkdir -p /tmp/diff-tree-old/sub /tmp/diff-tree-new/sub
printf 'old\n' > /tmp/diff-tree-old/sub/file
printf 'new\n' > /tmp/diff-tree-new/sub/file
set +e
diff -r /tmp/diff-tree-old /tmp/diff-tree-new > /tmp/diff-tree-output
directory_diff_status=$?
set -e
test "$directory_diff_status" -eq 1
grep -qF 'diff -r /tmp/diff-tree-old/sub/file /tmp/diff-tree-new/sub/file' /tmp/diff-tree-output
grep -qF '< old' /tmp/diff-tree-output
grep -qF '> new' /tmp/diff-tree-output
test "$(printf 'first\nsecond\n' | head -n 1 | tr '[:lower:]' '[:upper:]')" = FIRST
test "$(sh -e -c 'false && printf skipped; printf survived')" = survived
test "$(sh -e -c 'if false; then exit 9; fi; printf survived')" = survived
test "$(sh -e -c '! true; printf survived')" = survived
set +e
sh -e -c 'true && false'
conditional_failure=$?
set -e
test "$conditional_failure" -eq 1
test "$(printf 'a\nb\n' | while read line; do for item in 1 2; do printf '%s%s' "$line" "$item"; continue 2; done; done)" = a1b1
test "$(printf 'a\nb\n' | while read line; do for item in 1 2; do if test "$line" = b; then break 2; fi; printf '%s%s' "$line" "$item"; done; done)" = a1a2
test "$(date -d '@0' '+%Y-%m-%d %H:%M:%S %j')" = '1970-01-01 00:00:00 001'
test "$(date -d '@1.125' '+%s:%N')" = '1:125000000'
test "$(date -d '2000-02-29 12:34:56' '+%F %T %j %A')" = '2000-02-29 12:34:56 060 Tuesday'
test "$(seq -w -s, -2 2)" = '-2,-1,00,01,02'
test "$(seq -f '%04.1f' -s : 1 .5 2)" = '01.0:01.5:02.0'
test "$(printf 'cat scatter\nCat cat\n' | grep -iw cat)" = $'cat scatter\nCat cat'
test "$(printf 'abc123\nno\n' | rg '^[a-z]+\d{3}$')" = abc123
test "$(printf 'abAB\n' | rg -o '(?i:ab)')" = $'ab\nAB'
test "$(printf 'aZ9\n' | grep '^[[:alpha:]]*[[:digit:]]$')" = aZ9
test "$(printf 'a\nmatch\nc\nskip1\nskip2\nx\nmatch\nz\n' | grep -n -C1 match)" = $'1-a\n2:match\n3-c\n--\n6-x\n7:match\n8-z'
printf 'ab\n' > /tmp/search-replace
test "$(rg -o -r '$2-$1' '(a)(b)' /tmp/search-replace)" = b-a
mkdir -p /tmp/search-select
printf 'needle\n' > /tmp/search-select/keep.ml
printf 'needle\n' > /tmp/search-select/skip.txt
printf '*.txt\n' > /tmp/search-select/.ignore
test "$(rg --files -g '*.ml' /tmp/search-select)" = /tmp/search-select/keep.ml
test "$(find /tmp/search-select -name '*.ml' -type f -size +0c -print)" = /tmp/search-select/keep.ml
# Exercise canonical, lexical, missing-tail and unfollowed symlink paths.
mkdir -p /tmp/soma-paths/existing
printf content > /tmp/soma-paths/existing/file
ln -s existing/file /tmp/soma-paths/link
test "$(readlink /tmp/soma-paths/link)" = existing/file
test "$(realpath -e /tmp/soma-paths/link)" = /tmp/soma-paths/existing/file
test "$(realpath --relative-to=/tmp/soma-paths /tmp/soma-paths/link)" = existing/file
test "$(realpath -m /tmp/soma-paths/missing/deep)" = /tmp/soma-paths/missing/deep
test "$(realpath -s /tmp/soma-paths/link)" = /tmp/soma-paths/link
set +e
realpath -eq /tmp/soma-paths/missing > /tmp/soma-paths/result 2> /tmp/soma-paths/error
path_status=$?
set -e
test "$path_status" -eq 1
test "$(cat /tmp/soma-paths/result)" = ''
test "$(cat /tmp/soma-paths/error)" = ''
temporary_file=$(mktemp /tmp/soma-temp.XXX)
test -f "$temporary_file"
temporary_directory=$(mktemp -d /tmp/soma-temp-dir.XXX)
test -d "$temporary_directory"
rm "$temporary_file"
rmdir "$temporary_directory"
printf abc > /tmp/checksum-input
# Exercise original link sharing and ignored file-mutation options.
printf old > /tmp/soma-hard-source
ln /tmp/soma-hard-source /tmp/soma-hard-link
test "$(stat -c '%h' /tmp/soma-hard-source)" = 2
test "$(stat -c '%i' /tmp/soma-hard-source)" = "$(stat -c '%i' /tmp/soma-hard-link)"
printf next > /tmp/soma-hard-link
test "$(cat /tmp/soma-hard-source)" = next
mkdir -m 700 /tmp/soma-ignored-mode
test "$(stat -c '%a' /tmp/soma-ignored-mode)" = 755
touch -r /tmp/soma-missing-reference /tmp/soma-ignored-reference
test -f /tmp/soma-ignored-reference
rm -d /tmp/soma-ignored-mode
rm /tmp/soma-ignored-reference
# Exercise Source listing, recursive permission changes and file classification.
mkdir -p /tmp/soma-list/sub
printf text > /tmp/soma-list/b
printf longer-text > /tmp/soma-list/z
chmod 640 /tmp/soma-list/b
chmod u+x /tmp/soma-list/b
test "$(stat -c '%a' /tmp/soma-list/b)" = 740
test "$(ls -F /tmp/soma-list)" = $'b*\nsub/\nz'
test "$(ls -S /tmp/soma-list)" = $'sub\nz\nb'
chmod -R o+x /tmp/soma-list
test "$(stat -c '%a' /tmp/soma-list/b)" = 741
test "$(file /tmp/soma-list/b)" = '/tmp/soma-list/b: ASCII text'
test "$(file /tmp/soma-list/sub)" = '/tmp/soma-list/sub: directory'
printf '#!/usr/bin/env python3\n' > /tmp/soma-script-file
test "$(file /tmp/soma-script-file)" = '/tmp/soma-script-file: python3 script, ASCII text executable'
# Exercise Source stat formatting and completion-category dispatch in the VM.
test "$(stat --printf='%s:%F:%n' /tmp/checksum-input)" = '3:regular file:/tmp/checksum-input'
ln -s checksum-input /tmp/soma-stat-link
test "$(stat -c '%F' /tmp/soma-stat-link)" = 'symbolic link'
test "$(stat -L -c '%F' /tmp/soma-stat-link)" = 'regular file'
soma_completion_name=value
test "$(compgen -v soma_completion_)" = soma_completion_name
test "$(compgen -b printf)" = printf
test "$(compgen -k if)" = if
set +e
stat /tmp/soma-stat-absent > /tmp/soma-stat-out 2> /tmp/soma-stat-error
stat_status=$?
compgen -- no-matching-category > /tmp/soma-compgen-out
compgen_status=$?
set -e
test "$stat_status" -eq 1
test "$compgen_status" -eq 1
test "$(cat /tmp/soma-compgen-out)" = ''
grep -qF "stat: cannot statx '/tmp/soma-stat-absent': No such file or directory" /tmp/soma-stat-error
test "$(find /tmp/checksum-input -size 3c -printf '%f:%s:%y:%Y')" = 'checksum-input:3:f:f'
test "$(md5sum /tmp/checksum-input)" = '900150983cd24fb0d6963f7d28e17f72  /tmp/checksum-input'
md5sum /tmp/checksum-input > /tmp/checksum-list
test "$(md5sum -c /tmp/checksum-list)" = '/tmp/checksum-input: OK'
printf 'wrong  /tmp/checksum-absent\n' > /tmp/checksum-list
set +e
checksum_output=$(md5sum -c --status /tmp/checksum-list)
checksum_status=$?
set -e
test "$checksum_status" -eq 1
test "$checksum_output" = '/tmp/checksum-absent: FAILED open or read'
unset PANTHEON_INBOX_URL PANTHEON_INBOX_TOKEN
set +e
pantheon-inbox status > /tmp/pinbox-out 2> /tmp/pinbox-err
pinbox_status=$?
set -e
test "$pinbox_status" -eq 1
grep -qF 'pantheon-inbox: this VM has no Pantheon inbox' /tmp/pinbox-err
# Exercise newly migrated simple-command, launch, input and patch policies.
scoped_launch=outside
scoped_launch=inside sh -c 'test "$scoped_launch" = inside'
test "$scoped_launch" = outside
test "$(sh -c 'printf before; exec printf after; printf skipped')" = beforeafter
printf 'first:second' > /tmp/soma-delimited
read -d : delimited < /tmp/soma-delimited
test "$delimited" = first
apply_patch <<'SOMA_PATCH_ADD' > /tmp/soma-patch-output
*** Begin Patch
*** Add File: /tmp/soma-patch-created
+one
+two
*** End Patch
SOMA_PATCH_ADD
test "$(cat /tmp/soma-patch-created)" = $'one\ntwo'
apply_patch <<'SOMA_PATCH_MOVE' >> /tmp/soma-patch-output
*** Begin Patch
*** Update File: /tmp/soma-patch-created
*** Move to: /tmp/soma-patch-moved
@@
 one
-two
+three
*** End Patch
SOMA_PATCH_MOVE
test ! -e /tmp/soma-patch-created
test "$(cat /tmp/soma-patch-moved)" = $'one\nthree'
apply_patch <<'SOMA_PATCH_DELETE' >> /tmp/soma-patch-output
*** Begin Patch
*** Delete File: /tmp/soma-patch-moved
*** End Patch
SOMA_PATCH_DELETE
test ! -e /tmp/soma-patch-moved
# Exercise the Source-native PATH executor through actual guest consumers.
saved_path=$PATH
saved_cwd=$PWD
mkdir -p /tmp/soma-path-first /tmp/soma-path-second
printf 'return 17\n' > /tmp/soma-path-second/scope-probe
PATH=/tmp/soma-path-first:/tmp/soma-path-second
test "$(command -v scope-probe)" = /tmp/soma-path-second/scope-probe
set +e
source scope-probe
scope_status=$?
set -e
test "$scope_status" -eq 17
cd /tmp/soma-path-second
PATH=:/tmp/soma-path-first
test "$(command -v scope-probe)" = ./scope-probe
cd "$saved_cwd"
PATH=$saved_path
# Exercise generated environment executors in the same shell, so a subshell
# cannot hide a failure to restore the original environment.
scope_env=outside
export scope_env
env -i scope_env=temporary printenv scope_env > /tmp/soma-scope-env
test "$(cat /tmp/soma-scope-env)" = temporary
test "$scope_env" = outside
set +e
env scope_env=temporary false
scope_env_status=$?
printenv scope_env soma_scope_missing scope_env > /tmp/soma-scope-fold
scope_fold_status=$?
set -e
test "$scope_env_status" -eq 1
test "$scope_env" = outside
test "$scope_fold_status" -eq 1
test "$(cat /tmp/soma-scope-fold)" = $'outside\noutside'
export scope_env=changed
test "$(printenv scope_env)" = changed
set -- alpha 'two words'
test "$#" -eq 2
test "$1" = alpha
test "$2" = 'two words'
export > /tmp/soma-scope-export
set > /tmp/soma-scope-set
grep -qF 'scope_env=' /tmp/soma-scope-export
grep -qF 'scope_env=' /tmp/soma-scope-set
mkdir -p /tmp/transfer/into
cd /tmp/transfer
printf a > file
mv file into/
test "$(cat into/file)" = a
printf b > plain
set +e
mv plain missing/ 2>/tmp/transfer-error
missing_status=$?
cp into/file plain/ 2>>/tmp/transfer-error
onto_file_status=$?
set -e
test "$missing_status" -eq 1
test "$onto_file_status" -eq 1
test ! -e missing
test "$(cat plain)" = b
test "$(cat /tmp/transfer-error)" = "mv: cannot move 'plain' to 'missing/': Not a directory
cp: cannot create regular file 'plain/': Not a directory"
mkdir dir
mv dir renamed/
test -d renamed
test ! -e dir
mv into/file /tmp/
test -d /tmp
test "$(cat /tmp/file)" = a
cd /
printf '%s\n' 'soma-shell: ok'
GUEST
sh "$here/scripts/mkrootfs.sh" "$run/rootfs.tar" "$run/check.sh=/home/agent/check.sh"
sh "$here/scripts/run.sh" "$run/rootfs.tar" --stdin-null --console=screen --timeout=15 \
  --cmd='"/bin/sh /home/agent/check.sh"' > "$run/console.log" 2>&1
rg -F 'soma-shell: ok' "$run/console.log"
