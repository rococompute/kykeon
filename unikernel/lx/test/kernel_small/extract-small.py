"""Extract the exact six production regions; no callback/body normalization."""
from pathlib import Path
import sys
import re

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
 unmap=re.search(r'^    map_shared_unmap = (.*?);\n    map_mremap', source, re.MULTILINE | re.DOTALL)
 flock=re.search(r'^    flock = (.*?);$', source, re.MULTILINE)
 if unmap is None or flock is None:
  raise RuntimeError("Missing generated kernel-small providers")
 return '\n\n'.join([sleep,ranges,helper+'let record_shared = '+record,'let high_log p = '+high,
  'let unmap p a = '+unmap[1]+' a p', 'let flock p a = ret ('+flock[1]+' a p)'])+'\n'
if __name__=='__main__':
 source=Path(sys.argv[1]).read_text()
 Path(sys.argv[2]).write_text('open Small_fixture\n'+extract(source))
