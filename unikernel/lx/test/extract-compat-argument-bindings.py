#!/usr/bin/env python3
from pathlib import Path
import re,sys
s=Path(sys.argv[1]).read_text()
keys=['Builtin_egrep','Builtin_fgrep','Builtin_ugrep','Builtin_bfs','Builtin_md5sum']
arms=[]
for key in keys:
 m=re.search(r'^      \| Command\.'+key+r' ->',s,re.M)
 end=re.search(r'^      \| ',s[m.end():],re.M)
 body=s[m.start():m.end()+end.start()]
 # Comments introducing unrelated branches are not part of the branch.
 body=body.split('      (* Claude Code')[0]
 arms.append(body)
Path(sys.argv[2]).write_text('open Lwt.Infix\nopen Ocaml_shell_compat_arguments_reference\nlet run kind name args ctx=let argv=name::args in match kind with\n'+''.join(arms)+' |_->raise(Harness_failure"noncompat production fixture")\n')
