#!/usr/bin/env python3
"""Extract the actual boot declarations, including the original late allow site."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
start=source.index("(* Source selects each next schema")
end=source.index("(* split a command line",start)
allow=source.index("let allow =",end)
stop=source.index("module Net_of",allow)
body=source[start:end]+"let ()=Boot_arguments_probe.gap()\n"+source[allow:stop]
header="open Cmdliner\nmodule Arg=Boot_arguments_probe.Arg\nmodule Lx=Boot_arguments_probe.Lx\nmodule Make(Mirage_runtime:Boot_arguments_probe.Runtime)=struct\n"
Path(sys.argv[2]).write_text(header+body+"let console_witness:unit->[ `Raw|`Screen|`Quiet]=console\nend\n")
