grep (GNU grep 3.11) and rg (ripgrep 14, output to a pipe).  Format: see
shell_test.ml.

=== grep basic and -n -i -v -c
printf 'apple\nBanana\ncherry\nbanana split\n' > f
grep an f
grep -n -i banana f
grep -v an f
grep -c an f
--- stdout
Banana
banana split
2:Banana
4:banana split
apple
cherry
2

=== grep no match is status 1, missing file is 2
printf 'x\n' > f
grep nothing f; echo rc=$?
grep x nofile; echo rc=$?
grep -s x nofile; echo rc=$?
--- stdout
rc=1
rc=2
rc=2
--- stderr
grep: nofile: No such file or directory

=== grep -q
printf 'hello\n' > f
grep -q hell f && echo yes
--- stdout
yes

=== grep -E alternation and groups
printf 'cat\ndog\nbird\ncatalog\n' > f
grep -E '^(cat|dog)$' f
grep 'cat\|bird' f
--- stdout
cat
dog
cat
bird
catalog

=== grep BRE: + is literal, \+ is repetition
printf 'a+b\naab\n' > f
grep 'a+b' f
grep 'a\+b' f
--- stdout
a+b
aab

=== grep -o
printf 'id=12 and id=345\nnone\n' > f
grep -o '[0-9]\+' f
grep -oE 'id=[0-9]+' f
--- stdout
12
345
id=12
id=345

=== grep -w and -x
printf 'foo\nfoobar\nbar foo baz\n' > f
grep -w foo f
grep -x foo f
--- stdout
foo
bar foo baz
foo

=== grep -F fixed strings
printf 'a.b\naxb\n' > f
grep -F a.b f
grep a.b f
--- stdout
a.b
a.b
axb

=== grep -e multiple patterns and -f
printf 'one\ntwo\nthree\n' > f
grep -e one -e three f
printf 'two\n' > pats
grep -f pats f
--- stdout
one
three
two

=== grep context -A -B -C with separators
seq 1 10 > f
grep -A1 -e 3 -e 8 f
echo ==
grep -B2 6 f
echo ==
grep -C1 5 f
--- stdout
3
4
--
8
9
==
4
5
6
==
4
5
6

=== grep context merges overlapping groups
seq 1 6 > f
grep -A1 -e 2 -e 3 f
--- stdout
2
3
4

=== grep -n with context uses - for context lines
seq 1 4 > f
grep -n -C1 3 f
--- stdout
2-2
3:3
4-4

=== grep multiple files show names; -h hides; -l lists
printf 'x\n' > a; printf 'y\nx\n' > b; printf 'z\n' > c
grep x a b c
grep -h x a b
grep -l x a b c
grep -L x a b c
grep -c x a b c
--- stdout
a:x
b:x
x
x
a
b
c
a:1
b:1
c:0

=== grep -r on a directory
mkdir -p src/sub; printf 'TODO one\n' > src/a.ml; printf 'nothing\n' > src/b.ml; printf 'TODO two\n' > src/sub/c.ml
grep -r TODO src | sort
grep -rn TODO src/sub
--- stdout
src/a.ml:TODO one
src/sub/c.ml:TODO two
src/sub/c.ml:1:TODO two

=== grep -r without operand searches . without ./ prefix
mkdir d; printf 'hit\n' > d/x; printf 'hit\n' > y
grep -r hit | sort
--- stdout
d/x:hit
y:hit

=== grep -r --include --exclude --exclude-dir
mkdir -p p/node_modules p/lib; printf 'k\n' > p/a.js; printf 'k\n' > p/a.ts; printf 'k\n' > p/node_modules/m.js; printf 'k\n' > p/lib/b.js
grep -rl --include='*.js' --exclude-dir=node_modules k p | sort
grep -rl --exclude='*.js' k p
--- stdout
p/a.js
p/lib/b.js
p/a.ts

=== grep -m stops after N matches
printf 'a\na\na\n' > f
grep -m2 a f
grep -c -m1 a f
--- stdout
a
a
1

=== grep reads stdin
printf 'x1\ny\nx2\n' | grep x
echo hello | grep -c l
--- stdout
x1
x2
1

=== grep binary file
printf 'text\000more match\n' > bin
grep match bin; echo rc=$?
grep -a -c match bin
--- stdout
rc=0
1
--- stderr
grep: bin: binary file matches

=== grep -i with character classes and anchors
printf 'Error: x\nerror: y\nwarning\n  ERROR z\n' > f
grep -i '^error' f
grep -c '[[:space:]]ERROR' f
--- stdout
Error: x
error: y
1

=== grep -- and patterns starting with -
printf -- '-v here\nplain\n' > f
grep -- -v f
grep -e -v f
--- stdout
-v here
-v here

=== grep --color=never and -H
printf 'z\n' > f
grep --color=never -H z f
--- stdout
f:z

=== grep invalid regex
grep -E 'a(' /dev/null; echo rc=$?
--- stdout
rc=2

=== egrep and fgrep
printf 'ab\na.b\n' > f
egrep 'a|zz' f
fgrep . f
--- stdout
ab
a.b
a.b

