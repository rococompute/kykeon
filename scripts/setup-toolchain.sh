#!/bin/sh
# setup-toolchain.sh: create (or bring up to date) kykeon's opam switch.
#
# The switch is OCaml 5.5.2 with solo5, ocaml-solo5 and mirage from the
# rococompute/mirage-mac opam overlay: solo5-hvt on Hypervisor.framework with
# user memory, the one guest region that may hold code, which kykeon runs its
# Linux programs in. Nothing outside the switch is changed; running it again
# fetches the overlay and upgrades the switch to it. A switch this script did
# not make is never changed.
#
# KYKEON_SWITCH   switch name (default: kykeon)
# KYKEON_OVERLAY  overlay URL (default: the overlay's user-memory branch on GitHub)
set -eu
switch=${KYKEON_SWITCH:-kykeon}
repo=rococompute-mirage-mac
url=${KYKEON_OVERLAY:-git+https://github.com/rococompute/mirage-mac-opam-repository.git#user-memory}
pkgs="solo5 ocaml-solo5 mirage ocamlfind"

[ "$(uname -sm)" = "Darwin arm64" ] || { echo "kykeon: needs macOS on Apple silicon" >&2; exit 2; }
for f in llvm lld aarch64-elf-gcc; do
  brew list --versions "$f" >/dev/null 2>&1 ||
    { echo "kykeon: missing Homebrew package $f; run: brew install llvm lld aarch64-elf-gcc" >&2; exit 2; }
done

# opam repository names are global: reuse ours, never re-point another's.
have=$(opam repo list --all 2>/dev/null | awk -v r="$repo" '$1 == r { print $2 }')
if [ -n "$have" ] && [ "$have" != "$url" ]; then
  echo "kykeon: opam repository $repo already points at $have, not $url." >&2
  echo "  Set KYKEON_OVERLAY=$have to use it, or: opam repo set-url $repo $url" >&2
  exit 2
fi

if opam switch list --short | grep -qx "$switch"; then
  # Only a switch this script made (it has our repository) is changed: other
  # switches may be shared, and stay as they are.
  opam repo list --switch="$switch" --short 2>/dev/null | grep -qx "$repo" || {
    echo "kykeon: switch '$switch' was not made by setup-toolchain.sh; leaving it alone." >&2
    echo "  Use another name: KYKEON_SWITCH=<new switch> $0" >&2
    exit 2
  }
  opam update --switch="$switch" "$repo"
  opam install --switch="$switch" -y $pkgs
  opam upgrade --switch="$switch" -y $pkgs
else
  opam switch create "$switch" ocaml-base-compiler.5.5.2 \
    --repositories="$repo=$url,default" --no-switch -y
  opam install --switch="$switch" -y $pkgs
fi
echo "kykeon: switch '$switch' is ready; build with: make -C unikernel"
