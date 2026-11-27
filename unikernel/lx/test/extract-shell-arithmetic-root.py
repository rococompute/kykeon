import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED SHELL ARITHMETIC ASSEMBLY *)';end='(* END SOMA GENERATED SHELL ARITHMETIC ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one complete arithmetic assembly')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('module Checked_shell_arithmetic_tokens_root : sig'):raise ValueError('unexpected checked arithmetic exports')
elif not source.startswith('let arith_tokens expr ='):raise ValueError('unexpected frozen arithmetic')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
