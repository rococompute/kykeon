#!/usr/bin/env python3
from pathlib import Path
import sys
s=Path(sys.argv[1]).read_text()
a=s.index('(* Native scalar and literal representations for the checked command policy. *)')
b=s.index('(* Original literal sites',s.index('let sleep_clock_effects =',a))
c=s.index('      | (Command.Builtin_uname | Command.Builtin_whoami')
last=s.index('      | Command.Builtin_time ->',c)
d=s.index('\n      | ',last)+1
Path(sys.argv[2]).write_text('open Shell_clock_native\n'+s[a:b]+'let run io stdin out kind args=\n let fail ?(rc=1) message=out.e message >|= fun ()->rc in\n let command io args ~stdin out=delegate io args ~stdin out in\n match kind with\n'+s[c:d]+' |_->invalid_arg "clock category"\n')
