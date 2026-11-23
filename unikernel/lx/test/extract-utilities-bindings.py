#!/usr/bin/env python3
"""Extract the actual production branches, or add a hook to the frozen oracle.
The Weak-only copies replace one byte-read primitive on both sides. Normal
behavior/resource comparisons compile the untouched native String boundary.
"""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
if len(sys.argv)>3 and sys.argv[3]=="reference-hook":
 Path(sys.argv[2]).write_text(source.replace("open Lwt.Infix\n","open Lwt.Infix\nmodule String=Shell_utilities_probe.String\n",1))
else:
 regions=[]
 for first,last in [("echo","pwd"),("basename","realpath")]:
  start=source.index("      | Command.Builtin_"+first+" ->")
  end=source.index("      | Command.Builtin_"+last+" ->",start)
  regions.append(source[start:end])
 hook="module Shell_utilities_adapter=Shell_utilities_probe.Adapter\n" if len(sys.argv)>3 else ""
 Path(sys.argv[2]).write_text("open Shell\n"+hook+"let printf_format=Shell_utilities_probe.printf_format\nlet echo_escapes=Shell_utilities_probe.echo_escapes\nlet run io out utility args=match utility with\n"+"".join(regions)+"      | _->invalid_arg \"utility production command\"\n")
