import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED SHELL ENTRY ASSEMBLY *)';end='(* END SOMA GENERATED SHELL ENTRY ASSEMBLY *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected one complete final entry group')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('let script_body =\n'):raise ValueError('unexpected entry root exports')
 line=1
else:
 if not source.startswith('let script_body command run_script io '):raise ValueError('unexpected frozen entry group')
 line=28200
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+f'\n# {line} "lx/shell.ml"\n'+source+'\n# 1 "shell_entry_root_suffix.txt"\n'+markerless_projection.read_source(Path(sys.argv[3])))
