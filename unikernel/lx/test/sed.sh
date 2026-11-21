sed (GNU sed 4.9).  Format: see shell_test.ml.

=== s/// first and global
echo 'aaa bbb aaa' | sed 's/aaa/x/'
echo 'aaa bbb aaa' | sed 's/aaa/x/g'
echo 'aaa' | sed 's/a/x/2'
--- stdout
x bbb aaa
x bbb x
axa

=== s with groups and &
echo 'john smith' | sed 's/\(\w*\) \(\w*\)/\2, \1/'
echo 'john smith' | sed -E 's/(\w+) (\w+)/\2 [&]/'
--- stdout
smith, john
smith [john smith]

=== s with another delimiter and escaped delimiter
echo /usr/local/bin | sed 's|/usr/local|/opt|'
echo a/b | sed 's/\//_/'
echo 'a|b' | sed 's|\||-|'
--- stdout
/opt/bin
a_b
a-b

=== s flags i, p with -n, case conversion
echo Hello | sed 's/hello/bye/I'
printf 'a\nb\n' | sed -n 's/b/B/p'
echo 'foo bar' | sed -E 's/(\w+)/\u\1/g'
echo 'Foo' | sed 's/.*/\U&/'
--- stdout
bye
B
Foo Bar
FOO

=== sed -i edits files in place
printf 'version = 1\nname = x\n' > conf
sed -i 's/version = 1/version = 2/' conf
cat conf
--- stdout
version = 2
name = x

=== sed -i with backup suffix
printf 'a\n' > f
sed -i.bak 's/a/b/' f
cat f f.bak
--- stdout
b
a

=== sed -i on several files is per file
printf '1\n2\n' > x; printf '3\n4\n' > y
sed -i '1d' x y
cat x y
--- stdout
2
4

=== line addresses, ranges, $ and !
seq 1 6 | sed -n '2p'
seq 1 6 | sed -n '2,4p'
seq 1 6 | sed -n '$p'
seq 1 6 | sed '2,5!d'
seq 1 10 | sed -n '0~3p'
seq 1 5 | sed -n '2,+1p'
--- stdout
2
2
3
4
6
2
3
4
5
3
6
9
2
3

=== regex addresses and ranges
printf 'a\nSTART\nb\nc\nEND\nd\n' | sed -n '/START/,/END/p'
printf 'keep\n# comment\nkeep2\n' | sed '/^#/d'
--- stdout
START
b
c
END
keep
keep2

=== d, q, Q and exit codes
seq 1 5 | sed 3q
seq 1 5 | sed 3Q
seq 1 3 | sed '2q5'; echo rc=$?
--- stdout
1
2
3
1
2
1
2
rc=5

=== a, i, c commands
printf 'one\ntwo\n' | sed '1a\
after one'
printf 'one\ntwo\n' | sed '2i before two'
printf 'one\ntwo\n' | sed '/one/c replaced'
--- stdout
one
after one
two
one
before two
two
replaced
two

=== multiple -e and ; separated commands
echo abc | sed -e 's/a/A/' -e 's/c/C/'
echo abc | sed 's/a/1/;s/b/2/'
--- stdout
AbC
12c

=== blocks with braces
printf 'x1\ny1\nx2\n' | sed -n '/x/{s/x/X/;p}'
--- stdout
X1
X2

=== y transliteration
echo hello | sed 'y/abcdefghij/ABCDEFGHIJ/'
--- stdout
HEllo

=== N, P, D: join lines
printf 'a\nb\nc\nd\n' | sed 'N;s/\n/ /'
printf 'a\nb\nc\n' | sed ':a;N;$!ba;s/\n/,/g'
--- stdout
a b
c d
a,b,c

=== hold space: reverse lines
printf '1\n2\n3\n' | sed -n '1!G;h;$p'
--- stdout
3
2
1

=== = prints line numbers, l shows invisibles
printf 'a\nb\n' | sed -n '$='
printf 'a\tb\n' | sed -n l
--- stdout
2
a\tb$

=== sed -n with p and w
printf 'x\ny\n' | sed -n '/y/w out'
cat out
--- stdout
y

=== missing final newline is kept
printf 'a\nb' | sed 's/b/c/' | wc -c
printf 'abc' | sed 's/b/B/'
--- stdout -n
3
aBc

=== sed -E with + ? {} and |
echo 'aaa-b' | sed -E 's/a+/A/'
echo 'color colour' | sed -E 's/colou?r/C/g'
echo 'x123y' | sed -E 's/[0-9]{2}/N/'
echo 'cat dog' | sed -E 's/cat|dog/pet/g'
--- stdout
A-b
C C
xN3y
pet pet

=== sed -s and -i: $ is each file's last line
printf '1\n2\n' > a; printf '3\n4\n' > b
sed -n '$p' a b
sed -s -n '$p' a b
--- stdout
4
2
4

=== empty regex reuses the last one
echo 'foo bar foo' | sed '/foo/s//X/g'
--- stdout
X bar X

=== t and T branching
printf 'ab\ncd\n' | sed 's/a/A/;t done;s/$/ (no a)/;:done'
--- stdout
Ab
cd (no a)

=== sed -f script file
printf 's/x/y/\n' > prog.sed
echo xx | sed -f prog.sed
--- stdout
yx

=== sed errors
echo x | sed 's/a/b' ; echo rc=$?
--- stdout
rc=1
--- stderr
sed: -e expression #1, char 5: unterminated `s' command

=== sed reads file operands and stdin dash
printf 'f\n' > in
echo s | sed 's/^/>/' in -
--- stdout
>f
>s

=== special characters in replacement
echo 'path' | sed 's/path/a\/b \& c/'
echo 'x' | sed 's/x/line1\nline2/'
--- stdout
a/b & c
line1
line2

=== 0,/re/ address
printf 'x\nx\nx\n' | sed '0,/x/s//y/'
--- stdout
y
x
x
