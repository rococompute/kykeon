"""Project checked helpers and retain the isolated frozen logger for instrumentation.

Small_fixture deliberately uses independent nominal process/node/logger types.
Validate the production root wiring before projecting these helper bodies;
the actual concrete root is compiled and exercised by kernel_image_mapping_root_test.
"""
import sys as _projection_sys
from pathlib import Path as _ProjectionPath
_projection_sys.path.insert(0, str(_ProjectionPath(__file__).resolve().parents[1]))
import markerless_projection
from pathlib import Path
import sys
import re
from descriptor_readiness_projection import validate_shared
from early_root_projection import borrowed

def extract(source, providers, mapping, mapping_bindings, shared, shared_bindings, frozen_logging, root_base=None, root_bindings=None):
 def between(a,b):
  start=source.index(a);return source[start:source.index(b,start)].rstrip()
 if 'let sleep_ns n =' in source:
  sleep=between('let sleep_ns n =','\n\n')
 else:
  assert borrowed(source,"clocks","Kernel_root_base.clocks")=="Kernel_root_base.clocks"
  if root_base is None or root_bindings is None:
   raise RuntimeError("Missing checked clock assembly products")
  clocks=re.search(r"^let clocks =.*?(?=\n\n\(\*\* val)",root_base,re.M|re.S)
  if clocks is None:raise RuntimeError("Missing checked clock assembly")
  normalized=" ".join(clocks[0].split())
  for field,binder in [('sleep_with','schedule'),('duration','convert_duration'),('sleep','delay')]:
   assert re.search(r"Soma_effect.call_callback \(\(Obj.magic "+field+r"\), \(Obj.magic \(\)\)\)\), \(fun "+binder+r" ->",normalized),field
  assert '(Obj.magic schedule convert_duration delay)' in normalized
  def native(name):
   marker='(* native kernel_root_base_primitives.'+name+' *)'
   if root_bindings.count(marker)!=1:raise RuntimeError("Missing checked clock primitive: "+name)
   block=root_bindings.split(marker,1)[1].split('\n\n',1)[0]
   found=re.search(r"=\s*fun a0 -> ([A-Za-z_][A-Za-z0-9_.]*)\s*$",block)
   if found is None:raise RuntimeError("Unexpected checked clock primitive: "+name)
   return found[1]
  sleep='let sleep_ns = '+native('sleep_with')+' '+native('duration')+' '+native('sleep')
 validate_shared(source)
 for leaf in ("Kernel_small.ranges", "List.map", "Hashtbl.find_opt"):
  assert "fun a0 -> " + leaf in shared_bindings, leaf
 assert re.search(r"\branges_for collect map \((?:Obj\.magic )?find table\d*\)", shared)
 ranges = re.search(r"^let ranges_for .*?(?=\n\n(?:\(\*\* val|let ))", shared, re.M | re.S)
 if ranges is None:
  raise RuntimeError("Missing checked shared range callback")
 ranges = ranges[0] + "\n\nlet shared_ranges = ranges_for Kernel_small.ranges List.map (Hashtbl.find_opt shared_maps)"
 if "Kernel_mapping_provider.make shared_maps trace" in source:
  assert "let mapping_high_log = Kernel_image_logging.mapping_high Log.info" in source
 else:
  begin='(* BEGIN SOMA GENERATED KERNEL IMAGE MAPPING ASSEMBLY *)'
  end='(* END SOMA GENERATED KERNEL IMAGE MAPPING ASSEMBLY *)'
  if source.count(begin)!=1 or source.count(end)!=1:
   raise RuntimeError("Missing complete checked image/mapping root")
  root=source.split(begin,1)[1].split(end,1)[0]
  normalized=" ".join(root.split())
  for field,binder,target in [('mapping_entry','mapping_entry0','Kernel_mapping_provider.make'),
                             ('shared','shared0','shared_maps'),('trace','trace0','trace'),
                             ('high_log_entry','high_log_entry0','Kernel_image_logging.mapping_high'),
                             ('high_logger','high_logger0','Log.info')]:
   marker='(* native kernel_image_mapping_root_primitives.'+field+' *)'
   if root.count(marker)!=1:raise RuntimeError("Missing unique checked mapping root primitive: "+field)
   binding=root.split(marker,1)[1].split('\n\n',1)[0]
   assert re.search(r"=\s*fun a0 -> "+re.escape(target)+r"\s*$",binding),field
   assert re.search(r"Soma_effect.call_callback \(\(Obj.magic "+field+r"\), \(Obj.magic \(\)\)\)\), \(fun "+binder+r" ->",normalized),field
  assert 'let log_high = Obj.magic high_log_entry0 high_logger0 in' in normalized
  assert ('let mapping_effects = Obj.magic mapping_entry0 shared0 trace0 is_free0 reserve0 allocate0 '
          'get_fd0 shared_lookup0 add_map0 remove_range0 ensure release_high '
          'remove_value0 log_high memmove0 memset0 sync0 invalid_mapping in') in normalized
 for leaf in ("Kernel_small.record", "Kernel_small.native_high_log", "Hashtbl.find_opt", "Hashtbl.replace"):
  assert "fun a0 -> " + leaf in mapping_bindings, leaf
 record = re.search(r"^    let record_shared[0-9]* =\n(.*?)\n    in$", mapping, re.M | re.S)
 high = re.search(r"\(fun address stop ->\n\s*Obj\.magic log0 \(Obj\.magic trace trace_cell\) log_high owner address stop\)", mapping)
 if record is None or high is None:
  raise RuntimeError("Missing checked mapping provider boundaries")
 helper = frozen_logging[frozen_logging.index("let mapping_high_log p address stop ="):].rstrip()
 record_body = """
let record_shared : Vfs.node -> int -> int -> int -> unit =
  let shared_table = shared_maps in
  let record = Kernel_small.record in
  let inode0 (file : Vfs.node) = file.ino in
  let table_entries = Hashtbl.find_opt and table_store = Hashtbl.replace in
""" + record[1]
 high_body = """
let high_log (owner : proc) : int -> int -> unit =
  let trace_cell = trace in
  let trace cell = !cell in
  let log0 = Kernel_small.native_high_log and log_high = mapping_high_log in
  """ + high[0]
 def checked(name):
  match=re.search(r"^let "+name+r" (.*?)(?=\n\n(?:\(\*\* val|let ))",
                  providers, re.MULTILINE | re.DOTALL)
  if match is None:
   raise RuntimeError("Missing checked syscall helper: " + name)
  return match[0]
 bridges="\n\n".join(map(checked, ["flatten_with", "unmap_with", "flock_for"]))
 return "\n\n".join([sleep,ranges,record_body,helper,high_body,bridges,
  """let flatten =
  flatten_with Kernel_small.native_flatten List.rev_append Hashtbl.fold shared_maps shared_ranges

let unmap p a =
  unmap_with Kernel_small.native_unmap flatten Mapping.munmap mapping_effects Mapping_runtime.perform a p

let flock p a = ret (flock_for Kernel_small.flock get_fd ebadf a p)
"""])+"\n"
if __name__=="__main__":
 sources = (markerless_projection.read_source(Path(path)) for path in sys.argv[1:8])
 Path(sys.argv[8]).write_text("open Small_fixture\n" + extract(*sources, *(markerless_projection.read_source(Path(path)) for path in sys.argv[9:11])))
