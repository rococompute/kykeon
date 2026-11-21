The shell language itself: arguments, variables, expansions, control flow,
options.  Format: see shell_test.ml.  Cases tagged [bash] behave the same
under GNU bash 3.2+; `shell_test.exe --bash core.sh` checks them against the
host's bash.

=== [bash] echo
echo hello world
--- stdout
hello world

=== [bash] script arguments
printf 'echo "args=$# one=$1 sum=$(($1 + $2))"\n' > t.sh
sh t.sh 2 3
--- stdout
args=2 one=2 sum=5

=== [bash] bash -c arguments: $0 then $1...
bash -c 'echo "$0|$1|$2|$#"' prog a 'b c'
--- stdout
prog|a|b c|2

=== [bash] "$@" keeps each argument
printf 'for a in "$@"; do echo "[$a]"; done\n' > t.sh
bash t.sh 'x y' z ''
--- stdout
[x y]
[z]
[]

=== [bash] $* and unquoted $@ split
set -- 'a b' c
for x in $*; do echo "<$x>"; done
echo "$*"
--- stdout
<a>
<b>
<c>
a b c

=== [bash] shift and $#
set -- 1 2 3 4
shift 2
echo "$# $1 $@"
--- stdout
2 3 3 4

=== [bash] a script run with sh does not change the caller
printf 'cd /tmp; X=inner; echo in:$X\n' > t.sh
X=outer
sh t.sh
echo "$X $(pwd)"
--- stdout
in:inner
outer /work

=== [bash] set -e stops at a failing command
bash -c 'set -e; echo a; false; echo b'
echo rc=$?
--- stdout
a
rc=1

=== [bash] set -e spares conditions and && lists
set -e
if false; then echo no; fi
false || echo recovered
false && echo no
! true
while false; do :; done
echo still here
--- stdout
recovered
still here

=== [bash] set -e in a function body
bash -c 'set -e; f() { false; echo after; }; f; echo done'
echo rc=$?
--- stdout
rc=1

=== set -u reports unbound variables (bash 4+: status 1)
bash -c 'set -u; echo "${UNSET_THING:-default}"; echo $UNSET_THING; echo never' 2>/dev/null
echo rc=$?
--- stdout
default
rc=1

=== set -u message
set -u
echo $nope
--- stderr
sh: nope: unbound variable
--- status 1

=== [bash] set -o pipefail
false | true; echo plain=$?
set -o pipefail
false | true; echo pipefail=$?
true | (exit 3) | true; echo three=$?
--- stdout
plain=0
pipefail=1
three=3

=== set -x traces commands
set -x
x=1
echo "a b" $x
--- stdout
a b 1
--- stderr
+ x=1
+ echo 'a b' 1

=== [bash] set -euo pipefail combined
bash -c 'set -euo pipefail; echo ok; grep -q nothing /dev/null | cat; echo unreachable'
echo rc=$?
--- stdout
ok
rc=1

=== [bash] break and continue
for i in 1 2 3 4 5; do
  if [ $i = 2 ]; then continue; fi
  if [ $i = 4 ]; then break; fi
  echo $i
done
--- stdout
1
3

=== [bash] break 2 leaves both loops
for a in x y; do
  for b in 1 2 3; do
    [ $b = 2 ] && break 2
    echo $a$b
  done
done
echo end
--- stdout
x1
end

=== [bash] while loop with counter and continue
i=0
while [ $i -lt 5 ]; do
  i=$((i+1))
  [ $((i % 2)) -eq 0 ] && continue
  echo $i
done
--- stdout
1
3
5

=== [bash] until loop
n=3
until [ $n -eq 0 ]; do echo $n; n=$((n-1)); done
--- stdout
3
2
1

=== [bash] return from a function
f() { echo in; return 3; echo never; }
f
echo rc=$?
--- stdout
in
rc=3

=== [bash] return inside a loop inside a function
first_even() { for x in "$@"; do if [ $((x % 2)) = 0 ]; then echo $x; return 0; fi; done; return 1; }
first_even 3 5 8 10
first_even 1 3 || echo none
--- stdout
8
none

=== [bash] local variables are scoped
x=global
f() { local x=inner; echo "f:$x"; g; }
g() { echo "g:$x"; }
f
echo "after:$x"
--- stdout
f:inner
g:inner
after:global