=== rg basic: names and line numbers off when piped, sorted with --sort
mkdir -p r/s; printf 'fn main() {}\n' > r/a.rs; printf 'fn helper() {}\n' > r/s/b.rs; printf 'nothing\n' > r/c.txt
rg --sort path fn r
--- stdout
r/a.rs:fn main() {}
r/s/b.rs:fn helper() {}

=== rg -n and --no-filename and -c
printf 'a\nb\na\n' > f
rg -n a f
rg -c a f
rg --no-filename a f
--- stdout
1:a
3:a
2
a
a

=== rg searches the current directory by default
printf 'needle\n' > one.txt
mkdir sub; printf 'needle too\n' > sub/two.txt
rg needle --sort path
--- stdout
one.txt:needle
sub/two.txt:needle too

=== rg skips hidden files and respects .gitignore in a git repo
mkdir -p g/.git g/build; printf 'build/\n*.log\n' > g/.gitignore
printf 'k\n' > g/main.c; printf 'k\n' > g/build/out.c; printf 'k\n' > g/x.log; printf 'k\n' > g/.secret
rg -l k g
echo ==
rg -l --hidden --no-ignore k g --sort path
--- stdout
g/main.c
==
g/.secret
g/build/out.c
g/main.c
g/x.log

=== rg .gitignore is ignored outside a git repo, .ignore always applies
mkdir n; printf 'skip.txt\n' > n/.gitignore; printf 'gone.txt\n' > n/.ignore
printf 'k\n' > n/skip.txt; printf 'k\n' > n/gone.txt
rg -l k n
--- stdout
n/skip.txt

=== rg -t type filter and -g glob
mkdir t; printf 'x\n' > t/a.py; printf 'x\n' > t/b.js; printf 'x\n' > t/c.md
rg -l -t py x t
rg -l -g '*.md' x t
rg -l -g '!*.py' x t --sort path
rg -l -T js x t --sort path
--- stdout
t/a.py
t/c.md
t/b.js
t/c.md
t/a.py
t/c.md

=== rg regex syntax: \d, \w, lazy, non-capturing
printf 'v12 x\nabc\n' > f
rg '\d+' -o f
rg -o 'v(?:\d)+?' f
rg -c '\w{3}' f
--- stdout
12
v1
2

=== rg -i -s -S smart case
printf 'Foo\nfoo\n' > f
rg -S foo f
rg -S Foo f
rg -i FOO f
--- stdout
Foo
foo
Foo
Foo
foo

=== rg -F -w -x -v
printf 'a.c\nabc\na.c d\n' > f
rg -F a.c f
rg -x -F a.c f
rg -v -F . f
--- stdout
a.c
a.c d
a.c
abc

=== rg --files and --files with glob
mkdir -p q/z; touch q/a.rs q/z/b.rs q/c.txt
rg --files q --sort path
rg --files -g '*.rs' q --sort path
--- stdout
q/a.rs
q/c.txt
q/z/b.rs
q/a.rs
q/z/b.rs

=== rg -r replacement with groups
printf 'name=alice\n' > f
rg -r 'user:$1' 'name=(\w+)' f
rg -o -r '$1' 'name=(\w+)' f
--- stdout
user:alice
alice

=== rg context and heading-free output
seq 1 5 > f
rg -C1 3 f
--- stdout
2
3
4

=== rg exit statuses
printf 'a\n' > f
rg zzz f; echo rc=$?
rg a missing 2>/dev/null; echo rc=$?
--- stdout
rc=1
rc=2

=== rg reads piped stdin
printf 'one\ntwo\n' | rg tw
--- stdout
two

=== rg --max-depth and -L
mkdir -p m/a/b; printf 'k\n' > m/top; printf 'k\n' > m/a/mid; printf 'k\n' > m/a/b/deep
rg -l --max-depth 2 k m --sort path
--- stdout
m/a/mid
m/top

=== rg --vimgrep and --column
printf 'xx foo\n' > f
rg --vimgrep foo f
rg --column -n foo f
--- stdout
f:1:4:xx foo
1:4:xx foo

=== rg -l with -m and -q
printf 'a\na\n' > f
rg -q a f && echo found
rg -m1 a f
--- stdout
found
a

=== Claude Code's snapshot wrappers: grep as ugrep, find as bfs
function grep {
  (exec -a ugrep /usr/bin/claude -G --ignore-files --hidden -I --encoding=UTF-8 --exclude-dir=.git --exclude-dir=.jj ${1+"$@"})
}
function find {
  (exec -a bfs /usr/bin/claude -S dfs -regextype findutils-default ${1+"$@"})
}
mkdir -p d/.git; printf 'a+b\nab\n' > d/f; printf 'ab\n' > d/.git/x
grep 'a+b' d/f
grep -rn ab d | sort
find d -name f
grep -q zzz d/f; echo rc=$?
--- stdout
a+b
d/f:2:ab
d/f
rc=1

=== exec replaces the shell
sh -c 'echo one; exec echo two; echo three'
(exec echo sub); echo after
--- stdout
one
two
sub
after
