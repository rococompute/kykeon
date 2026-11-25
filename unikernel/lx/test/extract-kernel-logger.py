from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
if sys.argv[5]=='current':
 begin='(* BEGIN SOMA GENERATED KERNEL LOGGER *)';end='(* END SOMA GENERATED KERNEL LOGGER *)'
 if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected complete checked logger initializer')
 source=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
 if not source.startswith('module Checked_kernel_log_source_root : sig\n'):raise ValueError('unexpected checked logger module')
elif not source.startswith('let src = Logs.Src.create'):raise ValueError('unexpected frozen logger')
anchor='let src = Checked_kernel_log_source_root.body\n'if sys.argv[5]=='current'else'let src = Logs.Src.create \"lx\" ~doc:\"Linux personality\"\n'
if source.count(anchor)!=1:raise ValueError('expected one public source publication')
source=source.replace(anchor,anchor+' let ()=published:=Some src\n')
Path(sys.argv[4]).write_text(Path(sys.argv[2]).read_text()+source+Path(sys.argv[3]).read_text())