=== [bash] local without value, and unset afterwards
f() { local y; y=set; echo "in:$y"; }
f
echo "out:${y-unset}"
--- stdout
in:set
out:unset

=== [bash] function arguments do not clobber the script's
set -- outer1 outer2
f() { echo "f:$1 $#"; }
f inner
echo "main:$1 $#"
--- stdout
f:inner 1
main:outer1 2

=== [bash] recursion
fact() { if [ $1 -le 1 ]; then echo 1; else echo $(( $1 * $(fact $(($1 - 1))) )); fi; }
fact 6
--- stdout
720

=== [bash] subshell does not leak variables or cwd
x=1
(x=2; cd /tmp; echo "in:$x $(pwd)")
echo "out:$x $(pwd)"
--- stdout
in:2 /tmp
out:1 /work

=== [bash] command substitution does not leak
y=a
z=$(y=b; cd /; echo $y)
echo "$y $z $(pwd)"
--- stdout
a b /work

=== [bash] pipeline stages do not leak
v=1
echo x | { read v; echo "got $v"; }
echo "v=$v"
--- stdout
got x
v=1

=== [bash] exit in a subshell
(exit 4)
echo rc=$?
(echo a; exit 0; echo b)
--- stdout
rc=4
a

=== [bash] prefix assignment is temporary
X=perm
X=temp sh -c 'echo "child:$X"'
echo "after:$X"
--- stdout
child:temp
after:perm

=== [bash] prefix assignment is exported to the command
FOO=bar env | grep '^FOO='
echo "[${FOO-}]"
--- stdout
FOO=bar
[]

=== [bash] plain assignment persists
A=1 B=2
echo $A$B
--- stdout
12

=== [bash] ${var:-default} expands its word
y=fallback
echo "${x:-$y}" "${x:-a b}" "${x-dash}"
x=
echo "[${x:-empty}] [${x-unset}]"
--- stdout
fallback a b dash
[empty] []

=== [bash] ${var:=value} assigns
echo "${z:=assigned}"
echo "$z"
--- stdout
assigned
assigned

=== [bash] ${var:+alt}
a=1
echo "[${a:+yes}] [${b:+yes}]"
--- stdout
[yes] []

