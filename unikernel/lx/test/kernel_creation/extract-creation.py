#!/usr/bin/env python3
"""Test the actual production bindings and the exact public storage layout."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
mode=sys.argv[2]
if mode=="types":
 start=source.index("type proc = {")
 end=source.index("let process_owned",start)
 result=Path(sys.argv[3]).read_text()+"\n"+source[start:end]+"\n"+Path(sys.argv[4]).read_text()
 target=sys.argv[5]
else:
 start=source.index("module Creation=Kernel_creation")
 end=source.index("(* ---------------- exec ---------------- *)",start)
 result="open Creation_fixture\n"+source[start:end]
 target=sys.argv[3]
Path(target).write_text(result)
