#!/usr/bin/env python3
"""Load the checked argument factory under the instrumented platform bindings."""
from pathlib import Path
import sys

outer, factory, output = map(Path, sys.argv[1:])
source = outer.read_text()
start = source.index("let boot_arguments =")
end = source.index("\nlet words =", start)
allow = source.index("\nlet allow =", end)
stop = source.index("\nmodule Net_of", allow)
bindings = (
    "cmd envs cwd rows cols keys console nameserver broker trace dumps timeout "
    "stdin_null workspace_backend workspace_token jj_init workspace_root"
).split()
getters = "".join(f"let {name} = argument_getters.getter_{name}\n" for name in bindings)
header = """module Lx = Boot_arguments_probe.Lx
module Cmdliner = struct
  include Cmdliner
  module Arg = Boot_arguments_probe.Arg
end
module Make(Mirage_runtime : Boot_arguments_probe.Runtime) = struct
module Boot_outer_arguments = struct
"""
output.write_text(
    header + factory.read_text() + "\nend\n"
    + source[start:end] + "\n" + getters
    + "let () = Boot_arguments_probe.gap ()\n" + source[allow:stop]
    + "\nlet console_witness : unit -> [ `Raw | `Screen | `Quiet ] = console\nend\n"
)
