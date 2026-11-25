from pathlib import Path
import sys
from early_root_projection import borrowed
source=Path(sys.argv[1]).read_text()
factory=borrowed(source,'make_object','Kernel_public_object.mkobj')
Path(sys.argv[2]).write_text('include Kernel_objects.Layout\nlet mkobj = '+factory+'\n')
