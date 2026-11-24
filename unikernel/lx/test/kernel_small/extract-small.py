"""Extract the exact six production regions; no callback/body normalization."""
from pathlib import Path
import sys

def extract(source):
 def between(a,b):
  start=source.index(a);return source[start:source.index(b,start)].rstrip()
 sleep=between('let sleep_ns n =','\n\n')
 ranges=between('let shared_ranges ino =','\nlet shared_lookup')
 if 'let shared_map_entries' in source:ranges=between('let shared_map_entries','\nlet shared_ranges')+'\n'+ranges
 record=between('    record_shared =',';\n    read_file').split('=',1)[1].strip()
 high=between('    high_log =',';\n    store_break').split('=',1)[1].strip()
 helper=''
 if 'let mapping_high_log' in source:helper=between('let mapping_high_log','\nlet mapping_effects')+'\n'
 unmap=between('  | Dispatch.Sys_munmap ->','\n  | Dispatch.Sys_mremap').split('->',1)[1].strip()
 flock=between('  | Dispatch.Sys_flock ->','\n  | Dispatch.Sys_sync_cache').split('->',1)[1].strip()
 return '\n\n'.join([sleep,ranges,helper+'let record_shared = '+record,'let high_log p = '+high,'let unmap p a =\n'+unmap,'let flock p a = '+flock])+'\n'
if __name__=='__main__':
 source=Path(sys.argv[1]).read_text();Path(sys.argv[2]).write_text('open Small_fixture\n'+extract(source))
