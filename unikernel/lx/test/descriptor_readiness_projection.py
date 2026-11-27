"""Copy actual typed component constructors; validate a separately typed wait model.

The full concrete root is compiled and exercised by its native/bytecode suite.
The older wait model uses unrelated thread types, so its unchanged generic
provider applications are retained only after checking concrete production wiring.
"""
import markerless_projection
from pathlib import Path
import re
BEGIN='(* BEGIN SOMA GENERATED KERNEL DESCRIPTOR READINESS ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL DESCRIPTOR READINESS ASSEMBLY *)'
def root_fragment(source):
 if source.count(BEGIN)!=1 or source.count(END)!=1:raise ValueError('expected complete descriptor/readiness root')
 root=source.split(BEGIN,1)[1].split(END,1)[0]
 if not root.lstrip().startswith('let (reg,')or not root.rstrip().endswith('Checked.body'):raise ValueError('unexpected complete root export')
 return root
def component(source,components):
 root=root_fragment(source);normalized=' '.join(root.split())
 uses=re.findall(r'Soma_effect.call_callback \(\(Obj.magic (\w+)\), \(Obj.magic \(\)\)\)\), \(fun (\w+) ->',normalized)
 by_value={value:name for name,value in uses}
 declarations={}
 for name,definition in re.findall(r'\(\* native kernel_descriptor_readiness_root_primitives\.(\w+) \*\)(.*?)(?=\n\s*\n)',root,re.S):
  match=re.search(r'\blet (\w+)\s*:',definition)
  if match is None:raise ValueError('missing typed native getter: '+name)
  if name in declarations:raise ValueError('duplicate native getter: '+name)
  declarations[name]=(match[1],definition.strip())
 required={};constructors=[];local=set()
 for name,public in components:
  matches=re.findall(r'\blet ('+re.escape(name)+r'\d*) = (.*?) in ',normalized)
  if len(matches)!=1:raise ValueError('expected unique compiled constructor: '+name)
  actual,expression=matches[0];expression=expression.replace('Obj.magic ','')
  params=set(re.findall(r'\b\w+\b',' '.join(re.findall(r'fun (.*?) ->',expression))))
  identifiers=set(re.findall(r'\b[A-Za-z_][A-Za-z_0-9]*\b',expression))-params-{'fun'}
  for value in identifiers-local:
   if value in by_value:required[value]=(by_value[value],True)
   else:raise ValueError('unresolved compiled constructor input: '+value)
  constructors.append('let '+actual+' = '+expression+'\n');local.add(actual)
  if actual!=public:constructors.append('let '+public+' = '+actual+'\n')
 names=sorted({name for name,_ in required.values()})
 code='module Descriptor_readiness_leaves=struct\n'+'\n\n'.join(declarations[name][1]for name in names)+'\nend\n'
 for value,(name,called)in sorted(required.items()):code+='let '+value+' = Descriptor_readiness_leaves.'+declarations[name][0]+(' ()'if called else '')+'\n'
 return code+''.join(constructors)
def boxed_wait(source):
 root=root_fragment(source);normalized=' '.join(root.split())
 def binding(name,target):
  marker='(* native kernel_descriptor_readiness_root_primitives.'+name+' *)'
  if root.count(marker)!=1:raise ValueError('expected unique native getter: '+name)
  code=root.split(marker,1)[1].split('\n\n',1)[0]
  if not re.search(r'=\s*fun a0 -> '+re.escape(target)+r'\s*$',code):raise ValueError('native getter target changed: '+name)
  uses=re.findall(r'Soma_effect.call_callback \(\(Obj.magic '+name+r'\), \(Obj.magic \(\)\)\)\), \(fun (\w+) ->',normalized)
  if len(uses)!=1:raise ValueError('expected checked getter preparation: '+name)
  return uses[0]
 names={name:binding(name,target)for name,target in [('native_wait_fields','Kernel_wait_root.native_fields'),('wait_entry','Kernel_wait_root.wait_setup'),('clock','mono_ns'),('changed','changed'),('sleep','sleep_ns'),('pick','Lwt.pick')]}
 for name,target in [('deliverable','Kernel_wait_root.signal_reader'),('await_change','Lwt_condition.wait')]:
  marker='(* native kernel_descriptor_readiness_root_primitives.'+name+' *)';code=' '.join(root.split(marker,1)[1].split('\n\n',1)[0].split())
  if not re.search(r'= fun a0 -> \(fun value0 -> \('+re.escape(target)+r' : Soma_callable_[0-9a-f]+\.t\) value0\)$',code):raise ValueError('closed wait eta function changed: '+name)
  uses=re.findall(r'Soma_effect.call_callback \(\(Obj.magic '+name+r'\), \(Obj.magic \(\)\)\)\), \(fun (\w+) ->',normalized)
  if len(uses)!=1:raise ValueError('missing closed wait input')
  names[name]=uses[0]
 expected='let (alive, interrupt) = Obj.magic '+names['native_wait_fields']+' in let wait = Obj.magic '+names['wait_entry']+' alive '+names['deliverable']+' '+names['clock']+' '+names['await_change']+' '+names['changed']+' '+names['sleep']+' '+names['pick']+' in '
 if expected not in normalized:raise ValueError('concrete wait preparation changed')
 frozen=markerless_projection.read_source(Path(__file__).with_name('ocaml_kernel_descriptor_readiness_root_original.txt'))
 return frozen[frozen.index('let wait_effects ='):frozen.index('let (apply_abi_writes, ts_ns)')]

def validate_shared(source):
 root=root_fragment(source);normalized=' '.join(root.split())
 for name,target in [('shared_entry','Kernel_shared_maps.shared'),('poke','Guest.poke')]:
  marker='(* native kernel_descriptor_readiness_root_primitives.'+name+' *)'
  if root.count(marker)!=1:raise ValueError('expected unique shared primitive: '+name)
  code=root.split(marker,1)[1].split('\n\n',1)[0]
  if not re.search(r'=\s*fun a0 -> '+re.escape(target)+r'\s*$',code):raise ValueError('shared primitive target changed: '+name)
  uses=re.findall(r'Soma_effect.call_callback \(\(Obj.magic '+name+r'\), \(Obj.magic \(\)\)\)\), \(fun (\w+) ->',normalized)
  if uses!=[name+'0']:raise ValueError('shared getter preparation changed: '+name)
 if 'let shared = Obj.magic shared_entry0 shared_maps poke0 in 'not in normalized or 'Soma_effect.new_table (Uint63.of_int (8))'not in normalized:raise ValueError('concrete shared table/wiring changed')
