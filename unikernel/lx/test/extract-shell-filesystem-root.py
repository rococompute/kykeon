#!/usr/bin/env python3
"""Compile both actual assemblies at their original phases, or frozen bindings."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 def region(name):
  begin='(* BEGIN SOMA GENERATED SHELL '+name+' ASSEMBLY *)';end='(* END SOMA GENERATED SHELL '+name+' ASSEMBLY *)'
  if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected complete '+name+' assembly')
  return source.split(begin,1)[1].split(end,1)[0]
 if not(source.index('(* END SOMA GENERATED SHELL PATH ASSEMBLY *)') <
        source.index('(* BEGIN SOMA GENERATED SHELL SCOPE ASSEMBLY *)') <
        source.index('(* END SOMA GENERATED SHELL SCOPE ASSEMBLY *)') <
        source.index('(* BEGIN SOMA GENERATED SHELL FILESYSTEM ASSEMBLY *)')):
  raise ValueError('path/scope/filesystem initialization phases changed')
 source=region('PATH')+'\n'+region('FILESYSTEM')
else:
 if not source.startswith('let abs ='):raise ValueError('unexpected original bindings')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
