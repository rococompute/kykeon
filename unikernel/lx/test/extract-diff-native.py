from pathlib import Path
import sys
Path(sys.argv[2]).write_text("module Cmd=Textutil_diff_native_probe.Cmd\n"+Path(sys.argv[1]).read_text())
