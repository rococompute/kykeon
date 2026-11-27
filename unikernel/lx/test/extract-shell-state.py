#!/usr/bin/env python3
"""Copy the authenticated tracked assembly or the complete frozen original."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED SHELL STATE ASSEMBLY *)';end='(* END SOMA GENERATED SHELL STATE ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one checked Shell state assembly')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('let (channel_effects, (channel_setter,'):raise ValueError('unexpected checked Shell state export')
else:
 if not source.startswith('let channel_effects ='):raise ValueError('unexpected frozen Shell state export')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+'\n# 49 "shell.ml"\n'+source+markerless_projection.read_source(Path(sys.argv[3])))
