"""Validate a borrowed root export for older tests with isolated nominal types.

The complete actual root is independently compiled in native and bytecode.
These older fixtures retain only the direct native alias after checking its
getter, preparation and position in the production return tuple.
"""
import re
BEGIN='(* BEGIN SOMA GENERATED KERNEL EARLY ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL EARLY ASSEMBLY *)'
def borrowed(source,name,target):
 if source.count(BEGIN)!=1 or source.count(END)!=1:raise ValueError('expected complete early root')
 root=source.split(BEGIN,1)[1].split(END,1)[0]
 if not root.lstrip().startswith('let (image_memory, (signal_memory, (trace, (((mono_ns, real_s), sleep_ns), (mkobj, (process_owned, { Kernel_initial_state.procs;'):
  raise ValueError('unexpected public early export pattern')
 marker='(* native kernel_early_root_primitives.'+name+' *)'
 if root.count(marker)!=1:raise ValueError('expected unique borrowed early primitive: '+name)
 definition=root.split(marker,1)[1].split('\n\n',1)[0]
 if not re.search(r'=\s*fun a0 -> '+re.escape(target)+r'\s*$',definition):raise ValueError('early target changed: '+name)
 body=' '.join(root.split('    let body =',1)[1].split())
 uses=re.findall(r'Soma_effect.call_callback \(\(Obj.magic '+re.escape(name)+r'\), \(Obj.magic \(\)\)\)\), \(fun (\w+) ->',body)
 if len(uses)!=1:raise ValueError('expected borrowed early preparation: '+name)
 match=re.search(r'Soma_effect.return \(image, \(signal, \(trace, \(\(Obj.magic (\w+)\), \(\(Obj.magic (\w+)\), \(\(Obj.magic (\w+)\), \(Obj.magic (\w+)\)\)\)\)\)\)\)',body)
 if match is None:raise ValueError('early return tuple changed')
 index={'clocks':1,'make_object':2,'owned':3,'initial':4}[name]
 if match[index]!=uses[0]:raise ValueError('borrowed early export changed: '+name)
 return target
