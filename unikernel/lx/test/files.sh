find, xargs (GNU findutils 4.10) and the coreutils/diffutils commands.
Format: see shell_test.ml.

=== find lists in traversal order
mkdir -p d/a d/b; touch d/a/x.txt d/b/y.md d/z.txt
find d | sort
--- stdout
d
d/a
d/a/x.txt
d/b
d/b/y.md
d/z.txt

=== find -name -type -iname
mkdir -p p/sub; touch p/A.TXT p/b.txt p/sub/c.txt
find p -name '*.txt' | sort
find p -iname '*.txt' -type f | sort
find p -type d | sort
--- stdout
p/b.txt
p/sub/c.txt
p/A.TXT
p/b.txt
p/sub/c.txt
p
p/sub

=== find -maxdepth -mindepth
mkdir -p m/1/2; touch m/f m/1/g m/1/2/h
find m -maxdepth 1 | sort
find m -mindepth 2 -type f | sort
--- stdout
m
m/1
m/f
m/1/2/h
m/1/g

=== find . prints ./ paths
mkdir s; touch s/q
find . -name q
--- stdout
./s/q

=== find -path, -not, -o, parentheses, -prune
mkdir -p r/node_modules/x r/src; touch r/node_modules/x/i.js r/src/a.js r/src/b.ts
find r -path '*/node_modules' -prune -o -name '*.js' -print
find r -type f \( -name '*.js' -o -name '*.ts' \) -not -path '*node_modules*' | sort
find r -type f ! -name '*.js'
--- stdout
r/src/a.js
r/src/a.js
r/src/b.ts
r/src/b.ts

=== find -exec ;
mkdir e; printf 'one\n' > e/a; printf 'two\n' > e/b
find e -type f -name a -exec cat {} \;
find e -type f -exec echo got {} ';' | sort
--- stdout
one
got e/a
got e/b

=== find -exec + batches
mkdir e; touch e/a e/b
find e -type f -exec echo {} + | tr ' ' '\n' | sort
--- stdout
e/a
e/b

=== find -exec grep -l
mkdir src; printf 'TODO\n' > src/x.ml; printf 'done\n' > src/y.ml
find src -name '*.ml' -exec grep -l TODO {} \;
--- stdout
src/x.ml

=== find -empty -size -newer
mkdir z; : > z/empty; printf '0123456789' > z/ten; mkdir z/emptydir
find z -empty | sort
find z -type f -size +5c
find z -type f -size -1k
--- stdout
z/empty
z/emptydir
z/ten
z/empty

=== find -print0 | xargs -0
mkdir w; touch 'w/a b' w/c
find w -type f -print0 | xargs -0 ls | sort
--- stdout
w/a b
w/c

=== find -printf
mkdir pf; printf 'abc' > pf/f
find pf -type f -printf '%f %s %p\n'
--- stdout
f 3 pf/f

=== find -delete
mkdir dd; touch dd/a.tmp dd/b
find dd -name '*.tmp' -delete
ls dd
--- stdout
b

=== find missing path
find /nonexistent -name x; echo rc=$?
--- stdout
rc=1
--- stderr
find: '/nonexistent': No such file or directory

=== find -quit and -regex
mkdir q; touch q/a1 q/b2 q/c3
find q -type f -name '*[0-9]' -print -quit | wc -l
find q -regex '.*/[ab][0-9]' | sort
--- stdout
1
q/a1
q/b2

=== xargs default echo and -n
printf 'a b\nc\n' | xargs
printf 'a b c d e\n' | xargs -n 2
--- stdout
a b c
a b
c d
e

=== xargs -I replaces
printf 'x\ny\n' | xargs -I{} echo 'item {} done'
printf 'f1\n' | xargs -I % sh -c 'echo %; echo again %'
--- stdout
item x done
item y done
f1
again f1

=== xargs with a command and quotes
printf '"a b" c\n' | xargs printf '[%s]\n'
--- stdout
[a b]
[c]

=== xargs -r with empty input
printf '' | xargs echo hi
printf '' | xargs -r echo hi
echo done
--- stdout
hi
done

=== xargs exit status 123
printf 'a\nb\n' | xargs -n1 sh -c 'test "$0" = a'; echo rc=$?
--- stdout
rc=123

=== xargs -d and -L
printf 'a,b,c' | xargs -d , -n1 echo
printf '1 2\n3 4\n' | xargs -L1 echo line
--- stdout
a
b
c
line 1 2
line 3 4

