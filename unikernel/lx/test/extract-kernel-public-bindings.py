from pathlib import Path
import json,sys
source=Path(sys.argv[1]).read_text();parts=[];positions=[]
for part in ['bind','public','objects','processes','ret']:
 if sys.argv[5]=='current':
  begin=f'(* BEGIN SOMA GENERATED KERNEL PUBLIC {part.upper()} *)';end=f'(* END SOMA GENERATED KERNEL PUBLIC {part.upper()} *)'
  if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('incomplete public Kernel phase: '+part)
  fragment=source.split(begin,1)[1].split(end,1)[0].lstrip('\n');positions.append(source.index(begin))
 else:fragment=json.loads(source)[part]
 parts.append(fragment)
if positions and positions!=sorted(positions):raise ValueError('public Kernel phases reordered')
Path(sys.argv[4]).write_text(Path(sys.argv[2]).read_text()+'\n'.join(parts)+Path(sys.argv[3]).read_text())
