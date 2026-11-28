#!/usr/bin/env python3
"""Load the checked argument factory under the instrumented platform bindings."""
import sys as _projection_sys
from pathlib import Path as _ProjectionPath
_projection_sys.path.insert(0, str(_ProjectionPath(__file__).resolve().parents[1]))
import markerless_projection
from pathlib import Path
import re
import sys

outer, factory, output = map(Path, sys.argv[1:])
source = markerless_projection.read_source(outer)
def binding(name, offset=0):
    match = re.search(r'^let ' + re.escape(name) + r'(?=\s|:)', source[offset:], re.M)
    if match is None:
        raise ValueError('missing complete production binding: ' + name)
    return offset + match.start()

start = binding('boot_arguments')
end = binding('words', start)
allow = binding('allow', end)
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
    header + markerless_projection.read_source(factory) + "\nend\n"
    + source[start:end] + "\n" + getters
    + "let () = Boot_arguments_probe.gap ()\n" + source[allow:stop]
    + "\nlet console_witness : unit -> [ `Raw | `Screen | `Quiet ] = console\nend\n"
)
