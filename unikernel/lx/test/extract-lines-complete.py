from pathlib import Path
import sys
PROBES='\n(* Test-only standalone literal-site witnesses, appended symmetrically. *)\nlet __test_standalone_newline () = "\\n"\n'
Path(sys.argv[2]).write_text('module String=Shell_lines_literal_probe.String\n'+Path(sys.argv[1]).read_text()+PROBES)
