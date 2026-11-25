from pathlib import Path
import argparse
p=argparse.ArgumentParser();g=p.add_mutually_exclusive_group(required=True);g.add_argument('--kernel');g.add_argument('--originals',nargs=3)
for name in ['prefix','base','observers','middle','late','suffix','output']:p.add_argument('--'+name,required=True)
a=p.parse_args()
if a.kernel:
 source=Path(a.kernel).read_text();parts=[];positions=[]
 for part in ['execution','dump','startup']:
  begin='(* BEGIN SOMA GENERATED KERNEL '+part.upper()+' BOOTSTRAP *)';end='(* END SOMA GENERATED KERNEL '+part.upper()+' BOOTSTRAP *)'
  if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected complete bootstrap phase: '+part)
  body=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
  if part=='execution':
   aliases='module Exec = Kernel_exec\nmodule Exec_runtime = Kernel_exec\n'
   if not source[:source.index(begin)].endswith(aliases):raise ValueError('execution aliases changed')
   body=aliases+body
  parts.append(body);positions.append(source.index(begin))
 checks=[positions[0],source.index('(* BEGIN SOMA GENERATED KERNEL PROGRAM ASSEMBLY *)'),positions[1],source.index('(* BEGIN SOMA GENERATED KERNEL RUNTIME ASSEMBLY *)'),positions[2]]
 if checks!=sorted(checks):raise ValueError('bootstrap phase moved across runtime preparation')
else:parts=[Path(name).read_text()for name in a.originals]
text=Path(a.prefix).read_text()+Path(a.base).read_text()+Path(a.observers).read_text()+parts[0]+Path(a.middle).read_text()+parts[1]+Path(a.late).read_text()+parts[2]+Path(a.suffix).read_text()
Path(a.output).write_text(text)
