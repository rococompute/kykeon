#!/bin/sh
# Keep the deployed ELF compact and share its loadable pages with main.exe.
set -eu
strip=$1
linked=$2
out=$3
compact=$(mktemp "${out}.XXXXXXXX")
trap 'rm -f "$compact"' EXIT
"$strip" --strip-all -o "$compact" "$linked"
if /bin/cp -c "$linked" "$out" 2>/dev/null; then
  chmod u+w "$out"
  # Source and destination are local. Request delta transfers explicitly so
  # unchanged 16 KiB blocks stay shared with the linked image on APFS.
  /usr/bin/rsync --ignore-times --inplace --no-whole-file --block-size=16384 "$compact" "$out"
else
  mv -f "$compact" "$out"
fi
chmod 755 "$out"
