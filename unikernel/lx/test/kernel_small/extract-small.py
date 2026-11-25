"""Project checked helpers and retain the isolated frozen logger for instrumentation."""
from pathlib import Path
import sys
import re

def extract(source, providers, mapping, mapping_bindings, shared, shared_bindings, frozen_logging):
 def between(a,b):
  start=source.index(a);return source[start:source.index(b,start)].rstrip()
 sleep=between('let sleep_ns n =','\n\n')
 assert "Kernel_shared_maps.shared shared_maps Guest.poke" in source
 for leaf in ("Kernel_small.ranges", "List.map", "Hashtbl.find_opt"):
  assert "fun a0 -> " + leaf in shared_bindings, leaf
 assert re.search(r"\branges_for collect map \((?:Obj\.magic )?find table\d*\)", shared)
 ranges = re.search(r"^let ranges_for .*?(?=\n\n(?:\(\*\* val|let ))", shared, re.M | re.S)
 if ranges is None:
  raise RuntimeError("Missing checked shared range callback")
 ranges = ranges[0] + "\n\nlet shared_ranges = ranges_for Kernel_small.ranges List.map (Hashtbl.find_opt shared_maps)"
 assert "Kernel_mapping_provider.make shared_maps trace" in source
 for leaf in ("Kernel_small.record", "Kernel_small.native_high_log", "Hashtbl.find_opt", "Hashtbl.replace"):
  assert "fun a0 -> " + leaf in mapping_bindings, leaf
 record = re.search(r"^    let record_shared[0-9]* =\n(.*?)\n    in$", mapping, re.M | re.S)
 high = re.search(r"\(fun address stop ->\n\s*Obj\.magic log0 \(Obj\.magic trace trace_cell\) log_high owner address stop\)", mapping)
 if record is None or high is None:
  raise RuntimeError("Missing checked mapping provider boundaries")
 assert "let mapping_high_log = Kernel_image_logging.mapping_high Log.info" in source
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
 sources = (Path(path).read_text() for path in sys.argv[1:8])
 Path(sys.argv[8]).write_text("open Small_fixture\n" + extract(*sources))
