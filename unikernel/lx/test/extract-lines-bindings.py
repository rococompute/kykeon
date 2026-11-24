#!/usr/bin/env python3
from pathlib import Path
import sys
s=Path(sys.argv[1]).read_text();a=s.index('(* Original literal sites and scalar/string/list operations for nl/yes. *)');b=s.index('let fixed_tools',s.index('let lines_text_effects =',a))
c=s.index('      | Command.Builtin_nl ->');d=s.index('      | Command.Builtin_cp ->',c)
e=s.index('      | Command.Builtin_yes ->');f=s.index('      | Command.Builtin_external ->',e)
Path(sys.argv[2]).write_text('open Shell_lines_native\n'+s[a:b]+'let run io stdin out category args=\n match category with\n'+s[c:d]+s[e:f]+' |_->invalid_arg "lines category"\n')