=== [bash] ${#var}
s=hello
echo ${#s}
--- stdout
5

=== [bash] prefix and suffix removal
f=/path/to/archive.tar.gz
echo "${f##*/}"
echo "${f#*/}"
echo "${f%.*}"
echo "${f%%.*}"
echo "${f%/*}"
--- stdout
archive.tar.gz
path/to/archive.tar.gz
/path/to/archive.tar
/path/to/archive
/path/to

=== [bash] removal with a variable pattern
ext=.txt
n=notes.txt
echo "${n%$ext}"
--- stdout
notes

=== [bash] substitution
s="a-b-c"
echo "${s/-/_}" "${s//-/_}" "${s/#a/A}" "${s/%c/C}" "${s//-}"
--- stdout
a_b-c a_b_c A-b-c a-b-C abc

=== substring
s=abcdef
echo "${s:2}" "${s:1:3}" "${s: -2}" "${s:0:-2}"
--- stdout
cdef bcd ef abcd

=== case conversion
s=Hello
echo "${s^^}" "${s,,}" "${s^}"
--- stdout
HELLO hello Hello

=== [bash] nested braces in an operator word
a=
echo "${a:-${HOME}/x}"
--- stdout
/home/agent/x

=== [bash] ${var:?message}
bash -c 'echo ${nope:?is required}' 2>&1 | sed 's/^.*nope/nope/'
--- stdout
nope: is required

=== [bash] arithmetic operators
a=7 b=2
echo $((a / b)) $((a % b)) $((a ** b)) $((a << 1)) $((a & 3)) $((a | 8)) $((a ^ 1)) $((-a)) $((!0))
echo $((a > b ? a : b)) $(( (a + 1) * 2 )) $((0x10)) $((010)) $((2#101))
--- stdout
3 1 49 14 3 15 6 -7 1
7 16 16 8 5

=== [bash] arithmetic assignment and increment
i=5
: $((i += 2))
echo $i
((i++))
echo $i
((i--, i--))
echo $i
j=$((i++ + 10))
echo $i $j
--- stdout
7
8
6
7 16

=== [bash] (( )) as a condition
x=3
if (( x > 2 )); then echo big; fi
(( x == 0 )) || echo nonzero
((0)); echo rc=$?
--- stdout
big
nonzero
rc=1

=== [bash] let
let a=4*5 b=a+1
echo $a $b
--- stdout
20 21

=== [bash] C-style counting with while
i=0; sum=0
while (( i < 10 )); do (( sum += i )); (( i++ )); done
echo $sum
--- stdout
45

=== [bash] division by zero fails the command
echo $((1/0)) 2>/dev/null
echo rc=$?
--- stdout
rc=1

=== [bash] [[ ]] with && and ||
a=1 b=
if [[ -n $a && -z $b ]]; then echo both; fi
[[ -z $a || -n $a ]] && echo either
[[ ! -e /nonexistent ]] && echo missing
--- stdout
both
either
missing

=== [bash] [[ ]] pattern matching
f=main.ml
[[ $f == *.ml ]] && echo ml
[[ $f == "*.ml" ]] || echo literal
[[ $f != *.c ]] && echo notc
[[ abc < abd ]] && echo less
--- stdout
ml
literal
notc
less

=== [bash] [[ =~ ]] and BASH_REMATCH
v=release-1.24.3
if [[ $v =~ ([0-9]+)\.([0-9]+) ]]; then echo "${BASH_REMATCH[0]} ${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"; fi
[[ abc =~ ^b ]] || echo nomatch
--- stdout
1.24 1 24
nomatch

=== [bash] [[ ]] does not split or glob
touch a.txt b.txt
x="two words"
[[ $x == "two words" ]] && echo same
[[ -n * ]] && echo star
--- stdout
same
star

=== [bash] test with -a -o ! and parentheses
[ 1 -eq 1 -a 2 -gt 1 ] && echo and
[ 1 -eq 2 -o 3 -eq 3 ] && echo or
[ ! -d /nope ] && echo not
[ \( 1 = 1 \) ] && echo paren
--- stdout
and
or
not
paren

=== [bash] test file predicates
mkdir d; echo hi > f; : > empty; ln -s f link
[ -d d ] && [ -f f ] && [ -s f ] && [ ! -s empty ] && [ -L link ] && [ -e link ] && echo ok
[ f -nt /etc ] && echo newer
--- stdout
ok
newer

=== [bash] test integer errors
[ abc -eq 1 ] 2>/dev/null
echo rc=$?
--- stdout
rc=2

=== [bash] printf reuses its format
printf '%s=%s\n' a 1 b 2 c
--- stdout
a=1
b=2
c=

=== [bash] printf widths and conversions
printf '[%5s][%-5s][%05d][%.2f][%x][%o][%c][%3d%%]\n' ab cd 42 3.14159 255 8 xyz 7
--- stdout
[   ab][cd   ][00042][3.14][ff][10][x][  7%]

=== [bash] printf %b and escapes
printf '%b|' 'a\tb' 'c\n'
printf 'x\ty\n'
--- stdout
a	b|c
|x	y

=== [bash] printf -v
printf -v out '%03d' 7
echo $out
--- stdout
007

=== [bash] printf %q
printf '%q\n' "it's" 'a b' plain
--- stdout
it\'s
a\ b
plain

=== [bash] echo -e and -n
echo -e 'a\tb\nc'
echo -n no; echo newline
--- stdout
a	b
c
nonewline

=== [bash] read splits fields and keeps the rest in the last
echo "one two three four" | { read a b rest; echo "$a|$b|$rest"; }
--- stdout
one|two|three four

=== [bash] read with IFS
echo "k=v=w" | { IFS== read key val; echo "$key / $val"; }
--- stdout
k / v=w

=== [bash] while read over a file
printf 'a 1\nb 2\nc 3\n' > data
while read name num; do echo "$num:$name"; done < data
--- stdout
1:a
2:b
3:c

=== [bash] while read in a pipeline
printf 'x\ny\n' | while read l; do echo "<$l>"; done
--- stdout
<x>
<y>

=== [bash] read -r keeps backslashes
printf 'a\\b\n' | { read -r v; echo "$v"; }
printf 'a\\b\n' | { read v; echo "$v"; }
--- stdout
a\b
ab

=== [bash] read returns 1 at EOF without newline but sets the variable
printf 'last' | { read v; echo "rc=$? v=$v"; }
--- stdout
rc=1 v=last

=== [bash] here-document with expansion
name=world
cat <<EOF
hello $name
sum $((1+2))
EOF
--- stdout
hello world
sum 3

=== [bash] quoted here-document delimiter
cat <<'EOF'
$HOME `x`
EOF
--- stdout
$HOME `x`

=== [bash] here-document with tab stripping
cat <<-EOF
	indented
	EOF
--- stdout
indented

=== [bash] here-string
cat <<< "one $((2))"
--- stdout
one 2

=== redirections
echo out > f; echo more >> f
cat f
ls nope 2> err; echo "rc=$?"
grep -c 'No such' err
{ echo a; echo b >&2; } 2>&1 | wc -l
--- stdout
out
more
rc=2
1
2

=== [bash] &> sends both streams
{ echo o; echo e >&2; } &> both
cat both
--- stdout
o
e

=== [bash] input redirection from a missing file
cat < /nope 2>/dev/null
echo rc=$?
--- stdout
rc=1

=== [bash] case with alternatives and globs
for f in a.c b.h README x.tar.gz; do
  case $f in
    *.c|*.h) echo "$f: source" ;;
    *.tar.*) echo "$f: archive" ;;
    [A-Z]*) echo "$f: doc" ;;
    *) echo "$f: other" ;;
  esac
