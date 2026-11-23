#!/usr/bin/env python3
"""Extract actual socket storage and exactly the two owned field expressions."""
from pathlib import Path
import re,sys
source=Path(sys.argv[1]).read_text()
def once(pattern,text):
 matches=list(re.finditer(pattern,text,re.S))
 if len(matches)!=1:raise SystemExit('expected one kernel flow boundary: '+pattern)
 return matches[0].group(1)
sock=once(r'and sock = (\{.*?\n\})\n\n\(\* An epoll',source)
close=once(r'async_close\s*=\s*(.*?)\s*;\n\s*notify;',source)
write=once(r'queue_write\s*=\s*(.*?)\s*;\n\s*enqueue\s*=',source)
Path(sys.argv[2]).write_text('(* Actual kernel sock declaration; standalone type keyword only. *)\ntype sock = '+sock+'\n')
body='open Lwt.Infix\nopen Kernel_flow_native\nlet async_close : sock -> Net.flow -> unit = '+close+'\nlet queue_write (k:sock) = '+write+'\n'
Path(sys.argv[3]).write_text('(* Actual production closures extracted without policy rewriting. *)\n'+body)
Path(sys.argv[4]).write_text('module Kernel_flow_adapter=struct include Kernel_flow_adapter include Make(Kernel_flow_trace.Lwt)end\n'+body)
