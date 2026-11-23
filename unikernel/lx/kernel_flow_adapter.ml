(* Typed native Lwt operators and record reads; Source owns their order. *)
module P=Kernel_flow
type ('s,'f)close_effects={close_function:'f->unit->unit Lwt.t;close_queue:'s->unit Lwt.t}
module type LWT=sig
 val async:(unit->unit Lwt.t)->unit
 val catch:(unit->'a Lwt.t)->(exn->'a Lwt.t)->'a Lwt.t
 val bind:'a Lwt.t->('a->'b Lwt.t)->'b Lwt.t
 val map:('a->'b)->'a Lwt.t->'b Lwt.t
 val return_unit:unit Lwt.t
end
module Make(L:LWT)=struct
 let rec close_promise effects=function
 |P.Close_catch(body,handler)->L.catch(fun()->close_promise effects body)(fun _->close_promise effects handler)
 |P.Close_function(flow,next)->let callback=effects.close_function flow in close_promise effects(next callback)
 |P.Close_queue(socket,next)->let previous=effects.close_queue socket in close_promise effects(next previous)
 |P.Close_bind(previous,callback)->L.bind previous callback
 |P.Close_return->L.return_unit
 |P.Close_async _->assert false
 let async_close effects socket flow=match P.close_start socket flow with
 |P.Close_async body->L.async(fun()->close_promise effects body)
 |_->assert false
end
include Make(Lwt)
