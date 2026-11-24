module O=Ocaml_shell_runtime_reference
module A=Shell_runtime
module P=Shell_runtime
module State=Shell.State
exception Harness_failure of string
exception Fault
let token=Fault
let key=Lwt.new_key()
let events=ref[]
let serial=ref 0
let fault=ref None
let wakes:(unit->unit)list ref=ref[]
let checked=ref 0
let emit name args=events:=(name,args,Lwt.get key):: !events;let at= !serial in incr serial;if !fault=Some at then raise token
let show error=match error with Harness_failure _->raise error|_->Printexc.to_string error,error==token
let state promise=match Lwt.state promise with Lwt.Return value->`Return value|Lwt.Fail error->`Fail(show error)|Lwt.Sleep->`Sleep
type mode=Value|Throw|Reject|Later|Later_reject|Pending
let modes:(string*mode)list ref=ref[]
let invoke name args value=
 emit name args;match Option.value ~default:Value(List.assoc_opt name !modes)with
 |Value->Lwt.return(value())|Throw->raise token|Reject->Lwt.fail token
 |Later|Later_reject|Pending as mode->let promise,resolver=Lwt.task()in
  Lwt.on_cancel promise(fun()->emit("cancel "^name)[]);
  if mode<>Pending then wakes:= !wakes@[fun()->if Lwt.is_sleeping promise then
   let answer=try emit("complete "^name)[];if mode=Later_reject then Error token else Ok(value())with error->Error error in
   match answer with Ok answer->Lwt.wakeup resolver answer|Error error->Lwt.wakeup_exn resolver error];promise
let control kind status=match kind with 0->Shell.Exit_shell status|1->Shell.Return status|2->Shell.Break status|3->Shell.Continue status|_->token
let make_io ?spawn ~read ~write ()=Shell.make_io ?spawn ~read ~write ~cwd:"/saved"~env:["saved","yes"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()
let observe ?at ?(configured=[]) original task=
 events:=[];serial:=0;fault:=at;modes:=configured;wakes:=[];
 let old_async= !Lwt.async_exception_hook and async=ref[]in Lwt.async_exception_hook:=(fun error->async:=show error:: !async);
 let input=ref["one";"two";""]in
 let read fd count=invoke "read"[string_of_int fd;string_of_int count](fun()->match !input with []->""|text::tail->input:=tail;text)in
 let write fd text=invoke "write"[string_of_int fd;text](fun()->())in
 let spawn ~cwd:_ ~env:_ _ ~stdin:_ ~out:_ ~err:_=invoke "spawn"[](fun()->raise token)in
 let io=make_io ~spawn ~read ~write()in
 let channel:Shell.channel={input=(fun _->Lwt.return "saved");output=(fun _->Lwt.return_unit)}in
 let channels=[9,channel]in io.channels<-channels;io.piped<-true;
 let saved=io.state in
 let body()=
  io.state<-State.with_env io.state["body","yes"];io.state<-State.with_cwd io.state "/body";
  io.state<-State.with_status io.state 37;io.channels<-[];io.piped<-false;
  let promise=invoke "body"[](fun()->match task with `Exit(kind,status)|`Scope(kind,status) when kind>=0->raise(control kind status)|_->11)in
  Lwt.on_cancel promise(fun()->emit "body cancelled state"[];io.state<-State.with_status io.state 73;io.channels<-[];io.piped<-false);promise in
 let invoke()=match task with
 |`Exit _->if original then O.script_exit body else Shell.script_exit body
 |`Scope _->if original then O.subshell io body else Shell.subshell io body
 |`Run argv->if original then O.run io argv else Shell.run io argv in
 let call=Lwt.with_value key(Some 41)(fun()->try `Promise(invoke())with error->`Throw(show error))in
 let snapshot()=(match call with `Promise promise->`Promise(state promise)|`Throw error->`Throw error),List.rev !events,
  io.state,io.channels==channels,io.piped,io.state==saved,io.state.State.state_env==saved.State.state_env in
 let observed=ref[snapshot()]in
 Lwt.with_value key(Some 99)(fun()->let rec wake()=match !wakes with []->()|next::rest->wakes:=rest;
  (try next()with error->async:=show error:: !async);observed:=snapshot():: !observed;wake()in wake());
 Lwt.with_value key(Some 73)(fun()->match call with `Promise promise when Lwt.is_sleeping promise->Lwt.cancel promise|_->());
 observed:=snapshot():: !observed;Lwt.async_exception_hook:=old_async;List.rev !observed,List.rev !async
let compare ?at ?configured task=
 let old=observe ?at ?configured true task and current=observe ?at ?configured false task in
 incr checked;if old<>current then begin Printf.eprintf "scope/run mismatch%d fault%s\n" !checked(match at with None->"none"|Some n->string_of_int n);failwith "runtime scope/run differs"end;
 let observations,_=old in let _,events,_,_,_,_,_=List.hd(List.rev observations)in List.length events
let inspect ?configured task=let count=compare ?configured task in for at=0 to count do ignore(compare ~at ?configured task)done
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let[@inline never] prepare_scope_lifetime original=
 let promise,_=Lwt.task()in
 let io=make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)()in
 let marker=Bytes.create 2048 in let body()=ignore(Sys.opaque_identity marker);promise in
 let wi=weak io and wb=weak body in
 let result=if original then O.subshell io body else Shell.subshell io body in wi,wb,result
let[@inline never] prepare_run_lifetime original stage=
 let parked,_=Lwt.task()in let argv=[Bytes.to_string(Bytes.of_string"external");Bytes.to_string(Bytes.make 2048 'x')]in
 let spawn ~cwd:_ ~env:_ _ ~stdin:_ ~out:_ ~err:_=if stage=0 then Lwt.map(fun()->Some 0)parked else Lwt.fail token in
 let write _ _=parked in
 let io=make_io ~spawn ~read:(fun _ _->Lwt.return "")~write()in
 let wi=weak io and wa=weak argv in let result=if original then O.run io argv else Shell.run io argv in wi,wa,result
let lifetime_check()=
 let oi,ob,op=prepare_scope_lifetime true and ni,nb,np=prepare_scope_lifetime false in
 Gc.full_major();Gc.full_major();
 if(oi(),ob())<>(true,false)||(ni(),nb())<>(true,false)then failwith "scope snapshot/body lifetime differs or lost sensitivity";
 Lwt.cancel op;Lwt.cancel np;Gc.full_major();Gc.full_major();if oi()||ob()||ni()||nb()then failwith "scope retains state after finalizer";
 ignore(Sys.opaque_identity op);ignore(Sys.opaque_identity np);
 List.iter(fun stage->let oi,oa,op=prepare_run_lifetime true stage and ni,na,np=prepare_run_lifetime false stage in
 Gc.full_major();Gc.full_major();let expected=stage=0,stage=0 in
 if(oi(),oa())<>expected then failwith "original run lifetime probe lost sensitivity";
 if(ni(),na())<>expected then begin Printf.eprintf"run lifetime%d old%b,%b new%b,%b\n"stage(oi())(oa())(ni())(na());failwith "run retains consumed command/report state"end;
 Lwt.cancel op;Lwt.cancel np;Gc.full_major();Gc.full_major();if oi()||oa()||ni()||na()then failwith "run retains state after cancel";
 ignore(Sys.opaque_identity op);ignore(Sys.opaque_identity np)
 )[0;1];Printf.printf "PASS: actual public subshell/top-run body, IO and argv Weak lifetimes match original at pending/cancel stages.\n%!"
let canonical_pwd()=
 let run original=
 let io=make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)()in
 let first=("a",Bytes.to_string(Bytes.of_string "borrowed"))and tail=["tail","same"]in
 let env=first::("PWD","old")::tail in io.state<-State.with_env io.state env;
 ignore(Lwt_main.run(if original then O.run io["true"]else Shell.run io["true"]));
 let current=io.state.State.state_env in
 if List.nth current 1!=first||List.tl(List.tl current)!=tail then failwith "PWD removal lost retained pair/suffix identity";
 let name=fst(List.hd current)in let saved=Bytes.to_string(Bytes.of_string name)in
 Fun.protect ~finally:(fun()->Bytes.blit_string saved 0(Bytes.unsafe_of_string name)0(String.length saved))
 (fun()->Bytes.set(Bytes.unsafe_of_string name)0 'Q';
  io.state<-State.with_env io.state["PWD","kept";name,"removed"];
  ignore(Lwt_main.run(if original then O.run io["true"]else Shell.run io["true"]));
  io.state.State.state_env, fst(List.hd io.state.State.state_env)==name)
 in if run true<>run false then failwith "canonical PWD key alias changed";
 Printf.printf "PASS: actual public PWD publication retains pair/suffix and canonical mutable-literal aliases.\n%!"
module F=Ocaml_shell_runtime_adapter_reference
let frozen_scope (e:(_,_,_)A.ScopeBindings.effects)={
 F.scope_state=e.scope_state;
 scope_channels=e.scope_channels;
 scope_piped=e.scope_piped;
 scope_combine=e.scope_combine;
 scope_put_state=e.scope_put_state;
 scope_put_channels=e.scope_put_channels;
 scope_put_piped=e.scope_put_piped;
}
let frozen_top (e:(_,_,_,_)A.TopBindings.effects)={
 F.top_env=e.top_env;
 top_remove=e.top_remove;
 top_cwd=e.top_cwd;
 top_state=e.top_state;
 top_with_env=e.top_with_env;
 top_put=e.top_put;
 top_buffer=e.top_buffer;
 top_append=e.top_append;
 top_contents=e.top_contents;
 top_read=e.top_read;
 top_write=e.top_write;
 top_output=e.top_output;
 top_stringify=e.top_stringify;
}
let primitive_case ?at ?(mutate=false) original prepare_only=
 events:=[];serial:=0;fault:=at;modes:=[];wakes:=[];
 let io=make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)()in
 let channel:Shell.channel={input=(fun _->Lwt.return "");output=(fun _->Lwt.return_unit)}in
 let channels=[7,channel]in io.channels<-channels;
 let source=Shell.runtime_scope_native in
 let scope={source with A.ScopeBindings.scope_state=(fun io->emit "get-state"[];source.scope_state io);
  scope_channels=(fun io->emit "get-channels"[];if mutate then io.Shell.piped<-true;source.scope_channels io);
  scope_piped=(fun io->emit "get-piped"[];source.scope_piped io);
  scope_combine=(fun saved current->emit "combine"[];source.scope_combine saved current);
  scope_put_state=(fun io value->emit "put-state"[];source.scope_put_state io value;emit "state-written"[]);
  scope_put_channels=(fun io value->emit "put-channels"[];source.scope_put_channels io value;emit "channels-written"[]);
  scope_put_piped=(fun io value->emit "put-piped"[];source.scope_put_piped io value;emit "piped-written"[])}in
 let native=Shell.runtime_top_native in
 let top={native with A.TopBindings.top_env=(fun io->emit "get-env"[];native.top_env io);
  top_remove=(fun name env->emit "remove"[];if mutate then begin io.state<-State.with_cwd io.state "/after-remove";io.state<-State.with_status io.state 71 end;List.remove_assoc name env);
  top_cwd=(fun io->emit "get-cwd"[];native.top_cwd io);
  top_state=(fun io->emit "get-state"[];native.top_state io);
  top_with_env=(fun saved env->emit "with-env"[];native.top_with_env saved env);
  top_put=(fun io value->emit "put-state"[];native.top_put io value;emit "state-written"[])}in
 let body()=emit "body"[];io.state<-State.with_cwd io.state "/body";io.state<-State.with_status io.state 17;io.channels<-[];io.piped<-false;Lwt.return 7 in
 let call=try `Promise(if prepare_only then begin
  (if original then O.prepare_with (frozen_top top) io "PWD"else A.prepare top(P.top_start io "PWD" "PWD"));Lwt.return 0 end
  else if original then O.subshell_with (frozen_scope scope) O.script_exit io body else A.subshell_with scope Shell.script_exit io body)
 with error->`Throw(show error)in
 let result=(match call with `Promise promise->`Promise(state promise)|`Throw error->`Throw error),
  List.rev !events,io.state,io.channels==channels,io.piped in result,List.length !events
let primitive_contracts()=
 List.iter(fun prepare_only->List.iter(fun mutate->let _,amount=primitive_case ~mutate true prepare_only in
  for at= -1 to amount do
   let run original=primitive_case ?at:(if at<0 then None else Some at)~mutate original prepare_only in
   incr checked;if run true<>run false then begin
    Printf.eprintf "runtime primitive ordering/fault mismatch prepare%b mutate%b at%d\n"prepare_only mutate at;failwith "runtime storage/checked-policy primitive prefix differs"end
  done
 )[false;true])[false;true];
 Printf.printf "PASS: snapshot/finalizer and outside-catch PWD publication complete primitive fault prefixes match original.\n%!"
let long_read amount=
 List.iter(fun original->
 let remaining=ref amount and written=ref 0 in
 let read fd count=if fd<>0||count<>65536 then raise(Harness_failure "wrong slurp descriptor/count");
  if !remaining=0 then Lwt.return ""else begin decr remaining;Lwt.return "x"end in
 let write fd text=if fd<>1 then raise(Harness_failure "unexpected slurp stderr");written:= !written+String.length text;Lwt.return_unit in
 let io=make_io ~read ~write()in
 let before=Gc.allocated_bytes()in
 let promise=if original then O.run io["cat"]else Shell.run io["cat"]in
 if Lwt_main.run promise<>0|| !written<>amount|| !remaining<>0 then failwith "long stdin read changed result";
 Printf.printf "stdin slurp %s: %d chunks, %.0f bytes allocated\n%!"(if original then "old"else "Source")amount(Gc.allocated_bytes()-.before)
 )[true;false]
let ()=
 if Array.length Sys.argv=3&&Sys.argv.(1)="--long-read"then begin long_read(int_of_string Sys.argv.(2));exit 0 end;
 lifetime_check();canonical_pwd();primitive_contracts();if Array.length Sys.argv>1 then exit 0;
 List.iter(fun mode->List.iter(fun kind->List.iter(fun status->inspect ~configured:["body",mode](`Exit(kind,status));inspect ~configured:["body",mode](`Scope(kind,status)))
 [min_int;-1;0;7;max_int])[-1;0;1;2;3;4])[Value;Throw;Reject;Later;Later_reject;Pending];
 List.iter(fun argv->List.iter(fun name->List.iter(fun mode->inspect ~configured:[name,mode](`Run argv))
 [Value;Throw;Reject;Later;Later_reject;Pending])["read";"write";"spawn"])
 [[];["true"];["false"];["exit";"7"];["return";"9"];["cat"];["external"]];
 Printf.printf "PASS: %d script-exit/subshell/top-run state/alias/effect/context/fault/cancellation comparisons match frozen OCaml.\n%!" !checked

let () =
 let io = make_io ~read:(fun _ _ -> Lwt.return "") ~write:(fun _ _ -> Lwt.return_unit) () in
 let state = io.Shell.state and channels = [9,Shell.closed_channel] in
 let frozen io state channels piped =
  io.Shell.state <- state;
  io.channels <- channels;
  io.piped <- piped in
 let checked io state channels piped =
  let ops = Shell.runtime_scope_native in
  ops.scope_put_state io state;
  ops.scope_put_channels io channels;
  ops.scope_put_piped io piped in
 let allocation set =
  Gc.full_major ();
  let before = Gc.allocated_bytes () in
  for _ = 1 to 200_000 do set io state channels true done;
  let bytes = Gc.allocated_bytes () -. before in
  assert (io.state == state && io.channels == channels && io.piped);
  bytes in
 let frozen = allocation frozen and checked = allocation checked in
 if checked > frozen +. 256. then
  failwith (Printf.sprintf "Scope setter allocation changed (%.0f/%.0f bytes)" frozen checked);
 Printf.printf "PASS: production scope setter allocation and state/channel aliasing (%.0f/%.0f bytes).\n" frozen checked
