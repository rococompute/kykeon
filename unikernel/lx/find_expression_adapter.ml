(* Primary parsing is the opaque effect boundary; grammar and evaluation are checked. *)
module P=Find_expression
let parse_with primary stream =
 let rec loop state=match P.step state with
 |P.More next->loop next
 |P.Primary(tokens,next)->stream:=tokens;let value=primary()in loop(next value !stream)
 |P.Parsed(value,tokens)->stream:=tokens;Ok value
 |P.Bad(message,tokens)->stream:=tokens;Error message
 in loop(P.start !stream)
let evaluate tree entry=
 P.evaluate {
  P.evaluate_primitive=(fun primitive entry->primitive entry);
  evaluate_bind=Lwt.bind;evaluate_map=(fun promise fn->Lwt.map fn promise);evaluate_return=Lwt.return
 } tree entry
