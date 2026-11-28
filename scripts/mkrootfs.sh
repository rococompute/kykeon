#!/bin/sh
# mkrootfs.sh OUT.tar [SRC=DEST ...]
# mkrootfs.sh OUT.tar --from-stage DIRECTORY
# Build the agent's dummy filesystem as a pax tar (the unikernel's "rootfs"
# block device).  Each SRC is copied to DEST inside the image; /home/agent
# and /tmp always exist.  The dummy shell's commands, /dev and /etc are
# added by the unikernel at boot unless the image provides them.
set -eu
out=$1; shift
if [ "${1:-}" = --from-stage ]; then
  [ "$#" -eq 2 ] && [ -d "$2" ] || {
    echo "mkrootfs.sh: --from-stage requires one directory" >&2
    exit 2
  }
  stage=$2
else
  stage=$(mktemp -d "${TMPDIR:-/tmp}/rootfs.XXXXXX")
  trap 'rm -rf "$stage"' EXIT
  mkdir -p "$stage/home/agent" "$stage/tmp" "$stage/usr/bin"
  for spec in "$@"; do
    src=${spec%%=*}; dest=${spec#*=}
    mkdir -p "$stage$(dirname "$dest")"
    if [ -d "$src" ]; then mkdir -p "$stage$dest"; cp -R "$src/." "$stage$dest"; else cp "$src" "$stage$dest"; fi
  done
fi
# bsdtar: pax format, numeric owners, no macOS metadata
if tar --version 2>/dev/null | grep -q 'GNU tar'; then
  tar --format pax --numeric-owner --owner=1000 --group=1000 -cf "$out" -C "$stage" .
else
  COPYFILE_DISABLE=1 tar --format pax --no-mac-metadata --uid 1000 --gid 1000 -cf "$out" -C "$stage" .
fi
echo "$out: $(du -h "$out" | cut -f1)"
