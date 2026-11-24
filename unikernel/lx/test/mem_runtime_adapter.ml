(* Existing checked allocator bridge, mutable storage and raw native effects. *)
module P=Mem_runtime
type 'r effects={
 user_memory:unit->(int*int)option;hi:unit->int;put_hi:int->unit;free:unit->'r list;put_free:'r list->unit;
 initial:int->int->'r list;round_down:int->int;round_up:int->int;bounds:int->int->unit;
 reserve:int->int->int->int->'r list->('r list*'r list)option;zero:'r->unit;
 allocation:int->int->'r list->int option;free_in:int->int->'r list->'r list*(int*int)list;
 window_message:int->int->int->string;
}
let run e action=
 let rec loop=function
 |P.Done result->result
 |P.User_memory next->loop(next(e.user_memory()))
 |P.Raise message->failwith message
 |P.Window_message(start,stop,low,next)->loop(next(e.window_message start stop low))
 |P.Hi next->loop(next(e.hi()))|P.Put_hi(value,next)->e.put_hi value;loop(next())
 |P.Free next->loop(next(e.free()))|P.Put_free(values,next)->e.put_free values;loop(next())
 |P.Initial(low,high,next)->loop(next(e.initial low high))
 |P.Round_down(address,next)->loop(next(e.round_down address))|P.Round_up(address,next)->loop(next(e.round_up address))
 |P.Bounds(low,high,next)->e.bounds low high;loop(next())
 |P.Reserve(low,high,start,length,values,next)->loop(next(e.reserve low high start length values))
 |P.Zero(range,next)->e.zero range;loop(next())
 |P.Allocation(alignment,length,values,next)->loop(next(e.allocation alignment length values))
 |P.Free_in(start,stop,values,next)->let remaining,taken=e.free_in start stop values in loop(next remaining taken)
 |work->loop(P.step work)
 in loop action
let unit e action=match run e action with P.Unit->()|_->assert false
let boolean e action=match run e action with P.Boolean value->value|_->assert false
let address e action=match run e action with P.Address value->value|_->assert false
let pairs e action=match run e action with P.Pairs values->values|_->assert false
