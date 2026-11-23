(* Raw scalar primitive and callbacks only; Source owns traversal/translation. *)
module P=Guest_memory
type operations={strlen:int->int->int}
let run_with native ops action=
 let rec loop=function
 |P.Done result->result
 |P.Apply(callback,physical,offset,count,next)->callback physical offset count;loop(next())
 |P.Raw_strlen(address,maximum,next)->loop(next(ops.strlen address maximum))
 |phase->loop(P.step native phase)
 in loop action
let pieces native ops address length callback=match run_with native ops(P.pieces native address length callback(fun()->P.Done P.Memory_unit))with P.Memory_unit->()|_->assert false
let strlen native ops address maximum=match run_with native ops(P.strlen native address maximum(fun value->P.Done(P.Memory_word value)))with P.Memory_word value->value|_->assert false
