import markerless_projection
from pathlib import Path
import sys
from early_root_projection import borrowed
source=markerless_projection.read_source(Path(sys.argv[1]))
factory=borrowed(source,'make_object','Kernel_public_object.mkobj')
Path(sys.argv[2]).write_text('include Kernel_objects.Layout\nlet mkobj = '+factory+'\n')
