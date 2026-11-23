(* Typed native Lwt operators and record reads; Source owns their order. *)
module P=Kernel_flow
type ('s,'f)close_effects={close_function:'f->unit->unit Lwt.t;close_queue:'s->unit Lwt.t}
type ('s,'f)queue_effects={queue_flow:'s->'f option;queue_current:'s->unit Lwt.t;
 queue_publish:'s->unit Lwt.t->unit;flow_write:'f->string->(unit,string)result Lwt.t;no_flow:unit->unit}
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
 let result_tag=function Ok _->P.Write_ok|Error _->P.Write_error
 let complete=function P.Write_complete(callback,success)->callback success
 let write_finished callback result=complete(P.write_finished callback(result_tag result))
 let rec write_perform effects=function
 |P.Write_prepare(callback,next)->let mapper=write_finished callback in write_perform effects(next mapper)
 |P.Write_call(flow,data,next)->write_call effects flow data next
 |P.Write_map(promise,mapper)->L.map mapper promise
 and write_call effects flow data next=
  let promise=effects.flow_write flow data in write_perform effects(next promise)
 let rec queue_perform effects=function
 |P.Queue_flow(socket,next)->let flow=effects.queue_flow socket in queue_perform effects(next flow)
 |P.Queue_prepare(body,next)->let callback()=write_perform effects body in queue_perform effects(next callback)
 |P.Queue_current(socket,next)->let previous=effects.queue_current socket in queue_perform effects(next previous)
 |P.Queue_bind(previous,callback,next)->queue_bind effects previous callback next
 |P.Queue_publish(socket,promise,next)->effects.queue_publish socket promise;queue_perform effects next
 |P.Queue_missing->effects.no_flow()
 |P.Queue_done->()
 and queue_bind effects previous callback next=
  let promise=L.bind previous callback in queue_perform effects(next promise)
 let queue_write effects socket data callback=queue_perform effects(P.queue_start socket data callback)

end
include Make(Lwt)
