import markerless_projection
from pathlib import Path
import sys
PROBES='\nlet[@inline never] __frame_plain () =\n let io=make_io ~read:(fun _ _->Lwt.return "") ~write:(fun _ _->Lwt.return_unit) ~cwd:"/" ~env:[] ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in\n let marker=Bytes.make 1000000 \'s\'in let stdin()=ignore(Sys.opaque_identity marker);Lwt.return "one\\ntwo"in\n let peer=Bytes.make 1000000 \'p\'in\n let out={o=(fun _->Lwt.return_unit);e=(fun _->ignore(Sys.opaque_identity peer);Lwt.return_unit)}in\n let arg=Bytes.to_string(Bytes.make 16384 \'w\')in\n Shell_lines_frame_probe.watch[Obj.repr io;Obj.repr out;Obj.repr marker;Obj.repr peer;Obj.repr arg];\n Shell_lines_frame_probe.active:=false;Gc.full_major();\n Shell_lines_frame_probe.alarm:=Some(Gc.create_alarm Shell_lines_frame_probe.sample);\n command io ["yes";arg]~stdin out\n'
source=markerless_projection.read_source(Path(sys.argv[1]))
legacy='module Shell_runtime_adapter=Ocaml_shell_runtime_adapter_reference\n' if 'Shell_runtime_adapter.' in source else ''
Path(sys.argv[2]).write_text(legacy+source+PROBES)
