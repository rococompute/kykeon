#!/usr/bin/env python3
"""Embed the actual authenticated routing expression or frozen original wiring."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL SYSCALL ROUTING *)'
 end='(* END SOMA GENERATED KERNEL SYSCALL ROUTING *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('missing unique checked routing assembly')
 source=source.split(begin,1)[1].split(end,1)[0]
 if not source.strip().startswith('let (syscall_routes, syscall) ='):raise ValueError('unexpected checked routing export')
else:
 if not source.startswith('let syscall_routes ='):raise ValueError('unexpected frozen routing export')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