=== xargs grep over find results
mkdir g; printf 'needle\n' > g/1; printf 'hay\n' > g/2
find g -type f | sort | xargs grep -l needle
--- stdout
g/1

=== cat -n, -A, multiple files
printf 'a\n\nb\n' > f; printf 'c\n' > g
cat -n f
cat f g
printf 'x\ty\n' | cat -A
--- stdout
     1	a
     2	
     3	b
a

b
c
x^Iy$

=== head and tail
seq 1 20 > n
head -3 n
head -n 2 n
tail -2 n
tail -n +19 n
head -n -18 n
head -c 4 n
--- stdout
1
2
3
1
2
19
20
19
20
1
2
1
2

=== head and tail on several files show headers
printf '1\n2\n' > a; printf '3\n' > b
head -n1 a b
tail -q -n1 a b
--- stdout
==> a <==
1

==> b <==
3
2
3

=== tail -c and piped input
printf 'abcdef' | tail -c 3
echo
seq 5 | tail -n 1
--- stdout
def
5

=== wc variants
printf 'one two\nthree\n' > f
wc -l f
wc -w < f
wc f
printf 'a\nb\n' > g
wc -l f g
--- stdout
2 f
3
 2  3 14 f
 2 f
 2 g
 4 total

=== sort options
printf 'b\na\nc\na\n' | sort
printf 'b\na\nc\na\n' | sort -u
printf '10\n9\n100\n' | sort -n
printf '10\n9\n100\n' | sort -rn
printf 'x 3\ny 1\nz 2\n' | sort -k2 -n
printf 'a:3\nb:1\n' | sort -t: -k2
printf 'B\na\nC\n' | sort -f
printf 'v1.10\nv1.2\nv1.9\n' | sort -V
printf '2K\n1M\n3\n' | sort -h
--- stdout
a
a
b
c
a
b
c
9
10
100
100
10
9
y 1
z 2
x 3
b:1
a:3
a
B
C
v1.2
v1.9
v1.10
3
2K
1M

=== sort file arguments and -o
printf 'z\ny\n' > f; printf 'x\n' > g
sort f g
sort -o f f; cat f
--- stdout
x
y
z
y
z

=== sort -c
printf 'a\nc\nb\n' | sort -c; echo rc=$?
--- stdout
rc=1
--- stderr
sort: -:3: disorder: b

=== uniq options
printf 'a\na\nb\nc\nc\nc\n' > f
uniq f
uniq -c f
uniq -d f
uniq -u f
printf 'A\na\n' | uniq -i
--- stdout
a
b
c
      2 a
      1 b
      3 c
a
c
b
A

=== sort | uniq -c | sort -rn pipeline
printf 'x\ny\nx\nz\nx\ny\n' | sort | uniq -c | sort -rn
--- stdout
      3 x
      2 y
      1 z

=== cut fields and characters
printf 'a:b:c\nd:e:f\n' | cut -d: -f2
printf 'a:b:c\n' | cut -d: -f1,3
printf 'a:b:c\n' | cut -d: -f2-
printf 'abcdef\n' | cut -c2-4
printf 'a\tb\n' | cut -f2
printf 'nodelim\n' | cut -d: -f2
printf 'nodelim\n' | cut -s -d: -f2
--- stdout
b
e
a:c
b:c
bcd
b
nodelim

=== tr classes, ranges, -d, -s, -c
echo hello | tr a-z A-Z
echo hello | tr '[:lower:]' '[:upper:]'
echo 'a1b2c3' | tr -d '0-9'
echo 'aaabbb   c' | tr -s 'a '
echo 'abc-123' | tr -cd '[:alnum:]'
echo
echo 'a b' | tr ' ' '\n'
--- stdout
HELLO
HELLO
abc
abbb c
abc123
a
b

=== seq forms
seq 3
seq 2 4
seq 1 2 7
seq 3 -1 1
seq -s, 3
seq -w 8 10
--- stdout
1
2
3
2
3
4
1
3
5
7
3
2
1
1,2,3
08
09
10

=== tac rev paste comm
printf '1\n2\n3\n' | tac
echo abc | rev
printf 'a\nb\n' > x; printf '1\n2\n' > y
paste x y
paste -d, x y
paste -s x
printf 'a\nb\nc\n' > l; printf 'b\nc\nd\n' > r
comm l r
comm -12 l r
--- stdout
3
2
1
cba
a	1
b	2
a,1
b,2
a	b
a
		b
		c
	d
b
c

