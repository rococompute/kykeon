import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED SHELL DISPATCH HELPERS *)';end='(* END SOMA GENERATED SHELL DISPATCH HELPERS *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one complete dispatch helpers assembly')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('module Checked_shell_dispatch_parse_root : sig'):raise ValueError('unexpected checked dispatch exports')
elif not source.startswith('let parse_tokens toks ='):raise ValueError('unexpected frozen dispatch helpers')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
