(* Original tuple handles are retained for physical prefix-ambiguity checks. *)
module P=Cmd_getopt
let run ?(stop_at_operand=false) ?numeric spec args =
 let entries=List.rev(List.rev_map(fun ((names,arg)as original)->{P.names;requirement=arg;identity=original})spec)in
 let rec loop state=match P.step (==) state with
 |P.More next->loop next|P.Parsed(options,operands)->Ok(options,operands)|P.Failed message->Error message in
 loop(P.start entries stop_at_operand numeric args)