=== diff identical and normal format
printf 'a\nb\nc\n' > x; cp x y
diff x y; echo rc=$?
printf 'a\nB\nc\nd\n' > y
diff x y; echo rc=$?
--- stdout
rc=0
2c2
< b
---
> B
3a4
> d
rc=1

=== diff -u
printf 'one\ntwo\nthree\nfour\nfive\n' > old
printf 'one\ntwo\n3\nfour\nfive\nsix\n' > new
diff -u old new | tail -n +3
--- stdout
@@ -1,5 +1,6 @@
 one
 two
-three
+3
 four
 five
+six

=== diff -u headers carry the labels
printf 'a\n' > p; printf 'b\n' > q
diff -u --label before --label after p q | head -2 | cut -f1
--- stdout
--- before
+++ after

=== diff -u separate hunks
seq 1 20 > a; seq 1 20 | sed 's/^3$/three/; s/^18$/eighteen/' > b
diff -u a b | grep '^@@'
--- stdout
@@ -1,6 +1,6 @@
@@ -15,6 +15,6 @@

=== diff -q, -r, missing file
mkdir d1 d2; printf 'x\n' > d1/f; printf 'y\n' > d2/f; printf 'z\n' > d1/only
diff -q d1/f d2/f
diff -rq d1 d2
diff d1/f nope; echo rc=$?
--- stdout
Files d1/f and d2/f differ
Files d1/f and d2/f differ
Only in d1: only
rc=2
--- stderr
diff: nope: No such file or directory

=== diff no newline at end
printf 'a' > x; printf 'a\n' > y
diff x y
--- stdout
1c1
< a
\ No newline at end of file
---
> a
--- status 1

=== diff -w -i -B
printf 'a  b\nX\n' > x; printf 'a b\nx\n' > y
diff -w -i x y; echo rc=$?
--- stdout
rc=0

=== cmp
printf 'abc' > x; printf 'abd' > y; cp x z
cmp x z; echo rc=$?
cmp x y; echo rc=$?
cmp -s x y; echo rc=$?
--- stdout
rc=0
x y differ: byte 3, line 1
rc=1
rc=1

=== mktemp
f=$(mktemp)
case $f in /tmp/tmp.??????????) echo file ok;; *) echo "bad $f";; esac
[ -f "$f" ] && echo exists
d=$(mktemp -d)
[ -d "$d" ] && echo dir
t=$(mktemp -p /work build.XXXX)
case $t in /work/build.????) echo template;; esac
mktemp -t xx.XXXXXX | grep -c '^/tmp/xx\.'
mktemp abXX; echo rc=$?
--- stdout
file ok
exists
dir
template
1
rc=1
--- stderr
mktemp: too few X's in template 'abXX'

=== sha256sum and md5sum
printf 'abc' > f
sha256sum f
md5sum f
printf '' | sha1sum
--- stdout
ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  f
900150983cd24fb0d6963f7d28e17f72  f
da39a3ee5e6b4b0d3255bfef95601890afd80709  -

=== sha256sum -c
printf 'abc' > f
sha256sum f > sums
sha256sum -c sums
printf 'x' > f
sha256sum -c sums; echo rc=$?
--- stdout
f: OK
f: FAILED
rc=1
--- stderr
sha256sum: WARNING: 1 computed checksum did NOT match

=== date formats
date -u -d @0 +%Y-%m-%dT%H:%M:%S
date -d '2024-02-29 13:05:09' '+%a %b %e %j %H%M%S'
date -d @86400 +%s
--- stdout
1970-01-01T00:00:00
Thu Feb 29 060 130509
86400

=== basename and dirname
basename /a/b/c.txt
basename /a/b/c.txt .txt
basename -s .ml x.ml y.ml
dirname /a/b/c.txt
dirname c.txt
dirname /a/b/
--- stdout
c.txt
c
x
y
/a/b
.
/a

=== cp -r and mv directories
mkdir -p src/sub; printf 'x\n' > src/sub/f
cp -r src dst
cat dst/sub/f
cp src/sub/f src/sub/g
mv src moved
ls moved/sub
cp src2 x 2>/dev/null; echo rc=$?
mkdir t; mv moved t/
ls t
cp -r dst dst/inside 2>/dev/null; echo rc=$?
--- stdout
x
f
g
rc=1
moved
rc=1

=== cp without -r refuses a directory
mkdir d
cp d e; echo rc=$?
--- stdout
rc=1
--- stderr
cp: -r not specified; omitting directory 'd'

=== cp into a directory, several sources
mkdir out; touch a b
cp a b out
ls out
--- stdout
a
b

