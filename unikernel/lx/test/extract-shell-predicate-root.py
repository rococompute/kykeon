import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if sys.argv[5]=='current':
 parts=[];positions=[]
 for part in ['with','public','expr']:
  begin=f'(* BEGIN SOMA GENERATED SHELL PREDICATE {part.upper()} *)';end=f'(* END SOMA GENERATED SHELL PREDICATE {part.upper()} *)'
  if source.count(begin)!=1 or source.count(end)!=1:raise ValueError('expected complete predicate region: '+part)
  fragment=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
  export={'with':'test_eval_with','public':'test_eval','expr':'expr_eval'}[part]
  if not fragment.startswith('let '+export+' =\n'):raise ValueError('unexpected predicate export: '+part)
  parts.append(fragment);positions.append(source.index(begin))
 if positions!=sorted(positions):raise ValueError('predicate setup order changed')
 source='\n'.join(parts)
elif not source.startswith('let test_eval_with\n'):raise ValueError('unexpected frozen predicate group')
Path(sys.argv[4]).write_text(markerless_projection.read_source(Path(sys.argv[2]))+source+markerless_projection.read_source(Path(sys.argv[3])))
