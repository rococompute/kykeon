#!/usr/bin/env python3
"""Copy the full actual checked assembly or its byte-exact frozen original."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED SHELL COMMAND RUNTIME ASSEMBLY *)';end='(* END SOMA GENERATED SHELL COMMAND RUNTIME ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one complete command runtime root')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('let (consumable,'):raise ValueError('unexpected checked command runtime export')
else:
 if not source.startswith('(* stdin sources that `read` consumes'):raise ValueError('unexpected frozen command runtime assembly')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