done
--- stdout
a.c: source
b.h: source
README: doc
x.tar.gz: archive

=== [bash] glob expansion sorted, with no match left alone
touch b.txt a.txt c.md .hidden
echo *.txt
echo *.none
echo [ab]*
--- stdout
a.txt b.txt
*.none
a.txt b.txt

=== [bash] glob in a subdirectory
mkdir -p src/x; touch src/a.ml src/b.ml src/x/c.ml
echo src/*.ml
echo src/*/*.ml
--- stdout
src/a.ml src/b.ml
src/x/c.ml

=== [bash] quoted glob is literal
touch a.txt
echo "*.txt" '*.txt' \*.txt
--- stdout
*.txt *.txt *.txt

=== [bash] word splitting of unquoted expansions
v="a   b	c"
for w in $v; do echo "[$w]"; done
echo "[$v]"
--- stdout
[a]
[b]
[c]
[a   b	c]

=== [bash] IFS splitting
IFS=:
p="x:y::z"
for w in $p; do echo "[$w]"; done
--- stdout
[x]
[y]
[]
[z]

=== [bash] ANSI-C quoting
echo $'a\tb' $'it\'s'
--- stdout
a	b it's

=== [bash] nested command substitution and backticks
echo "$(echo "$(echo nested)")" `echo tick`
--- stdout
nested tick

=== [bash] command substitution strips trailing newlines
x=$(printf 'a\n\n\n')
echo "[$x]"
--- stdout
[a]

=== [bash] $? after a command substitution assignment
x=$(false)
echo $?
--- stdout
1

=== [bash] && and || chains
true && echo a || echo b
false && echo c || echo d
--- stdout
a
d

=== [bash] negation
! false && echo negated
! true; echo rc=$?
--- stdout
negated
rc=1

=== [bash] eval
cmd='echo $((2*3))'
eval "$cmd"
eval x=5; echo $x
--- stdout
6
5

=== [bash] source with arguments and return
printf 'echo "sourced $1"\nVAR=from_source\nreturn 0\necho no\n' > lib.sh
. ./lib.sh arg
echo $VAR
--- stdout
sourced arg
from_source

=== [bash] trap EXIT runs at the end
bash -c 'trap "echo cleanup" EXIT; echo work'
--- stdout
work
cleanup

=== [bash] trap EXIT runs after set -e failure
bash -c 'set -e; trap "echo trapped" EXIT; false; echo no'
echo rc=$?
--- stdout
trapped
rc=1

=== [bash] exit status of the shell
sh -c 'exit 7'; echo $?
sh -c 'false'; echo $?
--- stdout
7
1

=== [bash] cd updates PWD and OLDPWD; cd -
mkdir -p a/b
cd a/b
echo "$PWD"
cd - >/dev/null
echo "$PWD $OLDPWD"
--- stdout
/work/a/b
/work /work/a/b

