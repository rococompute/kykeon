#!/usr/bin/env python3
"""Compile the actual production command bridge, with no handwritten copy."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
if 'BEGIN SOMA GENERATED SHELL COMMAND DISPATCH' in source:
 from command_dispatch_projection import Dispatcher
 prelude,locals_,arms=Dispatcher(source).projected(['mkdir','rm','touch'])
 Path(sys.argv[2]).write_text('open Shell\nmodule Vfs=Shell_mutation_native_probe.Vfs\n'+prelude+'let run io out mutation name args=\n'+locals_+' let io0=io and out0=out and selected=mutation in\n match mutation with\n'+arms+' |_->invalid_arg "mutation category"\n')
 raise SystemExit(0)
start=source.index('      | (Command.Builtin_mkdir | Command.Builtin_rm | Command.Builtin_touch) as mutation ->')
start=source.index('          let effects = Shell_mutation_provider.make',start)
end=source.index('\n      | ',start)+1
Path(sys.argv[2]).write_text('open Shell\nmodule Vfs=Shell_mutation_native_probe.Vfs\nlet run io out mutation name args=\n'+source[start:end])
