#!/bin/sh
# GNU bash and coreutils on the Kykeon kernel: the rename, trailing-slash and
# create/remove semantics that GNU mv, cp, rm and bash redirections rely on.
# Coding agents (Claude Code, for one) run these real binaries, not the dummy
# shell's builtins, so a kernel gap here clobbers files in an agent's guest:
# GNU mv's first renameat2(RENAME_NOREPLACE) replaced /tmp with a file.
#
# Needs an ARM64 glibc sysroot that has bash and coreutils. The default is
# soma-builder's toolchain overlay; set KYKEON_GNU_SYSROOT to use another.
# Exits 77 (skipped) when there is none.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
sysroot=${KYKEON_GNU_SYSROOT:-$here/../soma-builder/_build/overlay}
if [ ! -f "$sysroot/bin/bash" ] || [ ! -f "$sysroot/usr/bin/mv" ]; then
  echo "gnu-fs-semantics: skipped: no ARM64 sysroot with bash and coreutils at $sysroot" >&2
  echo "gnu-fs-semantics: build soma-builder's toolchain overlay or set KYKEON_GNU_SYSROOT" >&2
  exit 77
fi
run=$here/build/gnu-fs-semantics
rm -rf "$run"
mkdir -p "$run/stage/opt/gnu/bin" "$run/stage/home/agent"
python3 - "$here/scripts" "$sysroot" "$run/stage" <<'PY'
import shutil, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from linux_payload import rooted_file, runtime_libraries
sysroot, stage = Path(sys.argv[2]), Path(sys.argv[3])
tools = stage / "opt/gnu/bin"
for name, guest in [("bash", "/bin/bash"), ("mv", "/usr/bin/mv"), ("cp", "/usr/bin/cp"),
                    ("rm", "/usr/bin/rm"), ("mkdir", "/usr/bin/mkdir"), ("cat", "/usr/bin/cat"),
                    ("tr", "/usr/bin/tr")]:
    source = rooted_file(sysroot, guest)
    if source is None:
        sys.exit(f"gnu-fs-semantics: {guest} missing from {sysroot}")
    shutil.copy(source, tools / name)