=== mkdir -p, rm -r, rmdir
mkdir -p a/b/c
rmdir a/b 2>/dev/null; echo rc=$?
rm -r a
ls
mkdir x; rm x 2>/dev/null; echo rc=$?
rm -f nothing; echo rc=$?
--- stdout
rc=1
rc=1
rc=0

=== ls -l -a -1 -d
mkdir d; printf 'abc' > d/f; touch d/.h
ls d
ls -a d
ls -A d
ls -d d
--- stdout
f
.
..
.h
f
.h
f
d

=== ls missing
ls nope; echo rc=$?
--- stdout
rc=2
--- stderr
ls: cannot access 'nope': No such file or directory

=== realpath and readlink
mkdir -p a/b; ln -s a/b lnk
realpath lnk
readlink lnk
readlink -f lnk
realpath -m x/../y
--- stdout
/work/a/b
a/b
/work/a/b
/work/y

=== chmod and test -x
printf '#!/bin/sh\necho ran\n' > s.sh
[ -x s.sh ] || echo notexec
chmod +x s.sh
[ -x s.sh ] && echo exec
chmod 644 s.sh
stat -c %a s.sh
--- stdout
notexec
exec
644

=== tee writes and passes through
echo hi | tee t1 t2
cat t1 t2
echo more | tee -a t1 >/dev/null
cat t1
--- stdout
hi
hi
hi
hi
more

=== env and printenv
FOO=1 printenv FOO
printenv NOPE; echo rc=$?
--- stdout
1
rc=1

=== stat -c
printf 'hello' > f
stat -c '%s %n %F' f
--- stdout
5 f regular file

=== apply_patch
printf 'line1\nline2\n' > a.txt
apply_patch <<'EOF'
*** Begin Patch
*** Update File: a.txt
@@
 line1
-line2
+line two
*** Add File: b.txt
+new
*** End Patch
EOF
cat a.txt b.txt
--- stdout
Success. Updated the following files:
M a.txt
A b.txt
line1
line two
new

=== reading a builtin's /bin entry
head -c 4 /bin/sh | wc -c
grep -c 'kykeon builtin' /bin/ls
cat /bin/sh > /dev/null; echo rc=$?
--- stdout
4
1
rc=0

=== filesystem errors fail the command, not the shell
d=
cd $d/nonexistent 2>/dev/null; echo rc=$?
cp -r /nonexistent/x . 2>/dev/null; echo rc=$?
echo hi > /nonexistent/dir/f; echo rc=$?
cat /work; echo rc=$?
echo still running
--- stdout
rc=1
rc=1
rc=1
rc=1
still running
--- stderr
sh: /nonexistent/dir/f: No such file or directory
cat: /work: Is a directory

=== mktemp -d and cp -r into it (the agent pattern)
mkdir tests; echo t > tests/a.sh; echo c > calc.sh
d=$(mktemp -d); cp -r calc.sh tests $d/; cd $d; ls; ls tests
--- stdout
calc.sh
tests
a.sh

=== diff -u /dev/null shows a new file
printf 'a\nb\n' > new
diff -u /dev/null new | sed 's/\t.*//'
echo rc=$?
--- stdout
--- /dev/null
+++ new
@@ -0,0 +1,2 @@
+a
+b
rc=0

=== file on special entries
file /dev/null /bin/sh
--- stdout
/dev/null: character special
/bin/sh: ELF 64-bit LSB executable, ARM aarch64 (kykeon builtin)

=== git without jj in the image is the stub
git status; echo rc=$?
--- stdout
rc=128
--- stderr
fatal: not a git repository (or any of the parent directories): .git

=== git with jj in the image points at jj
printf '\177ELF' > /usr/bin/jj; chmod +x /usr/bin/jj
git status; echo rc=$?
command git log -1 2>&1 | head -1
/usr/bin/git -C . diff --cached 2>&1 | head -1
git add -A 2>&1 | head -1
git rev-parse HEAD 2>&1 | head -1
git 2>&1 | head -1
--- stdout
rc=1
Use `jj` not `git`: run `jj log`.
Use `jj` not `git`: run `jj diff --git`.
Use `jj` not `git`: there is nothing to stage: jj tracks new, changed and deleted files by itself (see `jj st`).
Use `jj` not `git`: the commit the run began from is `jj log -r @- --no-graph -T commit_id`.
Use `jj` not `git`: run `jj st` to see what changed.
--- stderr
Use `jj` not `git`: run `jj st`.
jj equivalents: jj st (status), jj diff --git (diff), jj log, jj show --git, jj file list (ls-files); no staging.
