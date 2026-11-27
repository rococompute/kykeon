#!/usr/bin/env python3
import markerless_projection
from pathlib import Path
import sys
s=markerless_projection.read_source(Path(sys.argv[1]))
if 'BEGIN SOMA GENERATED SHELL COMMAND DISPATCH' in s:
 from command_dispatch_projection import Dispatcher
 from command_runtime_projection import BEGIN,dictionaries
 if BEGIN in s:
  data=dictionaries(s,[('clocks','clock_texts'),('sleep','sleep_clock_effects')],
   [('Stdlib.( *. )','Shell_clock_native.( *. )'),('Stdlib.( +. )','Shell_clock_native.( +. )')])
 else:
  a=s.index('(* Native scalar and literal representations for the checked command policy. *)')
  b=s.index('(* Original literal sites',s.index('let sleep_clock_effects =',a))
  data=s[a:b]
 d=Dispatcher(s)
 rewrites=[('Stdlib.( -. )','Shell_clock_native.( -. )'),('Stdlib.( /. )','Shell_clock_native.( /. )'),('Stdlib.int_of_float','Shell_clock_native.int_of_float')]
 prelude,locals_,arms=d.projected(['uname','whoami','hostname','nproc','id','sleep','timeout','time'],model='Shell_clock_native',leaf_rewrites=rewrites,extra_text=d.failure)
 Path(sys.argv[2]).write_text('open Shell_clock_native\n'+data+prelude+'let run io stdin out kind args=\n'+locals_+' let io0=io and out0=out and selected=kind in\n let command0 io args stdin out=delegate io args ~stdin out in\n'+d.failure+'\n match kind with\n'+arms+' |_->invalid_arg "clock category"\n')
 raise SystemExit(0)
a=s.index('(* Native scalar and literal representations for the checked command policy. *)')
b=s.index('(* Original literal sites',s.index('let sleep_clock_effects =',a))
c=s.index('      | (Command.Builtin_uname | Command.Builtin_whoami')
last=s.index('      | Command.Builtin_time ->',c)
d=s.index('\n      | ',last)+1
Path(sys.argv[2]).write_text('open Shell_clock_native\n'+s[a:b]+'let run io stdin out kind args=\n let fail ?(rc=1) message=out.e message >|= fun ()->rc in\n let command io args ~stdin out=delegate io args ~stdin out in\n match kind with\n'+s[c:d]+' |_->invalid_arg "clock category"\n')
