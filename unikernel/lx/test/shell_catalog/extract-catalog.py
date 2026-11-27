#!/usr/bin/env python3
"""Freeze/reload whole raw Shell units without changing any policy expression."""
import sys as _projection_sys
from pathlib import Path as _ProjectionPath
_projection_sys.path.insert(0, str(_ProjectionPath(__file__).resolve().parents[1]))
import markerless_projection
from pathlib import Path
import sys

FOOTER = '''
(* Test observation boundary; raw Shell above is unchanged. *)
let catalog_execute argv script =
  let stdout=Buffer.create 128 and stderr=Buffer.create 128 and actions=ref [] in
  let io=make_io ~read:(fun _ _->Lwt.return "") ~write:(fun _ _->Lwt.return_unit)
    ~cwd:"/" ~env:["PATH","/bin:/usr/bin"]
    ~action:(fun ~cwd:_ args ~stdin:_ ->actions:=args::!actions;Lwt.return_some(19,"external\\n",""))()in
  let output={o=(fun text->Buffer.add_string stdout text;Lwt.return_unit);e=(fun text->Buffer.add_string stderr text;Lwt.return_unit)}in
  let classify=function Exit_shell n->"exit",n|error->Printexc.to_string error,0 in
  let outcome=try
    let promise=match script with None->command io argv ~stdin:(fun()->Lwt.return "") output
      |Some text->run_script io text ~stdin:(fun()->Lwt.return "") output in
    match Lwt.state promise with Lwt.Return n->"return",n|Lwt.Sleep->"pending",0|Lwt.Fail error->let tag,n=classify error in "failed:"^tag,n
    with error->let tag,n=classify error in "thrown:"^tag,n in
  outcome,Buffer.contents stdout,Buffer.contents stderr,List.rev !actions
'''
if __name__=='__main__':
 original='module Shell_runtime_adapter=Ocaml_shell_runtime_adapter_reference\n'+markerless_projection.read_source(Path(sys.argv[1]));current=markerless_projection.read_source(Path(sys.argv[2]))
 for text,prefix in [(original,'catalog_original'),(current,'catalog_current')]:
  Path(prefix+'_shell.ml').write_text(text+FOOTER)
  Path(prefix+'_reload.ml').write_text('module Make()=struct\n'+text+'\nend\n')
