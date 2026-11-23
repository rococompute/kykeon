from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text().replace("module D=Textutil_diff_adapter","module D=Textutil_diff_native_probe.D")
Path(sys.argv[2]).write_text("module Cmd=Textutil_diff_native_probe.Cmd\nmodule Array=Textutil_diff_native_probe.Array\nmodule List=Textutil_diff_native_probe.List\n"+source)
