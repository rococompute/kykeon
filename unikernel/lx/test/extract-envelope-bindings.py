#!/usr/bin/env python3
"""Compile actual production envelope glue against instrumented native leaves."""
from pathlib import Path
import sys
s=Path(sys.argv[1]).read_text()
a=s.index('  let path_arg i =',s.index('let syscall th nr'))
b=s.index('  let filesystem action',a)
c=s.index('  | Dispatch.Sys_getsockopt ->')
d=s.index('  | Dispatch.Sys_sendto',c)
e=s.index('  | Dispatch.Sys_unknown ->')
f=s.index('\n(* ---------------- the thread loop',e)
Path(sys.argv[2]).write_text('open Kernel_envelope_native\nlet path th nr i=\n let p=th.proc in let a i=reg th i in\n'+s[a:b]+' path_arg i\nlet syscall th nr category=\n let p=th.proc in let a i=reg th i in match category with\n'+s[c:d]+s[e:f]+' | _ -> invalid_arg "envelope category"\n')