for guest, source in runtime_libraries(tools, sysroot, "/opt/gnu/bin").items():
    target = stage / guest.lstrip("/")
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(source, target)
PY
cat > "$run/stage/home/agent/check.sh" <<'GUEST'
# Each case states the Linux/GNU result.
G=/opt/gnu/bin
P=0; F=0
ok(){ if eval "$2"; then echo "PASS $1"; P=$((P+1)); else echo "FAIL $1"; F=$((F+1)); fi; }
W=/home/agent/fs
mk(){ cd /; $G/rm -rf $W; $G/mkdir -p $W; cd $W; }
mk; echo a > f; $G/mkdir d; $G/mv f d/ 2>/dev/null; ok "mv file dir/ moves into dir" '[ -d d ] && [ "$($G/cat d/f)" = a ]'
mk; echo a > f; $G/mkdir d; $G/mv f d 2>/dev/null; ok "mv file dir moves into dir" '[ -d d ] && [ "$($G/cat d/f)" = a ]'
mk; echo a > f; $G/mv f nod/ 2>/dev/null; s=$?; ok "mv file missing/ fails, file kept" '[ $s -ne 0 ] && [ -f f ] && [ ! -e nod ]'
mk; echo a > f; echo b > g; $G/mv f g/ 2>/dev/null; s=$?; ok "mv file onto file/ fails" '[ $s -ne 0 ] && [ "$($G/cat g)" = b ] && [ -f f ]'
mk; $G/mkdir d; $G/mv d nod/ 2>/dev/null; s=$?; ok "mv dir to new-name/ renames it" '[ $s -eq 0 ] && [ -d nod ] && [ ! -e d ]'
mk; $G/mkdir d; echo b > g; $G/mv -T d g 2>/dev/null; s=$?; ok "mv -T dir onto file fails (ENOTDIR)" '[ $s -ne 0 ] && [ -d d ] && [ "$($G/cat g)" = b ]'
mk; echo a > f; $G/mkdir d; $G/mv -T f d 2>/dev/null; s=$?; ok "mv -T file onto dir fails (EISDIR)" '[ $s -ne 0 ] && [ -d d ] && [ -f f ]'
mk; $G/mkdir -p a n/x; $G/mv -T a n 2>/dev/null; s=$?; ok "mv -T dir onto non-empty dir fails (ENOTEMPTY)" '[ $s -ne 0 ] && [ -d a ] && [ -d n/x ]'
mk; $G/mkdir -p a e; echo z > a/z; $G/mv -T a e 2>/dev/null; s=$?; ok "mv -T dir onto empty dir replaces it" '[ $s -eq 0 ] && [ ! -e a ] && [ "$($G/cat e/z)" = z ]'
mk; echo a > f; echo b > g; $G/mv -n f g 2>/dev/null; ok "mv -n keeps existing target" '[ "$($G/cat g)" = b ] && [ -f f ]'
mk; echo a > f; echo b > g; $G/mv f g; ok "mv file over file replaces" '[ "$($G/cat g)" = a ] && [ ! -e f ]'
mk; echo a > f; echo b > g; $G/mv --exchange f g 2>/dev/null; s=$?; ok "mv --exchange (unsupported flag) changes nothing" '[ $s -ne 0 ] && [ "$($G/cat f)" = a ] && [ "$($G/cat g)" = b ]'
mk; $G/mkdir -p d/sub; $G/mv d d/sub/ 2>/dev/null; s=$?; ok "mv dir into own subtree fails" '[ $s -ne 0 ] && [ -d d/sub ]'
mk; echo a > f; $G/mv f f 2>/dev/null; ok "mv f f leaves f" '[ "$($G/cat f)" = a ]'
mk; echo a > f; $G/mv f ./f/ 2>/dev/null; s=$?; ok "mv f f/ fails, f kept" '[ $s -ne 0 ] && [ "$($G/cat f)" = a ]'
mk; echo a > .hid; $G/mkdir d; $G/mv .hid d/; ok "mv dotfile into dir" '[ -f d/.hid ]'
mk; $G/mkdir d; echo a > d/f; $G/mv d/f .; ok "mv into ." '[ -f f ] && [ ! -e d/f ] && [ -d d ]'
mk; echo a > f; $G/mkdir d; $G/mv "$W/f" "$W/d/"; ok "mv absolute into dir/" '[ -f d/f ]'
mk; echo a > f; $G/mkdir d; $G/cp f d/; ok "cp file dir/" '[ "$($G/cat d/f)" = a ] && [ -f f ]'
mk; echo a > f; $G/mkdir d; $G/cp f d; ok "cp file dir copies into" '[ -d d ] && [ "$($G/cat d/f)" = a ]'
mk; echo a > f; $G/cp f nod/ 2>/dev/null; s=$?; ok "cp file missing/ fails" '[ $s -ne 0 ] && [ ! -e nod ]'
mk; $G/mkdir -p d/e; echo a > d/e/f; $G/cp -r d d2; ok "cp -r tree" '[ "$($G/cat d2/e/f)" = a ]'
mk; $G/mkdir d; $G/mkdir d 2>/dev/null; s=$?; ok "mkdir existing fails" '[ $s -ne 0 ]'
mk; $G/mkdir d/; ok "mkdir d/ creates d" '[ -d d ]'
mk; $G/mkdir -p a/b/c; ok "mkdir -p nested" '[ -d a/b/c ]'
mk; echo a > f; $G/mkdir -p f/x 2>/dev/null; s=$?; ok "mkdir -p through file fails" '[ $s -ne 0 ] && [ -f f ]'
mk; $G/mkdir -p d/e; $G/rm d 2>/dev/null; s=$?; ok "rm dir without -r fails" '[ $s -ne 0 ] && [ -d d ]'
mk; $G/mkdir -p d/e; echo a > d/e/f; $G/rm -rf d; ok "rm -rf tree" '[ ! -e d ]'
mk; $G/mkdir -p d/e; $G/rm -d d 2>/dev/null; s=$?; ok "rm -d non-empty fails" '[ $s -ne 0 ] && [ -d d/e ]'
mk; $G/mkdir d; $G/rm -r d/; ok "rm -r d/ removes d" '[ ! -e d ]'
mk; echo a > f; $G/rm f/ 2>/dev/null; s=$?; ok "rm f/ (file) fails" '[ $s -ne 0 ] && [ -f f ]'
mk; echo a > f; $G/cat f/ >/dev/null 2>&1; s=$?; ok "cat f/ fails (ENOTDIR)" '[ $s -ne 0 ]'
mk; echo a > f; $G/cat ./f >/dev/null 2>&1; s=$?; ok "cat ./f reads" '[ $s -eq 0 ]'
mk; $G/mkdir d; ( echo x > d ) 2>/dev/null; s=$?; ok "redirect > dir fails (EISDIR)" '[ $s -ne 0 ] && [ -d d ]'
mk; ( echo x > nod/ ) 2>/dev/null; s=$?; ok "redirect > missing/ fails" '[ $s -ne 0 ] && [ ! -e nod ]'
mk; echo a > f; ( set -C; echo b > f ) 2>/dev/null; s=$?; ok "set -C noclobber (O_EXCL) refuses" '[ $s -ne 0 ] && [ "$($G/cat f)" = a ]'
mk; echo a > f; ( echo b >| f ); ok ">| overwrites" '[ "$($G/cat f)" = b ]'
mk; echo a > f; ( echo b > f/x ) 2>/dev/null; s=$?; ok "create under a file fails" '[ $s -ne 0 ] && [ "$($G/cat f)" = a ]'
mk; echo a > f; echo b >> f; ok ">> appends" '[ "$($G/tr -d "\n" < f)" = ab ]'
mk; $G/mkdir d; cd d; $G/rm -rf ../d; cd $W; ok "rm -rf cwd" '[ ! -e d ]'
mk; echo a > f; exec 3<f; $G/rm f; ok "read unlinked open file" '[ "$($G/cat <&3)" = a ]'; exec 3<&-
mk; [ -d /tmp/ ]; ok "test -d /tmp/" '[ -d /tmp/ ]'
mk; echo a > f; ok "test -d f/ is false" '! [ -d f/ ] && ! [ -e f/ ]'
mk; echo hi > a; $G/mv a /tmp/; ok "mv into /tmp/ keeps /tmp a directory" '[ -d /tmp ] && [ -f /tmp/a ]'
echo "gnu-fs-semantics: pass=$P fail=$F"
GUEST
sh "$here/scripts/mkrootfs.sh" "$run/rootfs.tar" --from-stage "$run/stage" > "$run/mkrootfs.log" 2>&1
sh "$here/scripts/run.sh" "$run/rootfs.tar" --stdin-null --console=screen --timeout=60 \
  --cmd='"/opt/gnu/bin/bash /home/agent/check.sh"' > "$run/console.log" 2>&1 || true
grep -E '^(PASS|FAIL) ' "$run/console.log" || true
if grep -q '^gnu-fs-semantics: pass=[0-9]* fail=0$' "$run/console.log"; then
  grep '^gnu-fs-semantics: ' "$run/console.log"
  rm -rf "$run"
else
  grep '^gnu-fs-semantics: ' "$run/console.log" || echo "gnu-fs-semantics: no result; see $run/console.log" >&2
  exit 1
fi
