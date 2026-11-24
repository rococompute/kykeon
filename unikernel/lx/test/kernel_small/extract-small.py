"""Extract the exact six production regions; no callback/body normalization."""
from pathlib import Path
import sys
import re

def extract(source, providers):
 def between(a,b):
  start=source.index(a);return source[start:source.index(b,start)].rstrip()
 sleep=between('let sleep_ns n =','\n\n')
 ranges=between('let shared_ranges ino =','\nlet shared_lookup')
 if 'let shared_map_entries' in source:ranges=between('let shared_map_entries','\nlet shared_ranges')+'\n'+ranges
 record=between('    record_shared =',';\n    read_file').split('=',1)[1].strip()
 high=between('    high_log =',';\n    store_break').split('=',1)[1].strip()
 helper=''
 if 'let mapping_high_log' in source:helper=between('let mapping_high_log','\nlet mapping_effects')+'\n'
 def checked(name):
  match=re.search(r"^let "+name+r" (.*?)(?=\n\n(?:\(\*\* val|let ))",
                  providers, re.MULTILINE | re.DOTALL)
  if match is None:
   raise RuntimeError("Missing checked syscall helper: " + name)
  return match[0]
 bridges="\n\n".join(map(checked, ["flatten_with", "unmap_with", "flock_for"]))
 return "\n\n".join([sleep,ranges,helper+"let record_shared = "+record,
  "let high_log p = "+high,bridges,
  """let flatten =
  flatten_with Kernel_small.native_flatten List.rev_append Hashtbl.fold shared_maps shared_ranges

let unmap p a =
  unmap_with Kernel_small.native_unmap flatten Mapping.munmap mapping_effects Mapping_runtime.perform a p

let flock p a = ret (flock_for Kernel_small.flock get_fd ebadf a p)
"""])+"\n"
if __name__=="__main__":
 source,providers=(Path(path).read_text() for path in sys.argv[1:3])
 Path(sys.argv[3]).write_text("open Small_fixture\n"+extract(source,providers))
