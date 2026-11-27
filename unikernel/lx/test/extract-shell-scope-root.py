#!/usr/bin/env python3
"""Copy the actual complete generated scope group or the frozen original."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED SHELL SCOPE ASSEMBLY *)';end='(* END SOMA GENERATED SHELL SCOPE ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one checked complete scope group')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('let (scope_canonical, (scope_native,'):raise ValueError('unexpected scope export')
else:
 if not source.startswith('(* Canonical data stays'):raise ValueError('unexpected frozen scope export')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
