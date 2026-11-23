(* Native Lwt operators, field/storage and hook invocation. Runtime branches
   and ordered plans are generated from shell_runtime.soma. *)
module P=Shell_runtime
let prompt_timeout=200_000_000L
let rec prompt sleep=function
 |P.Input_call(input,next)->invoke_input sleep input next
 |P.Input_state(promise,next)->prompt sleep(next(match Lwt.state promise with Lwt.Sleep->false|_->true))
 |P.Input_return promise->promise
 |P.Input_sleep(duration,next)->
   (* Preserve the original literal's boxed identity at the int64 ABI. *)
   let timer=if duration=200000000 then sleep(Sys.opaque_identity prompt_timeout)else sleep(Int64.of_int duration)in
   prompt sleep(next timer)
 |P.Input_empty(timer,next)->let promise=Lwt.map(fun()->"")timer in prompt sleep(next promise)
 |P.Input_pick promises->Lwt.pick promises
and invoke_input sleep input next=let promise=input()in prompt sleep(next promise)
let prompt_input sleep input()=prompt sleep(P.prompt_start input)
type ('d,'q,'i,'h,'k,'w)external_effects={
 piped:'d->bool;wrap:'i->'i;spawn:'d->'h option;error:'q->'w;output:'q->'w;
 environment:'d->(string*string)list;cwd:'d->string;
 invoke_spawn:'h->string->(string*string)list->string list->'i option->'w->'w->int option Lwt.t;
 action:'d->'k;invoke_action:'k->string->string list->'i->(int*string*string)option Lwt.t;
 write:'w->string->unit Lwt.t;head:string list->string;
}
let finished=function P.External_done status->status|_->assert false
let rec execute_external effects=function
 |P.External_done status->Lwt.return status
 |P.External_piped(io,next)->let value=effects.piped io in execute_external effects(next value)
 |P.External_wrap(input,next)->let value=effects.wrap input in execute_external effects(next value)
 |P.External_spawn(io,next)->let value=effects.spawn io in execute_external effects(next value)
 |P.External_error(output,next)->let value=effects.error output in execute_external effects(next value)
 |P.External_output(output,next)->let value=effects.output output in execute_external effects(next value)
 |P.External_environment(io,next)->let value=effects.environment io in execute_external effects(next value)
 |P.External_cwd(io,next)->let value=effects.cwd io in execute_external effects(next value)
 |P.External_action(io,next)->let value=effects.action io in execute_external effects(next value)
 |P.External_head(args,next)->let value=effects.head args in execute_external effects(next value)
 |P.External_invoke_spawn(hook,cwd,env,args,input,out,err,next)->spawn effects hook cwd env args input out err next
 |P.External_no_spawn next->Lwt.bind Lwt.return_none(fun result->execute_external effects(next result))
 |P.External_invoke_action(hook,cwd,args,input,next)->action effects hook cwd args input next
 |P.External_stdout(writer,text,next)->stdout effects writer text next
 |P.External_stderr(writer,text,next)->stderr effects.write writer text next
and spawn effects hook cwd env args input out err next=
 let promise=effects.invoke_spawn hook cwd env args input out err in
 Lwt.bind promise(fun result->execute_external effects(next result))
and action effects hook cwd args input next=
 let promise=effects.invoke_action hook cwd args input in
 Lwt.bind promise(fun result->execute_external effects(next(match result with None->P.Action_missing|Some(status,text,error)->P.Action_answer(status,text,error))))
and stdout effects writer text next=
 let promise=effects.write writer text in Lwt.bind promise(fun()->execute_external effects(next()))
and stderr write writer text next=
 let promise=write writer text in Lwt.map(fun()->finished(next()))promise
let external_with effects io output args input=execute_external effects(P.external_start io output args input)
