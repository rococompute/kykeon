#!/usr/bin/env python3
import markerless_projection
from pathlib import Path
import sys
s=markerless_projection.read_source(Path(sys.argv[1]))
if 'BEGIN SOMA GENERATED SHELL COMMAND DISPATCH' in s:
 from command_dispatch_projection import Dispatcher
 from command_runtime_projection import BEGIN,dictionaries
 if BEGIN in s:data=dictionaries(s,[('line_literals','lines_literals'),('text','lines_text_effects')],[('Stdlib.( ^ )','Shell_lines_native.( ^ )')])
 else:
  a=s.index('(* Original literal sites and scalar/string/list operations for nl/yes. *)')
  b=s.index('let fixed_tools',s.index('let lines_text_effects =',a))
  data=s[a:b]
 prelude,locals_,arms=Dispatcher(s).projected(['nl','yes'],model='Shell_lines_native',leaf_rewrites=[('Stdlib.( <> )','Shell_lines_native.( <> )')])
 Path(sys.argv[2]).write_text('open Shell_lines_native\n'+data+prelude+'let run io stdin out category args=\n'+locals_+' let io0=io and out0=out in\n match category with\n'+arms+' |_->invalid_arg "lines category"\n')
 raise SystemExit(0)
a=s.index('(* Original literal sites and scalar/string/list operations for nl/yes. *)');b=s.index('let fixed_tools',s.index('let lines_text_effects =',a))
c=s.index('      | Command.Builtin_nl ->');d=s.index('      | Command.Builtin_cp ->',c)
e=s.index('      | Command.Builtin_yes ->');f=s.index('      | Command.Builtin_external ->',e)
Path(sys.argv[2]).write_text('open Shell_lines_native\n'+s[a:b]+'let run io stdin out category args=\n match category with\n'+s[c:d]+s[e:f]+' |_->invalid_arg "lines category"\n')
