#!/usr/bin/env python3
"""Extract the actual production branches, or add a hook to the frozen oracle.
The Weak-only copies replace one byte-read primitive on both sides. Normal
behavior/resource comparisons compile the untouched native String boundary.
"""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
if len(sys.argv)>3 and sys.argv[3]=="reference-hook":
 Path(sys.argv[2]).write_text(source.replace("open Lwt.Infix\n","open Lwt.Infix\nmodule String=Shell_utilities_probe.String\n",1))
elif 'BEGIN SOMA GENERATED SHELL COMMAND DISPATCH' in source:
 from command_dispatch_projection import Dispatcher
 hook="module Shell_utilities=Shell_utilities_probe.Native\n" if len(sys.argv)>3 else ""
 prelude,locals_,arms=Dispatcher(source).projected(['echo','printf','pwd','basename','dirname'])
 Path(sys.argv[2]).write_text("open Shell\n"+hook+"let printf_format=Shell_utilities_probe.printf_format\nlet echo_escapes=Shell_utilities_probe.echo_escapes\n"+prelude+"let run io out utility args=\n"+locals_+" let io0=io and out0=out in\n match utility with\n"+arms+" |_->invalid_arg \"utility production command\"\n")
else:
 regions=[]
 for first,last in [("echo","cd"),("basename","realpath")]:
  start=source.index("      | Command.Builtin_"+first+" ->")
  end=source.index("      | Command.Builtin_"+last+" ->",start)
  regions.append(source[start:end])
 hook="module Shell_utilities=Shell_utilities_probe.Native\n" if len(sys.argv)>3 else ""
 Path(sys.argv[2]).write_text("open Shell\n"+hook+"let printf_format=Shell_utilities_probe.printf_format\nlet echo_escapes=Shell_utilities_probe.echo_escapes\nlet run io out utility args=match utility with\n"+"".join(regions)+"      | _->invalid_arg \"utility production command\"\n")
