#!/usr/bin/env python3
"""Use the full production generated region and unchanged generic wrapper."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL FILESYSTEM ASSEMBLY *)';end='(* END SOMA GENERATED KERNEL FILESYSTEM ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one complete filesystem assembly')
 body=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 suffix=source.split(end,1)[1]
 public_end='(* END SOMA GENERATED KERNEL PUBLIC FILESYSTEM *)'
 if public_end in suffix:
  wrapper=suffix.split(public_end,1)[0]+public_end+'\n'
 else:wrapper=suffix.split('(* ---------------- memory',1)[0]
 if '(* BEGIN SOMA GENERATED KERNEL PUBLIC FILESYSTEM *)'in wrapper:
  if wrapper.count('(* BEGIN SOMA GENERATED KERNEL PUBLIC FILESYSTEM *)')!=1 or wrapper.count('(* END SOMA GENERATED KERNEL PUBLIC FILESYSTEM *)')!=1:raise ValueError('incomplete checked public filesystem Root')
  fragment=wrapper.strip()
  if not fragment.startswith('(* BEGIN SOMA GENERATED KERNEL PUBLIC FILESYSTEM *)'+'\nmodule Checked_kernel_public_filesystem_root : sig\n')or not fragment.endswith('let filesystem_perform = Checked_kernel_public_filesystem_root.body\n'+'(* END SOMA GENERATED KERNEL PUBLIC FILESYSTEM *)'):raise ValueError('unexpected checked public filesystem export')
 else:
  if wrapper.strip()!='let filesystem_perform action = Filesystem.native_perform filesystem_effects action':raise ValueError('generic public action wrapper changed')
 source=body+wrapper
elif not source.startswith('(* Individual effects for syscall I/O;'):raise ValueError('unexpected frozen root')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
