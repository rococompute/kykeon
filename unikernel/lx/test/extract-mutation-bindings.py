#!/usr/bin/env python3
"""Compile the actual production command bridge, with no handwritten copy."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
start=source.index('      | (Command.Builtin_mkdir | Command.Builtin_rm | Command.Builtin_touch) as mutation ->')
start=source.index('          let effects = Shell_mutation_provider.make',start)
end=source.index('\n      | ',start)+1
Path(sys.argv[2]).write_text('open Shell\nmodule Vfs=Shell_mutation_native_probe.Vfs\nlet run io out mutation name args=\n'+source[start:end])
