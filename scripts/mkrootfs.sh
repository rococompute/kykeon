#!/bin/sh
# mkrootfs.sh OUT.tar [[--dereference | --archive-tree] SRC=DEST ...]
# --archive-tree streams a dereferenced tree whose destination is disjoint
# from the other layers.
# mkrootfs.sh OUT.tar --from-stage DIRECTORY
# Build the agent's dummy filesystem as a pax tar (the unikernel's "rootfs"
# block device).  Each SRC is copied to DEST inside the image; /home/agent
# and /tmp always exist.  The dummy shell's commands, /dev and /etc are
# added by the unikernel at boot unless the image provides them.
set -eu
out=$1; shift
mtree=
tar_version=$(tar --version 2>/dev/null || true)
if [ "${1:-}" = --from-stage ]; then
  [ "$#" -eq 2 ] && [ -d "$2" ] || {
    echo "mkrootfs.sh: --from-stage requires one directory" >&2
    exit 2
  }
  stage=$2
else
  scratch=$(mktemp -d "${TMPDIR:-/tmp}/rootfs.XXXXXX")
  trap 'rm -rf "$scratch"' EXIT
  stage=$scratch/root
  mkdir -p "$stage/home/agent" "$stage/tmp" "$stage/usr/bin"
  platform=$(uname -s)
  mask=$(umask)
  while [ "$#" -gt 0 ]; do
    copy_tree=-R
    if [ "$1" = --archive-tree ]; then
      [ "$#" -ge 2 ] || { echo "mkrootfs.sh: missing tree" >&2; exit 2; }
      shift
      case "$tar_version" in
        *bsdtar*)
          spec=$1; shift
          dest=${spec#*=}
          mkdir -p "$stage$(dirname "$dest")"
          mtree=$scratch/tree.mtree
          python3 "$(dirname "$0")/archive-tree.py" "${spec%%=*}" "${spec#*=}" "$mask" "$mtree"
          continue ;;
      esac
      copy_tree=-RL
    elif [ "$1" = --dereference ]; then
      [ "$#" -ge 2 ] || { echo "mkrootfs.sh: missing source after --dereference" >&2; exit 2; }
      copy_tree=-RL; shift
    fi
    spec=$1; shift
    src=${spec%%=*}; dest=${spec#*=}
    mkdir -p "$stage$(dirname "$dest")"
    if [ -d "$src" ]; then
      mkdir -p "$stage$dest"
      cp "$copy_tree" "$src/." "$stage$dest"
    elif [ "$platform" = Darwin ] && [ -f "$src" ] && [ ! -L "$src" ] &&
         [ ! -e "$stage$dest" ] && [ ! -L "$stage$dest" ]; then
      # Clone new payload files on APFS. cp -c preserves source permissions
      # and mtime, whereas an ordinary staged copy applies umask and dates
      # the new file. Existing overlay targets keep ordinary cp semantics.
      mode=$(stat -f %Lp "$src")
      cp -c "$src" "$stage$dest"
      chmod "$(printf '%o' "$((0$mode & 0777 & ~0$mask))")" "$stage$dest"
      touch -m "$stage$dest"
    else
      cp "$src" "$stage$dest"
    fi
  done
fi
# bsdtar: pax format, numeric owners, no macOS metadata
set -- .
if [ -n "$mtree" ]; then set -- . "@$mtree"; fi
if echo "$tar_version" | grep -q 'GNU tar'; then
  tar --format pax --numeric-owner --owner=1000 --group=1000 -b 64 -cf "$out" -C "$stage" "$@"
else
  # Restricted pax emits an extended header only when the ustar header
  # cannot represent the entry. The guest reads integer mtimes from ustar.
  COPYFILE_DISABLE=1 tar --format paxr --no-mac-metadata --uid 1000 --gid 1000 -b 64 -cf "$out" -C "$stage" "$@"
fi
if [ "$out" != - ]; then
  # Start large files on 16 KiB boundaries so guests can share their pages.
  python3 "$(dirname "$0")/align-tar.py" "$out"
  echo "$out: $(du -h "$out" | cut -f1)"
fi
