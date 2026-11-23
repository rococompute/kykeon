(* Native Lwt operators, field/storage and hook invocation. Runtime branches
   and ordered plans are generated from shell_runtime.soma. *)
module P=Shell_runtime
let prompt_timeout=200_000_000L
let rec prompt sleep map_empty=function
 |P.Input_call(input,next)->invoke_input sleep map_empty input next
 |P.Input_state(promise,next)->prompt sleep map_empty(next(match Lwt.state promise with Lwt.Sleep->false|_->true))
 |P.Input_return promise->promise
 |P.Input_sleep(duration,next)->
   (* Preserve the original literal's boxed identity at the int64 ABI. *)
   let timer=if duration=200000000 then sleep(Sys.opaque_identity prompt_timeout)else sleep(Int64.of_int duration)in
   prompt sleep map_empty(next timer)
 |P.Input_empty(timer,next)->let promise=map_empty timer in prompt sleep map_empty(next promise)
 |P.Input_pick promises->Lwt.pick promises
and invoke_input sleep map_empty input next=let promise=input()in prompt sleep map_empty(next promise)
let prompt_input sleep map_empty input()=prompt sleep map_empty(P.prompt_start input)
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

let script_exit classify body=Lwt.catch body(fun error->match P.exit_handle(classify error)with
 |P.Exit_status status->Lwt.return status|P.Exit_rethrow error->Lwt.fail error)
type ('d,'s,'c)scope_effects={scope_state:'d->'s;scope_channels:'d->'c;scope_piped:'d->bool;
 scope_combine:'s->'s->'s;scope_put_state:'d->'s->unit;scope_put_channels:'d->'c->unit;scope_put_piped:'d->bool->unit}
let rec restore effects=function
 |P.Restore_done->()
 |P.Restore_current(io,next)->let value=effects.scope_state io in restore effects(next value)
 |P.Restore_combine(saved,current,next)->let value=effects.scope_combine saved current in restore effects(next value)
 |P.Restore_state(io,value,next)->effects.scope_put_state io value;restore effects next
 |P.Restore_channels(io,value,next)->effects.scope_put_channels io value;restore effects next
 |P.Restore_piped(io,value,next)->effects.scope_put_piped io value;restore effects next
let finalize_scope effects protect body cleanup=
 Lwt.finalize(fun()->protect body)(fun()->restore effects cleanup;Lwt.return_unit)
let rec snapshot effects protect body=function
 |P.Scope_state(io,next)->let value=effects.scope_state io in snapshot effects protect body(next value)
 |P.Scope_channels(io,next)->let value=effects.scope_channels io in snapshot effects protect body(next value)
 |P.Scope_piped(io,next)->let value=effects.scope_piped io in snapshot effects protect body(next value)
 |P.Scope_finally(io,saved,channels,piped)->finalize_scope effects protect body(P.scope_restore io saved channels piped)
let subshell_with effects protect io body=snapshot effects protect body(P.scope_start io)
type ('d,'s,'b,'q)top_effects={top_env:'d->(string*string)list;top_remove:string->(string*string)list->(string*string)list;
 top_cwd:'d->string;top_state:'d->'s;top_with_env:'s->(string*string)list->'s;top_put:'d->'s->unit;
 top_buffer:int->'b;top_append:'b->string->unit;top_contents:'b->string;
 top_read:'d->int->int->string Lwt.t;top_write:'d->int->string->unit Lwt.t;
 top_output:'d->'q;top_stringify:exn->string}
let rec prepare effects=function
 |P.Top_scoped->()
 |P.Top_environment(io,next)->let value=effects.top_env io in prepare effects(next value)
 |P.Top_remove(name,env,next)->let value=effects.top_remove name env in prepare effects(next value)
 |P.Top_cwd(io,next)->let value=effects.top_cwd io in prepare effects(next value)
 |P.Top_state(io,next)->let value=effects.top_state io in prepare effects(next value)
 |P.Top_with_env(state,env,next)->let value=effects.top_with_env state env in prepare effects(next value)
 |P.Top_publish(io,state,next)->effects.top_put io state;prepare effects next
let rec slurp effects=function
 |P.Slurp_buffer(size,next)->let buffer=effects.top_buffer size in slurp effects(next buffer)
 |P.Slurp_read(io,descriptor,count,buffer)->read_slurp effects io descriptor count buffer
 |P.Slurp_append(buffer,text,next)->effects.top_append buffer text;slurp effects next
 |P.Slurp_contents(buffer,next)->let text=effects.top_contents buffer in slurp effects(next text)
 |P.Slurp_result text->Lwt.return text
and read_slurp effects io descriptor count buffer=
 let promise=effects.top_read io descriptor count in Lwt.bind promise(fun text->slurp effects(P.slurp_step io buffer text))
let error_write write io descriptor text status=
 let promise=write io descriptor text in Lwt.map(fun()->status)promise
let rec report effects=function
 |P.Top_stringify(error,next)->let text=effects.top_stringify error in report effects(next text)
 |P.Top_error_write(io,descriptor,text,status)->error_write effects.top_write io descriptor text status
let run_with effects protect command io pwd remove_name argv=
 prepare effects(P.top_start io pwd remove_name);
 let stdin()=slurp effects(P.slurp_start io)in
 Lwt.catch(fun()->protect(fun()->let output=effects.top_output io in command io argv stdin output))
  (fun error->report effects(P.top_failed io error))