=== [bash] command -v and type
f() { :; }
command -v ls >/dev/null && echo found
command -v nosuchcmd || echo missing
type -t f
type -t cd
--- stdout
found
missing
function
builtin

=== [bash] unknown command
nosuchcmd_xyz 2>/dev/null
echo rc=$?
--- stdout
rc=127

=== [bash] functions with the function keyword and redirected body
function greet { echo "hi $1"; }
greet you > out.txt
cat out.txt
--- stdout
hi you

=== group redirection
{ echo one; echo two; } > g.txt
wc -l < g.txt
--- stdout
2

=== [bash] if/elif/else
for n in 1 2 3; do
  if [ $n = 1 ]; then echo one; elif [ $n = 2 ]; then echo two; else echo many; fi
done
--- stdout
one
two
many

=== [bash] for without in uses positional parameters
set -- p q
for a; do echo $a; done
--- stdout
p
q

=== [bash] comments and line continuation
echo a \
  b # comment
# whole line
echo c
--- stdout
a b
c

=== [bash] env -i and env VAR=val command
env -i A=1 sh -c 'echo "${A}${HOME-nohome}"'
--- stdout
1nohome

=== [bash] export makes variables visible to children
export E1=yes
sh -c 'echo $E1'
--- stdout
yes

=== expr
expr 3 + 4
expr 10 / 3 \* 2
expr length hello
expr abc123 : '[a-z]*'
expr 5 \> 3
--- stdout
7
6
5
3
1

=== [bash] true and false and colon
true; echo $?; false; echo $?; :; echo $?
--- stdout
0
1
0

=== [bash] sh -n checks without running
printf 'echo ran > marker\n' > s.sh
bash -n s.sh; echo rc=$?
[ -e marker ] || echo not run
--- stdout
rc=0
not run

=== an unknown command does not wait for an agent's open stdin
nosuchcmd_xyz file.json 2>/dev/null; echo rc=$?
echo after
--- stdin open
--- stdout
rc=127
after

=== [bash] tilde expansion
HOME=$PWD/h; mkdir -p ~/w; cd ~/w; pwd
echo ~ ~/a "~/q" '~' \~ a~ x=~/b ~nobody-here/x
y=~/c:~/d; echo $y
echo ${z:-~/e}
cd /tmp; cd ~-; pwd; echo ~+
case ~ in */h) echo matched ;; esac
--- stdout
/work/h/w
/work/h /work/h/a ~/q ~ ~ a~ x=/work/h/b ~nobody-here/x
/work/h/c:/work/h/d
/work/h/e
/work/h/w
/work/h/w
matched

=== tilde for the guest's users
echo ~root ~agent/x
--- stdout
/root /home/agent/x

=== [bash] sh and bash scripts do not inherit the caller's functions
grep() { echo "wrapped"; }
printf 'x\n' > f
grep x f
printf 'grep x f\n' > t.sh
sh t.sh
bash -c 'grep x f'
(grep x f)
--- stdout
wrapped
x
x
wrapped

=== [bash] compgen lists variables and functions
export KYK_A=1 KYK_B=2
f_kyk() { :; }
compgen -e KYK_
compgen -A function f_k
compgen -v KYK_A
compgen -e NO_SUCH_PREFIX_; echo rc=$?
--- stdout
KYK_A
KYK_B
f_kyk
KYK_A
rc=1

=== [bash] redirections apply left to right
f() { echo out; echo err >&2; }
a=$(f 2>&1 >/dev/null); echo "a=[$a]"
b=$(f >/dev/null 2>&1); echo "b=[$b]"
c=$(f 2>&1); echo "c=[$(echo $c)]"
d=$(sh -c 'echo O; echo E >&2' 2>&1 >/dev/null); echo "d=[$d]"
f 2>&1 >/dev/null | sed 's/^/piped:/'
{ f 3>&1 1>&2 2>&3; } 2>/dev/null
--- stdout
a=[err]
b=[]
c=[out err]
d=[E]
piped:err
err

=== [bash] redirections to files in either order
f() { echo out; echo err >&2; }
f >both 2>&1; cat both
f 2>&1 >only-out | sed 's/^/term:/'; cat only-out
f &>amp; cat amp
f 2>err-only >/dev/null; cat err-only
(f >>log 2>&1; f >>log 2>&1); grep -c "" log
--- stdout
out
err
term:err
out
out
err
err
4
