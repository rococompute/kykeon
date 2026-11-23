(* Context construction keeps the canonical opaque Cmd.ctx and public output
   record. The nested runner captures io/output, never the outer stdin. *)
module P=Shell_command_envelope
type('i,'n)names={contains:string->bool;cwd:'i->string;lookup:string->string->'n option;builtin:'n->string option;basename:string->string}
let rec execute native=function
 |P.Name_done result->result
 |P.Name_contains(name,next)->let value=native.contains name in execute native(next value)
 |P.Name_cwd(io,next)->let value=native.cwd io in execute native(next value)
 |P.Name_lookup(cwd,name,next)->let value=native.lookup cwd name in execute native(next value)
 |P.Name_builtin(node,next)->let value=native.builtin node in execute native(next value)
 |P.Name_basename(name,next)->let value=native.basename name in execute native(next value)
let enter native io argv=execute native(P.enter io argv)
let context native call io stdin output=
 let binding=io,output in
 let run argv ~stdin ~out=P.delegate native call binding argv stdin out in
 P.context native io output stdin run
