#!/usr/bin/env python3
"""Use the full production generated region and unchanged generic wrapper."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL FILESYSTEM ASSEMBLY *)';end='(* END SOMA GENERATED KERNEL FILESYSTEM ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one complete filesystem assembly')
 body=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 wrapper=source.split(end,1)[1].split('(* ---------------- memory',1)[0]
 if wrapper.strip()!='let filesystem_perform action = Filesystem.native_perform filesystem_effects action':raise ValueError('generic public action wrapper changed')
 source=body+wrapper
elif not source.startswith('(* Individual effects for syscall I/O;'):raise ValueError('unexpected frozen root')
Path(sys.argv[4]).write_text(Path(sys.argv[2]).read_text()+source+Path(sys.argv[3]).read_text())
