(* Live primitive effects; mapped completions retain their original scopes. *)
module P=Pinbox_wait
type ('inbox,'json,'time) operations={
 clock:unit->'time;json:'inbox->'time option->string->string->string->('json,string)result Lwt.t;
 seen:unit->string list Lwt.t;remember:string->unit Lwt.t;out:string->unit Lwt.t;
}
let result=function Ok value->P.Inl value|Error message->P.Inr message
let run_from_with native ops failure action=
 let rec run=function
 |P.Wait_done status->Lwt.return status
 |P.Wait_bad message->raise(failure message)
 |P.Wait_clock next->run(next(ops.clock()))
 |P.Wait_json(inbox,timeout,meth,path,body,next)->Lwt.bind(ops.json inbox timeout meth path body)(fun value->run(next(result value)))
 |P.Wait_json_found(inbox,meth,path,body,next)->
   let mapped=Lwt.apply (fun()->
    let response=ops.json inbox None meth(path())body in
    Lwt.map(fun value->P.found_result(result value))response)() in
   Lwt.bind mapped(fun value->run(next value))
 |P.Wait_json_finished(inbox,meth,path,body,next)->
   let response=ops.json inbox None meth path body in
   let mapped=Lwt.map(fun value->P.finished_result native(result value))response in
   Lwt.bind mapped(fun value->run(next value))
 |P.Wait_seen next->Lwt.bind(ops.seen())(fun value->run(next value))
 |P.Wait_remember(id,next)->Lwt.bind(ops.remember id)(fun()->run(next()))
 |P.Wait_out(text,status)->Lwt.map(fun()->status)(ops.out text)
 |P.Wait_out_bind(text,next)->Lwt.bind(ops.out text)(fun()->run(next()))
 |action->run(P.step native action)
 in run action
let run_with native ops failure inbox args=run_from_with native ops failure(P.start native inbox args)
