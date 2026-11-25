module O=Ocaml_shell_interpreter_reference
module N=Shell_interpreter_production
module T=Shell_interpreter_trace
module S=Shell_state
let checks=ref 0
let mode=ref 0
let delayed:(unit->unit)Queue.t=Queue.create()
let selected=ref"all"
let response name arguments result=
 T.record name arguments;
 let complete()=T.record(name^" done")[];result()in
 let current=if !selected="all"|| !selected=name then !mode else 0 in
 match current with
 |0->Lwt.return(complete())|1->raise(T.Fault(name^" invoke"))|2->Lwt.fail(T.Fault(name^" fail"))
 |current->let promise,wake=Lwt.task()in
  Lwt.on_cancel promise(fun()->T.record(name^" canceled")[]);
  if current<>5 then Queue.add(fun()->if Lwt.is_sleeping promise then
   let result=try if current=4 then Error(T.Fault(name^" reject"))else Ok(complete())with error->Error error in
   match result with Ok value->Lwt.wakeup wake value|Error error->Lwt.wakeup_exn wake error)delayed;
  promise
let normalize=function
 |O.Return status|N.Return status->"return:"^string_of_int status
 |O.Exit_shell status|N.Exit_shell status->"exit:"^string_of_int status
 |O.Break status|N.Break status->"break:"^string_of_int status
 |O.Continue status|N.Continue status->"continue:"^string_of_int status
 |O.Cmd_failed status|N.Cmd_failed status->"cmd:"^string_of_int status
 |O.Arith_error message|N.Arith_error message->"arith:"^message
 |O.Unbound name|N.Unbound name->"unbound:"^name
 |T.Fault name->"fault:"^name|error->Printexc.to_string error
let run ?at ?(behavior=0)?(operation="all")?(arith_fault="")?(mutation=0)?(environment=["A","3";"IFS"," \t\n"]) original script=
 T.reset ?at();mode:=behavior;selected:=operation;Queue.clear delayed;
 Hashtbl.clear(Vfs.entries Vfs.root);ignore(Vfs.mkdir_p"/tmp");
 let asynchronous=ref[]in let previous= !Lwt.async_exception_hook in Lwt.async_exception_hook:=(fun error->asynchronous:=normalize error::!asynchronous);
 let output name text=response name[text](fun()->())in
 let input()=response"stdin"[](fun()->"OUTER INPUT\n")in
 let action ~cwd arguments ~stdin=
  T.record"action input"[cwd;String.concat"|"arguments];
  Lwt.bind(stdin())(fun text->T.record"body stdin"[text];response"body"arguments(fun()->Some(7,"BODY\n","ERR\n")))in
 let snapshot,invoke,fail,mutate=if original then
  let io=O.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:environment~action()in
  let snapshot()=let s=io.state in s.S.state_env,s.state_cwd,s.state_pos,s.state_status,s.state_subst_status,io.piped in
  snapshot,(fun()->O.run_script io script~stdin:input{O.o=output"stdout";e=output"stderr"}),(fun message->raise(O.Arith_error message)),(fun name->if (mutation=1&&name="contents")||(mutation=2&&name="encode")||(mutation=3&&name="join")||(mutation=4&&name="marked")||(mutation=5&&name="prepare fields")||(mutation=6&&name="resolve fields")then
   io.state<-S.with_nounset(S.with_pos(S.with_cwd(S.with_env io.state["A","late:left";"IFS",":";"PAT","B*"])"/tmp")["late position";"NEXT"])true)
 else
  let io=N.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:environment~action()in
  let snapshot()=let s=io.state in s.S.state_env,s.state_cwd,s.state_pos,s.state_status,s.state_subst_status,io.piped in
  snapshot,(fun()->N.run_script io script~stdin:input{N.o=output"stdout";e=output"stderr"}),(fun message->raise(N.Arith_error message)),(fun name->if (mutation=1&&name="contents")||(mutation=2&&name="encode")||(mutation=3&&name="join")||(mutation=4&&name="marked")||(mutation=5&&name="prepare fields")||(mutation=6&&name="resolve fields")then
   io.state<-S.with_nounset(S.with_pos(S.with_cwd(S.with_env io.state["A","late:left";"IFS",":";"PAT","B*"])"/tmp")["late position";"NEXT"])true)in
 T.hook:=(fun name->mutate name;if name=arith_fault then fail name);
 let result=try`Promise(Lwt.with_value T.context(Some 777)invoke)with error->`Thrown(normalize error)in
 let state()=(match result with`Thrown error->`Thrown error|`Promise promise->match Lwt.state promise with Lwt.Return status->`Return status|Lwt.Fail error->`Fail(normalize error)|Lwt.Sleep->`Sleep),snapshot(),List.rev !T.events in
 let barriers=ref[state()]in
 let limit=ref 0 in
 while (Lwt.paused_count()>0||not(Queue.is_empty delayed))&& !limit<1000 do
  incr limit;
  (try Lwt.with_value T.context(Some 999)(fun()->if Lwt.paused_count()>0 then Lwt.wakeup_paused()else(Queue.take delayed)())with error->asynchronous:=normalize error::!asynchronous);
  barriers:=state()::!barriers
 done;
 if !limit>=1000 then failwith"test callback scheduler did not settle";
 (match result with`Promise promise when Lwt.is_sleeping promise->Lwt.with_value T.context(Some 555)(fun()->Lwt.cancel promise);barriers:=state()::!barriers|_->());
 T.hook:=(fun _->());Lwt.async_exception_hook:=previous;List.rev !barriers,List.rev !asynchronous
let check ?at ?behavior ?operation ?arith_fault ?mutation ?environment script=
 let before=run ?at ?behavior ?operation ?arith_fault ?mutation ?environment true script and after=run ?at ?behavior ?operation ?arith_fault ?mutation ?environment false script in
 incr checks;if before<>after then begin
  Printf.eprintf"interpreter mismatch%d script=%S fault=%s\n" !checks script(Option.fold~none:"none"~some:string_of_int at);
  let dump(states,errors)=List.iter(fun(result,(_,cwd,pos,status,subst,piped),events)->Printf.eprintf"%s cwd=%s pos=%s status=%d subst=%s piped=%b\n"(match result with`Thrown e->"throw:"^e|`Return n->"return:"^string_of_int n|`Fail e->"fail:"^e|`Sleep->"sleep")cwd(String.concat","pos)status(string_of_int subst)piped;
   List.iter(fun(name,args,scope)->Printf.eprintf"%s [%s] @%s\n"name(String.concat";"args)(Option.fold~none:"none"~some:string_of_int scope))events)states;List.iter(Printf.eprintf"async %s\n")errors in
  dump before;dump after;failwith"interpreter state/effect/fault/promise phase changed"end
let inspect ?mutation ?environment script=
 List.iter(fun operation->for behavior=0 to 5 do check ~operation ~behavior ?mutation ?environment script done)["all";"body";"stderr";"stdout"];
 let states,_=run ?mutation ?environment true script in let _,_,events=List.hd(List.rev states)in
 for at=0 to List.length events do check ~at ?mutation ?environment script;check ~at ~behavior:3 ?mutation ?environment script done
module RO=Shell_interpreter_original_callbacks
module RN=Shell_interpreter_production_callbacks
let direct_arithmetic ?at ?(behavior=0)?(operation="all")?(arith_fault="")?(mutation=false) original payload parts=
 T.reset ?at();mode:=behavior;selected:=operation;Queue.clear delayed;
 let world=ref(fun()->())in
 let expand ~glob ~split encoded=T.record"expand flags"[string_of_bool glob;string_of_bool split];response"expand"[encoded](fun()->if mutation then(!world)();parts)in
 let write text=response"report"[text](fun()->())in
 let get,invoke,fail=if original then
  let io=RO.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","3"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  world:=(fun()->io.state<-S.with_env io.state["A","9"]);
  (fun()->io.state),(fun()->RO.arithmetic_callback expand io{RO.o=write;e=write}payload),(fun name->raise(RO.Arith_error name))
 else
  let io=RN.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","3"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  world:=(fun()->io.state<-S.with_env io.state["A","9"]);
  (fun()->io.state),(fun()->RN.arithmetic_callback expand io{RN.o=write;e=write}payload),(fun name->raise(RN.Arith_error name))in
 T.hook:=(fun name->if name=arith_fault then fail name);
 let result=try`Promise(Lwt.with_value T.context(Some 777)invoke)with error->`Thrown(normalize error)in
 let snapshot()=(match result with`Thrown error->`Thrown error|`Promise promise->match Lwt.state promise with Lwt.Return text->`Return text|Lwt.Fail error->`Fail(normalize error)|Lwt.Sleep->`Sleep),((get()).S.state_env,(get()).S.state_status),List.rev !T.events in
 let states=ref[snapshot()]in
 while not(Queue.is_empty delayed)do Lwt.with_value T.context(Some 999)(Queue.take delayed);states:=snapshot()::!states done;
 (match result with`Promise promise when Lwt.is_sleeping promise->Lwt.with_value T.context(Some 555)(fun()->Lwt.cancel promise);states:=snapshot()::!states|_->());
 T.hook:=(fun _->());List.rev !states
let direct_check ?at ?behavior ?operation ?arith_fault ?mutation payload parts=
 let before=direct_arithmetic ?at ?behavior ?operation ?arith_fault ?mutation true payload parts
 and after=direct_arithmetic ?at ?behavior ?operation ?arith_fault ?mutation false payload parts in
 incr checks;if before<>after then failwith"unwrapped extracted arithmetic callback state/effect/promise phase changed"
let direct_cases()=
 List.iter(fun(payload,parts)->
  List.iter(fun operation->for behavior=0 to 5 do direct_check ~operation ~behavior payload parts done)["all";"expand";"report"];
  let states=direct_arithmetic true payload parts in let _,_,events=List.hd(List.rev states)in
  for at=0 to List.length events do direct_check ~at payload parts;direct_check ~at ~behavior:3 payload parts done
 )[(" 1 ",["1"]);(" 1 / 0 ",["1/0"]);("A+1",["A+1"]);("-1",["-1"]);(string_of_int min_int,[string_of_int min_int])];
 List.iter(fun arith_fault->direct_check ~arith_fault" 1 / 0 "["1/0"];direct_check ~arith_fault"1"["1"])["encode";"join";"decimal";"trim"];
 let outcome states=let(result,_,_)=List.hd(List.rev states)in result in
 if outcome(direct_arithmetic ~arith_fault:"encode" true"1"["1"])<>`Thrown"arith:encode"then failwith"raw encode invocation phase oracle lost sensitivity";
 if outcome(direct_arithmetic ~arith_fault:"decimal" true"1"["1"])<>`Thrown"arith:decimal"then failwith"raw immediate decimal callback stopped throwing outside numeric catch";
 if outcome(direct_arithmetic ~arith_fault:"trim" true"1/0"["1/0"])<>`Thrown"arith:trim"then failwith"raw immediate trim callback stopped throwing outside numeric catch";
 List.iter(fun(arith_fault,payload,parts)->
  direct_check ~arith_fault ~behavior:3 ~operation:"expand"payload parts;
  if outcome(direct_arithmetic ~arith_fault ~behavior:3 ~operation:"expand" true payload parts)<>`Fail("arith:"^arith_fault)then failwith"raw delayed bind callback did not reject"
 )[("decimal","1",["1"]);("trim","1/0",["1/0"])];
 if outcome(direct_arithmetic ~arith_fault:"join" true"1"["1"])<>`Fail"cmd:1"then failwith"raw numeric scrutinee did not include join";
 direct_check ~mutation:true ~operation:"expand"~behavior:3"A+1"["A+1"];
 if outcome(direct_arithmetic ~mutation:true ~operation:"expand"~behavior:3 true"A+1"["A+1"])<>`Return"10"then failwith"raw arithmetic does not read live state after pending expansion";
 Printf.printf"PASS: byte-extracted private callbacks preserve unwrapped invocation/bind/report phases and late state reads.\n"
let direct_capture ?at ?(behavior=0)?(operation="all") original payload=
 T.reset ?at();mode:=behavior;selected:=operation;Queue.clear delayed;
 let action ~cwd arguments ~stdin=Lwt.bind(stdin())(fun text->T.record"capture input"[text];response"body"(cwd::arguments)(fun()->Some(7,"CAPTURE\n","ERROR\n")))in
 let write text=response"report"[text](fun()->())in
 let get,invoke=if original then
  let io=RO.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","3"]~action()in
  io.state<-S.with_status io.state 13;
  (fun()->io.state),(fun()->RO.command_callback io{RO.o=write;e=write}payload)
 else
  let io=RN.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","3"]~action()in
  io.state<-S.with_status io.state 13;
  (fun()->io.state),(fun()->RN.command_callback io{RN.o=write;e=write}payload)in
 let result=try`Promise(Lwt.with_value T.context(Some 777)invoke)with error->`Thrown(normalize error)in
 let snapshot()=(match result with`Thrown error->`Thrown error|`Promise promise->match Lwt.state promise with Lwt.Return text->`Return text|Lwt.Fail error->`Fail(normalize error)|Lwt.Sleep->`Sleep),((get()).S.state_env,(get()).S.state_status,(get()).S.state_subst_status),List.rev !T.events in
 let states=ref[snapshot()]in let rounds=ref 0 in
 while (Lwt.paused_count()>0||not(Queue.is_empty delayed))&& !rounds<1000 do
  incr rounds;Lwt.with_value T.context(Some 999)(fun()->if Lwt.paused_count()>0 then Lwt.wakeup_paused()else(Queue.take delayed)());states:=snapshot()::!states
 done;
 if !rounds>=1000 then failwith"capture scheduler did not settle";
 (match result with`Promise promise when Lwt.is_sleeping promise->Lwt.with_value T.context(Some 555)(fun()->Lwt.cancel promise);states:=snapshot()::!states|_->());
 T.hook:=(fun _->());List.rev !states
let capture_check ?at ?behavior ?operation payload=
 let before=direct_capture ?at ?behavior ?operation true payload and after=direct_capture ?at ?behavior ?operation false payload in
 incr checks;if before<>after then failwith"unwrapped captured-command callback state/effect/promise phase changed"
let capture_cases()=
 List.iter(fun payload->
  List.iter(fun operation->for behavior=0 to 5 do capture_check ~operation ~behavior payload done)["all";"body";"report"];
  let states=direct_capture true payload in let _,_,events=List.hd(List.rev states)in
  for at=0 to List.length events do capture_check ~at payload;capture_check ~at ~behavior:3 payload done
 )["";"true";"probe";"probe; return 3";"echo first; probe; echo last"];
 let states=direct_capture true""in let result,(_,status,subst),_=List.hd(List.rev states)in
 if result<>`Return""||status<>13||subst<>13 then failwith"raw empty capture did not complete synchronously with live status";
 let initial=List.hd(direct_capture ~at:0 true"")in
 if (match initial with`Thrown _,_,_->false|_->true)then failwith"raw capture allocation invocation stopped throwing";
 Printf.printf"PASS: extracted captured-command callbacks preserve allocation/subshell/map/status/output/cancel phases.\n"
let primitive_handles=ref(fun()->[||])
let primitive_seen=ref[]
let primitive_parts=ref(fun()->false)
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let[@inline never] primitive_invoke original stage=
 T.reset();primitive_parts:=(fun()->false);let marker=Bytes.create 2048 in let we=weak marker in
 let payload=Bytes.to_string(Bytes.of_string(if stage=1||stage=3||stage=4 then " 1 / 0 "else" 1 "))in let wp=weak payload in
 let expand ~glob:_ ~split:_ _=ignore(Sys.opaque_identity marker);if stage=0 then fst(Lwt.task())else
  let parts=[if stage=1||stage=3||stage=4 then"1/0"else"1"]in primitive_parts:=weak parts;Lwt.return parts in
 let write _=if stage=4 then begin Gc.full_major();Gc.full_major();primitive_seen:=(!primitive_handles)()::!primitive_seen end;
  if stage=1||stage=4 then fst(Lwt.task())else Lwt.return_unit in
 let run=if original then
  let io=RO.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={RO.o=write;e=write}in let wi=weak io and wo=weak out in
  primitive_handles:=(fun()->[|we();wi();wo();wp();(!primitive_parts)()|]);(fun()->RO.arithmetic_callback expand io out payload)
 else
  let io=RN.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={RN.o=write;e=write}in let wi=weak io and wo=weak out in
  primitive_handles:=(fun()->[|we();wi();wo();wp();(!primitive_parts)()|]);(fun()->RN.arithmetic_callback expand io out payload)in
 T.hook:=(fun name->if(stage=2&&name="decimal")||(stage=3&&name="trim")then begin Gc.full_major();Gc.full_major();primitive_seen:=(!primitive_handles)()::!primitive_seen end);
 run()
let primitive_sample original stage=
 primitive_seen:=[];let promise=primitive_invoke original stage in
 T.hook:=(fun _->());T.events:=[];Gc.full_major();Gc.full_major();let pending=(!primitive_handles)()in
 Lwt.cancel promise;Gc.full_major();Gc.full_major();let canceled=(!primitive_handles)()in
 ignore(Sys.opaque_identity promise);List.rev !primitive_seen,pending,canceled
let primitive_lifetimes()=
 for stage=0 to 4 do
  let before=primitive_sample true stage and after=primitive_sample false stage in
  let show(observed,pending,canceled)=let flags values=String.concat"/"(Array.to_list(Array.map string_of_bool values))in String.concat","(List.map flags observed)^" pending="^flags pending^" canceled="^flags canceled in
  if before<>after then begin Printf.eprintf"primitive lifetime%d raw=%s Source=%s\n%!"stage(show before)(show after);failwith"extracted arithmetic callback retains providers at a different stage"end;
  let empty=[|false;false;false;false;false|]in
  let callback=if stage=3 then[|false;true;true;true;Sys.backend_type=Sys.Bytecode|]else if Sys.backend_type=Sys.Bytecode then[|false;true;true;true;true|]else empty in
  let expected=(if stage>=2 then[callback]else[]),(if stage=0 then[|false;true;true;true;false|]else empty),empty in
  if before<>expected then failwith"raw callback/pending/cancel lifetime oracle lost backend sensitivity"
 done;
 Printf.printf"PASS: 5 genuine-tail arithmetic provider/context/parts/pending/cancel Weak stages match each native backend.\n"
let capture_handles=ref(fun()->[||])
let capture_seen=ref[]
let[@inline never] capture_weak_invoke original stage=
 T.reset();let stdout_marker=Bytes.create 2048 and stderr_marker=Bytes.create 2048 in
 let ws=weak stdout_marker and we=weak stderr_marker in
 let payload=Bytes.to_string(Bytes.of_string(if stage=0 then"probe"else if stage=3 then"true"else""))in let wp=weak payload in
 let wb=ref(fun()->false)in T.buffer_hook:=(fun buffer->wb:=weak buffer);
 let stdout _=ignore(Sys.opaque_identity stdout_marker);Lwt.return_unit
 and stderr _=ignore(Sys.opaque_identity stderr_marker);Lwt.return_unit in
 let run=if original then
  let io=RO.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->fst(Lwt.task()))()in
  let out={RO.o=stdout;e=stderr}in let wi=weak io and wo=weak out in
  capture_handles:=(fun()->[|wi();wo();ws();we();wp();(!wb)()|]);(fun()->RO.command_callback io out payload)
 else
  let io=RN.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->fst(Lwt.task()))()in
  let out={RN.o=stdout;e=stderr}in let wi=weak io and wo=weak out in
  capture_handles:=(fun()->[|wi();wo();ws();we();wp();(!wb)()|]);(fun()->RN.command_callback io out payload)in
 T.hook:=(fun name->if(stage=1&&name="subst status")||((stage=2||stage=3)&&name="contents")then begin Gc.full_major();Gc.full_major();capture_seen:=(!capture_handles)()::!capture_seen end);
 run()
let capture_weak_sample original stage=
 capture_seen:=[];let promise=capture_weak_invoke original stage in
 let rounds=ref 0 in while Lwt.paused_count()>0 && !rounds<100 do incr rounds;Lwt.wakeup_paused()done;
 if !rounds>=100 then failwith"capture weak fixture did not settle";
 T.hook:=(fun _->());T.buffer_hook:=(fun _->());T.events:=[];Gc.full_major();Gc.full_major();let pending=(!capture_handles)()in
 Lwt.cancel promise;Gc.full_major();Gc.full_major();let canceled=(!capture_handles)()in
 ignore(Sys.opaque_identity promise);List.rev !capture_seen,pending,canceled
let capture_lifetimes()=
 for stage=0 to 3 do
  let before=capture_weak_sample true stage and after=capture_weak_sample false stage in
  let show(observed,pending,canceled)=let flags values=String.concat"/"(Array.to_list(Array.map string_of_bool values))in String.concat","(List.map flags observed)^" pending="^flags pending^" canceled="^flags canceled in
  if before<>after then begin Printf.eprintf"capture lifetime%d raw=%s Source=%s\n%!"stage(show before)(show after);failwith"captured-command callback retains IO/output/payload/buffer at a different stage"end;
  let empty=[|false;false;false;false;false;false|]in
  let callback=[|(stage<>2||Sys.backend_type=Sys.Bytecode);false;false;(stage=3&&Sys.backend_type=Sys.Bytecode);false;true|]in
  let expected=(if stage=0 then[]else[callback]),(if stage=0 then[|true;false;false;true;false;true|]else empty),empty in
  if before<>expected then failwith"raw capture callback/pending/cancel lifetime oracle lost backend sensitivity"
 done;
 Printf.printf"PASS: 4 capture buffer/IO/output/payload/pending/cancel Weak stages match each native backend.\n"
let capture_large_output()=
 let value=String.make(1024*1024)'x'in
 let measure original=
  T.reset();let write _=Lwt.return_unit in
  let invoke=if original then
   let io=RO.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return(Some(0,value,"")))()in
   fun()->RO.command_callback io{RO.o=write;e=write}"probe"
  else
   let io=RN.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return(Some(0,value,"")))()in
   fun()->RN.command_callback io{RN.o=write;e=write}"probe"in
  Gc.full_major();let before=Gc.allocated_bytes()in let promise=invoke()in
  let rounds=ref 0 in while Lwt.is_sleeping promise&&Lwt.paused_count()>0&& !rounds<100 do incr rounds;Lwt.wakeup_paused()done;
  let bytes=Gc.allocated_bytes()-.before in
  let result=match Lwt.state promise with Lwt.Return text->text|_->failwith"large capture did not finish"in
  if result<>value then failwith"large command capture changed or truncated bytes";bytes in
 let before=measure true and after=measure false in
 if after>before+.65536. then begin Printf.eprintf "capture allocation raw=%.0f Source=%.0f delta=%.0f\n%!" before after (after-.before);failwith"large command capture added a payload-sized copy" end;
 Printf.printf"PASS: 1MiB command capture preserves bytes without a new payload-sized allocation.\n"
let literal_origin_check()=
 let run original script=
  T.reset();let values=ref[]and joins=ref[]in
  T.ifs_hook:=(fun site value->values:=(site,value)::!values);T.join_hook:=(fun separator _->if separator=" "then joins:=separator::!joins);
  let write _=Lwt.return_unit in
  let promise=if original then
   let io=O.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
   O.run_script io script~stdin:(fun()->Lwt.return""){O.o=write;e=write}
  else
   let io=N.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
   N.run_script io script~stdin:(fun()->Lwt.return""){N.o=write;e=write}in
  let rounds=ref 0 in while Lwt.is_sleeping promise&&Lwt.paused_count()>0&& !rounds<100 do incr rounds;Lwt.wakeup_paused()done;
  if Lwt.state promise<>Lwt.Return 0 then failwith"literal-origin public fixture failed";
  T.ifs_hook:=(fun _ _->());T.join_hook:=(fun _ _->());
  let marked=List.assoc"marked" !values and fields=List.assoc"fields" !values in
  marked=" \t\n"&&fields=" \t\n",marked==fields,List.map(fun value->List.map(fun other->value==other)!joins)!joins in
 let before=run true"true"and after=run false"true"in
 if before<>after then failwith"marked/postmarked IFS literal origins were conflated";
 if before<>(true,Sys.backend_type=Sys.Native,[])then failwith"raw IFS default literal origin probe lost backend sensitivity";
 let before=run true"echo $((1)); echo ${MISSING:-word}"and after=run false"echo $((1)); echo ${MISSING:-word}"in
 if before<>after then failwith"arithmetic/word operand space literal origins were conflated";
 let _,_,graph=before in if List.length graph<2 then failwith"raw operand literal-origin fixture did not observe both joins";
 Printf.printf"PASS: full public marked/fields IFS and arithmetic/word separators keep per-backend literal alias graphs.\n"
let ()=
 direct_cases();capture_cases();primitive_lifetimes();capture_lifetimes();capture_large_output();literal_origin_check();
 List.iter inspect["echo $(probe)";"echo \"$(probe)\"; echo $?";"X=$(probe); echo $X";
 "echo $(echo $(probe))";"echo $(read X; echo ${X:-empty})";"echo $(cd /tmp; export A=changed; echo $A)";
 "echo ${MISSING:-fallback word}";"echo ${MISSING:-$(probe)}";"echo ${A#?}";"echo ${A%%*}";
 "set -- first second; echo \"$@\"";"echo \"$(probe)$@\"";
 "for X in one two; do echo $X; done";"for X; do echo $X; done";
 "echo $((1+2))";"echo $((A+=2))";"echo $((1/0))";"echo $(( 1 / 0 ))";"echo $(( $(probe) + 1 ))"];
 List.iter(fun environment->List.iter(inspect ~environment)["probe $A";"probe \"$A\"";"set -- first \"two words\"; probe \"$@\"";"set -u; echo ${MISSING:-ok}";"set -u; echo $MISSING"])[
 ["A","left:right tail"];["A","left:right tail";"IFS",""];["A","left:right tail";"IFS",":"];["IFS",":";"IFS"," ";"A","left:right tail"]];
 List.iter(fun mutation->List.iter(inspect ~mutation)["echo $(probe) $A \"$@\"";"echo $((A+1)) $A";"echo ${MISSING:-fallback word} $A"])[1;2;3;4;5;6];
 List.iter(fun arith_fault->check ~arith_fault"echo $((1))";check ~arith_fault"echo $((1/0))")["join";"decimal";"trim"];
 Printf.printf"PASS: %d exact raw/actual-production interpreter state/effect/fault/map/bind/context comparisons match.\n" !checks

(* Byte-exact private callback bodies, with an eta wrapper solely to generalize
   the production consumable expression's output type. *)
let channel_state promise=match Lwt.state promise with Lwt.Return value->`Return value|Lwt.Fail error->`Fail(normalize error)|Lwt.Sleep->`Sleep
let stage_sample original piped capture behavior at=
 T.reset ?at();mode:=behavior;selected:="stdin";Queue.clear delayed;
 let stdin()=response"stdin"[](fun()->"BORROWED")in
 let buffer=Stdlib.Buffer.create 16 and token=ref"COMMAND"in
 let write text=response"stdout"[text](fun()->())and error text=response"stderr"[text](fun()->())in
 let input=if piped then Some(Bytes.to_string(Bytes.of_string"PIPE"))else None in
 let capture=if capture then Some buffer else None in
 let io_state,invoke=if original then
  let io=RO.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","before"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let output={RO.o=write;e=error}in
  let command selected ~stdin:found out=
   T.record"stage command"[string_of_bool(selected==token);string_of_bool(found==stdin);string_of_bool(out==output);string_of_bool(out.RO.e==error);string_of_bool io.piped];
   io.state<-S.with_env io.state["A","body"];
   Lwt.bind(found())(fun text->Lwt.bind(out.RO.o text)(fun()->Lwt.bind(out.RO.e"ERR")(fun()->Lwt.return 9)))in
  (fun()->io.state,io.piped),(fun()->RO.stage_callback command io stdin output token input capture)
 else
  let io=RN.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["A","before"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let output={RN.o=write;e=error}in
  let command selected ~stdin:found out=
   T.record"stage command"[string_of_bool(selected==token);string_of_bool(found==stdin);string_of_bool(out==output);string_of_bool(out.RN.e==error);string_of_bool io.piped];
   io.state<-S.with_env io.state["A","body"];
   Lwt.bind(found())(fun text->Lwt.bind(out.RN.o text)(fun()->Lwt.bind(out.RN.e"ERR")(fun()->Lwt.return 9)))in
  (fun()->io.state,io.piped),(fun()->RN.stage_callback command io stdin output token input capture)in
 let result=try`Promise(Lwt.with_value T.context(Some 777)invoke)with error->`Thrown(normalize error)in
 let snapshot()=(match result with`Promise promise->channel_state promise|`Thrown error->`Thrown error),io_state(),Stdlib.Buffer.contents buffer,List.rev !T.events in
 let barriers=ref[snapshot()]in
 while not(Queue.is_empty delayed)do Lwt.with_value T.context(Some 999)(Queue.take delayed);barriers:=snapshot()::!barriers done;
 (match result with`Promise promise when Lwt.is_sleeping promise->Lwt.cancel promise;barriers:=snapshot()::!barriers|_->());List.rev !barriers
let stage_cases()=
 let compare piped captured behavior at=
  let before=stage_sample true piped captured behavior at and after=stage_sample false piped captured behavior at in
  incr checks;if before<>after then failwith"pipeline callback state/identity/effect/fault/map/bind phase changed"in
 List.iter(fun piped->List.iter(fun captured->for behavior=0 to 5 do compare piped captured behavior None done;
  let states=stage_sample true piped captured 0 None in let _,_,_,events=List.hd(List.rev states)in
  for at=0 to List.length events do compare piped captured 0(Some at);compare piped captured 3(Some at)done)[false;true])[false;true];
 Printf.printf"PASS: pipeline callbacks preserve borrowed command/input/output, captures, subshell state, faults and cancellation.\n"
let cache_operations original=
 if original then RO.consumable_callback,(fun()-> !RO.consumable),(fun value->RO.consumable:=value)
 else RN.consumable_callback,(fun()-> !RN.consumable),(fun value->RN.consumable:=value)
let cache_sample original behavior at=
 T.reset ?at();mode:=behavior;selected:="stdin";Queue.clear delayed;
 let asynchronous=ref[]and previous= !Lwt.async_exception_hook in
 Lwt.async_exception_hook:=(fun error->asynchronous:=normalize error::!asynchronous);
 let create,registry,publish=cache_operations original in publish[];
 let text=Bytes.to_string(Bytes.of_string"BORROWED CACHE")and output=ref"OUTPUT"in
 let calls=ref 0 in let input()=incr calls;response"stdin"[](fun()->text)in
 let(source,returned),cleanup=create(input,output)in
 let handle=match registry()with[(found,handle)]when found==source->handle|_->failwith"cache registration fixture invalid"in
 let result=try`Promise(source())with error->`Thrown(normalize error)in
 let snapshot()=(match result with`Promise promise->channel_state promise|`Thrown error->`Thrown error),!handle,!calls,List.rev !T.events in
 let barriers=ref[snapshot()]in
 while not(Queue.is_empty delayed)do(Queue.take delayed)();barriers:=snapshot()::!barriers done;
 let cancel_error=try(match result with`Promise promise when Lwt.is_sleeping promise->Lwt.cancel promise;barriers:=snapshot()::!barriers|_->());None with error->Some(normalize error)in
 T.fault:=None;
 let cache_alias=match !handle with Some cached->cached==text|None->true in
 let second=if !handle=None then None else Some(channel_state(source()))in
 let before_cleanup=registry()in let cleanup_state=channel_state(cleanup())in
 let answer=List.rev !barriers,cancel_error,List.rev !asynchronous,returned==output,cache_alias,second,!calls,List.length before_cleanup,List.length(registry()),cleanup_state in
 Lwt.async_exception_hook:=previous;publish[];answer
let cache_cases()=
 for behavior=0 to 5 do
  let before=cache_sample true behavior None and after=cache_sample false behavior None in
  incr checks;if before<>after then failwith"consumable state/effect/error/cancellation boundary changed";
  for at=0 to 2 do
   let before=cache_sample true behavior(Some at)and after=cache_sample false behavior(Some at)in
   incr checks;if before<>after then failwith"consumable stdin invocation/map fault boundary changed"
  done
 done;
 let registry_cases original=
  let create,registry,publish=cache_operations original in publish[];
  let text=Bytes.to_string(Bytes.of_string"existing")in
  let(source,_),cleanup=create((fun()->failwith"cached stdin called"),())in
  let handle=snd(List.hd(registry()))in handle:=Some text;
  let cached=match Lwt.state(source())with Lwt.Return value->value==text|_->false in
  let other()=Lwt.return"other"in let other_entry=other,ref None in
  publish[other_entry;(source,ref None);(source,handle);other_entry];
  let cleanup_state=channel_state(cleanup())in
  let result=cached,cleanup_state,(match registry()with[first;last]->first==other_entry&&last==other_entry|_->false)in
  publish[];result in
 let before=registry_cases true and after=registry_cases false in
 if before<>after||before<>(true,`Return(),true)then failwith"cache cleanup must filter live registry by physical source identity";
 let racing original=
  let create,registry,publish=cache_operations original in publish[];
  let pending=ref[]in
  let input()=let promise,wake=Lwt.task()in pending:=wake::!pending;promise in
  let(source,_),cleanup=create(input,())in let handle=snd(List.hd(registry()))in
  let first=source()and second=source()in
  (match !pending with[newer;older]->Lwt.wakeup newer"newer";Lwt.wakeup older"older"|_->failwith"overlapping reads must both invoke stdin");
  let final= !handle,channel_state first,channel_state second,channel_state(source())in
  ignore(cleanup());publish[];final in
 let before=racing true and after=racing false in
 if before<>after||before<>(Some"older",`Return"older",`Return"newer",`Return"older")then failwith"cache overlapping completion order changed";
 Printf.printf"PASS: consumable cache aliases, concurrent reads, late registry filtering and all stdin failure phases match.\n"
let cache_handles=ref(fun()->[||])
let cache_weak_construct original=
 let create,registry,publish=cache_operations original in publish[];
 let marker=ref"STDIN MARKER"and output=ref"OUT"in
 let promise,wake=Lwt.task()in
 let input()=ignore(Sys.opaque_identity marker);promise in
 let(source,_),_cleanup=create(input,output)in let handle=snd(List.hd(registry()))in
 let weak value=let cell=Weak.create 1 in Weak.set cell 0(Some value);fun()->Weak.check cell 0 in
 let roots=[weak source;weak handle;weak input;weak marker;weak output]in
 cache_handles:=(fun()->Array.of_list(List.map(fun check->check())roots));
 let result=source()in publish[];result,wake
let cache_weak_sample original finish=
 let promise,wake=cache_weak_construct original in
 Gc.full_major();Gc.full_major();let pending=(!cache_handles)()in
 if finish then Lwt.wakeup wake"done"else Lwt.cancel promise;
 Gc.full_major();Gc.full_major();let after=(!cache_handles)()in
 ignore(Sys.opaque_identity promise);ignore(Sys.opaque_identity wake);pending,after
let cache_lifetimes()=
 List.iter(fun finish->
  let before=cache_weak_sample true finish and after=cache_weak_sample false finish in
  if before<>after then begin
   let show(a,b)=String.concat"/"(List.map string_of_bool(Array.to_list a))^" -> "^String.concat"/"(List.map string_of_bool(Array.to_list b))in
   Printf.eprintf"cache lifetime finish=%b raw=%s Source=%s\n%!"finish(show before)(show after);failwith"cache closure/provider/self/handle lifetime changed"end;
  let pending,terminal=before in
  let expected=[|true;true;true;true;false|]in
  if pending<>expected||Array.exists Fun.id terminal then begin Printf.eprintf"raw cache pending=%s terminal=%s\n%!"(String.concat"/"(Array.to_list(Array.map string_of_bool pending)))(String.concat"/"(Array.to_list(Array.map string_of_bool terminal)));failwith"raw cache self/provider Weak oracle lost backend sensitivity"end;
  if not pending.(1)||pending.(4)then failwith"raw cache weak fixture lost handle/output sensitivity"
 )[false;true];
 Printf.printf"PASS: unregistered pending cache source/input/handle/output Weak lifetimes and completion/cancel match.\n"
let ()=stage_cases();cache_cases();cache_lifetimes()
let ()=
 List.iter inspect["probe | probe";"probe | read X; echo \"$X\"";"probe | (read X; probe \"$X\")";
 "while read X; do probe \"$X\"; done";"for X in one two; do read Y; probe \"$Y\"; done";
 "if read X; then probe \"$X\"; else probe missing; fi"];
 Printf.printf"PASS: %d total frozen-raw/actual-public/private-callback state/effect/fault comparisons.\n" !checks
let stage_handles=ref(fun()->[||])
let stage_seen=ref[]
let stage_weak_construct original piped captured=
 T.reset();
 let weak value=let cell=Weak.create 1 in Weak.set cell 0(Some value);fun()->Weak.check cell 0 in
 let command=ref"COMMAND"and input_marker=ref"INPUT"and stdout_marker=ref"STDOUT"and stderr_marker=ref"STDERR"in
 let stdin()=ignore(Sys.opaque_identity input_marker);Lwt.return"INPUT"in
 let stdout _=ignore(Sys.opaque_identity stdout_marker);Lwt.return_unit in
 let stderr _=ignore(Sys.opaque_identity stderr_marker);Lwt.return_unit in
 let buffer=Stdlib.Buffer.create 16 in
 let promise,_=Lwt.task()in
 let input=if piped then Some(Bytes.to_string(Bytes.of_string"PIPE"))else None in
 let capture=if captured then Some buffer else None in
 let roots=[weak command;weak stdin;weak input_marker;weak stdout_marker;weak stderr_marker;weak buffer]in
 if original then begin
  let io=RO.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let output={RO.o=stdout;e=stderr}in
  let all=weak io::weak output::roots in stage_handles:=(fun()->Array.of_list(List.map(fun check->check())all));
  let run _ ~stdin:_ _=Gc.full_major();Gc.full_major();stage_seen:=(!stage_handles)()::!stage_seen;promise in
  RO.stage_callback run io stdin output command input capture
 end else begin
  let io=RN.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let output={RN.o=stdout;e=stderr}in
  let all=weak io::weak output::roots in stage_handles:=(fun()->Array.of_list(List.map(fun check->check())all));
  let run _ ~stdin:_ _=Gc.full_major();Gc.full_major();stage_seen:=(!stage_handles)()::!stage_seen;promise in
  RN.stage_callback run io stdin output command input capture
 end
let stage_weak_sample original piped captured=
 stage_seen:=[];let promise=stage_weak_construct original piped captured in
 T.events:=[];Gc.full_major();Gc.full_major();let pending=(!stage_handles)()in
 Lwt.cancel promise;Gc.full_major();Gc.full_major();let canceled=(!stage_handles)()in
 ignore(Sys.opaque_identity promise);List.rev !stage_seen,pending,canceled
let ()=
 List.iter(fun piped->List.iter(fun captured->
  let before=stage_weak_sample true piped captured and after=stage_weak_sample false piped captured in
  let observed,pending,canceled=before in
  if List.length observed<>1||not pending.(0)||Array.exists Fun.id canceled then failwith"raw stage callback/pending/cancel Weak fixture lost sensitivity";
  if before<>after then begin
   let show(seen,pending,canceled)=let flags a=String.concat"/"(Array.to_list(Array.map string_of_bool a))in
    String.concat","(List.map flags seen)^" pending="^flags pending^" canceled="^flags canceled in
   Printf.eprintf"stage lifetime piped=%b capture=%b raw=%s Source=%s\n%!"piped captured(show before)(show after);failwith"stage source/output/input/command/buffer lifetime changed"end
 )[false;true])[false;true];
 Printf.printf"PASS: 4 pipeline borrowed/captured/input/command/IO/output Weak phases match through callback, pending and cancel.\n"
let ()=
 let large original=
  let create,registry,publish=cache_operations original in publish[];
  let text=String.make(1024*1024)'x'in
  let(source,_),cleanup=create((fun()->Lwt.return text),())in
  Gc.full_major();let before=Gc.allocated_bytes()in
  let first=source()and second=source()in let allocated=Gc.allocated_bytes()-.before in
  let borrowed=match Lwt.state first,Lwt.state second with Lwt.Return a,Lwt.Return b->a==text&&b==text|_->false in
  let other()=Lwt.return"other"in let entry=other,ref None in
  publish(List.init 100000(fun index->if index mod 7=0 then(source,ref None)else entry));
  ignore(cleanup());
  let remaining=registry()in
  let kept=List.length remaining=85714&&List.for_all((==)entry)remaining in
  publish[];borrowed,kept,allocated in
 let a,b,before=large true and c,d,after=large false in
 if not(a&&b&&c&&d)||after>before+.65536. then failwith"cache large payload alias or unbounded native cleanup changed";
 Printf.printf"PASS: 1MiB cache values stay borrowed and native cleanup handles 100,000 live registry entries without a new bound.\n"

(* The alarm observes the real native filter after clearing the public root.
   No predicate, ref operation, allocation primitive or GC operation is replaced. *)
let cleanup_gc_cells:Obj.t Weak.t list ref=ref[]
let cleanup_gc_seen:bool list list ref=ref[]
let cleanup_gc_clear=ref(fun()->())
let cleanup_gc_alarm:Gc.alarm option ref=ref None
let cleanup_gc_sample()=
 (!cleanup_gc_clear)();
 let row=List.map(fun cell->Weak.check cell 0)!cleanup_gc_cells in
 if not(List.mem row !cleanup_gc_seen)then cleanup_gc_seen:= !cleanup_gc_seen@[row]
let[@inline never] cleanup_gc_construct create publish=
 publish[];
 let(source,_),cleanup=create((fun()->Lwt.return"input"),())in
 let payload=Bytes.to_string(Bytes.make(1024*1024)'x')in
 let removed=source,ref(Some payload)in
 let other()=Lwt.return"other"in let kept=other,ref None in
 publish(removed::List.init 200000(fun _->kept));
 let weak value=let cell=Weak.create 1 in Weak.set cell 0(Some(Obj.repr value));cell in
 cleanup_gc_cells:=[weak removed;weak(snd removed);weak payload];
 cleanup_gc_clear:=(fun()->publish[]);
 Gc.full_major();
 cleanup_gc_alarm:=Some(Gc.create_alarm cleanup_gc_sample);
 cleanup()
let cleanup_gc_sample_backend original=
 let create,registry,publish=cache_operations original in
 cleanup_gc_cells:=[];cleanup_gc_seen:=[];
 let result=cleanup_gc_construct create publish in
 Option.iter Gc.delete_alarm !cleanup_gc_alarm;cleanup_gc_alarm:=None;
 let seen= !cleanup_gc_seen and count=List.length(registry())in
 cleanup_gc_clear:=(fun()->());cleanup_gc_cells:=[];publish[];
 if Lwt.state result<>Lwt.Return()then failwith"cleanup GC regression requires synchronous successful cleanup";
 seen,count
let ()=
 let saved=Gc.get()in
 Gc.set{saved with space_overhead=1;minor_heap_size=4096;major_heap_increment=1};
 let before=cleanup_gc_sample_backend true and after=cleanup_gc_sample_backend false in
 Gc.set saved;
 let show(rows,count)=String.concat";"(List.map(fun row->String.concat"/"(List.map string_of_bool row))rows)^" count="^string_of_int count in
 if before<>after then begin Printf.eprintf"cleanup GC raw=%s Source=%s\n%!"(show before)(show after);failwith"cleanup retains consumed registry entry/ref/payload during actual filtering"end;
 let rows,count=before in
 if not(List.mem[false;false;false]rows)||count<>200000 then failwith"raw cleanup GC oracle did not observe removed payload release and preserved publication";
 Printf.printf"PASS: plain GC alarm through 200,000-entry live filter releases the removed entry/ref/1MiB payload exactly as the raw callback.\n"
let ()=
 T.force_parse_none:=true;
 inspect"echo not executed";
 T.force_parse_none:=false;
 List.iter inspect["[[ A = A ]]";"[[ \"a b\" = a* ]]";"[[ $A = \"$A\" ]]";"[[ \"$(probe)\" = * ]]";"[[ ${MISSING:-fallback} = f* ]]"];
 Printf.printf"PASS: %d parser/report/test-operand plus existing exact state/effect/fault comparisons.\n" !checks
let script_weak_handles=ref(fun()->[||])
let script_weak_seen=ref[]
let script_weak_wake:unit Lwt.u option ref=ref None
let script_weak_construct original pending=
 T.reset();T.force_parse_none:=true;
 let weak value=let cell=Weak.create 1 in Weak.set cell 0(Some value);fun()->Weak.check cell 0 in
 let input_marker=ref"INPUT"and peer=ref"STDOUT"in
 let src=Bytes.to_string(Bytes.of_string"true")in
 let stdin()=ignore(Sys.opaque_identity input_marker);Lwt.return"INPUT"in
 let stdout _=ignore(Sys.opaque_identity peer);Lwt.return_unit in
 let promise,wake=Lwt.task()in script_weak_wake:=Some wake;
 let stderr _=Gc.full_major();Gc.full_major();script_weak_seen:=(!script_weak_handles)()::!script_weak_seen;if pending then promise else Lwt.return_unit in
 let roots=[weak stdin;weak input_marker;weak peer;weak src]in
 if original then begin
  let io=O.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={O.o=stdout;e=stderr}in let all=weak io::weak out::roots in
  script_weak_handles:=(fun()->Array.of_list(List.map(fun check->check())all));
  O.run_script io src ~stdin out
 end else begin
  let io=N.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={N.o=stdout;e=stderr}in let all=weak io::weak out::roots in
  script_weak_handles:=(fun()->Array.of_list(List.map(fun check->check())all));
  N.run_script io src ~stdin out
 end
let script_weak_sample original pending finish=
 script_weak_seen:=[];let promise=script_weak_construct original pending in
 let wake=Option.get !script_weak_wake in script_weak_wake:=None;
 T.events:=[];Gc.full_major();Gc.full_major();let waiting=(!script_weak_handles)()in
 if pending then(if finish then Lwt.wakeup wake()else Lwt.cancel promise);
 Gc.full_major();Gc.full_major();let terminal=(!script_weak_handles)()in
 ignore(Sys.opaque_identity promise);ignore(Sys.opaque_identity wake);
 T.force_parse_none:=false;List.rev !script_weak_seen,waiting,terminal,channel_state promise
let ()=
 List.iter(fun(pending,finish)->
  let before=script_weak_sample true pending finish and after=script_weak_sample false pending finish in
  let rows,waiting,terminal,result=before in
  let empty=Array.make 6 false in
  let callback=Array.make 6(Sys.backend_type=Sys.Bytecode)in
  if rows<>[callback]||waiting<>empty||terminal<>empty then failwith"raw syntax-reporter Weak oracle lost backend sensitivity";
  if (not pending||finish)&&result<>`Return 2 then failwith"raw syntax reporter did not complete with status two";
  if before<>after then begin
   let show(rows,waiting,terminal,_)=let flags a=String.concat"/"(Array.to_list(Array.map string_of_bool a))in
    String.concat","(List.map flags rows)^" waiting="^flags waiting^" terminal="^flags terminal in
   Printf.eprintf"script report lifetime raw=%s Source=%s\n%!"(show before)(show after);failwith"script report source/IO/input/output literal lifetimes changed"end
 )[false,true;true,true;true,false];
 Printf.printf"PASS: forced native-parser None follows actual public syntax reporter/map/cancel with raw IO/source/input/output Weak lifetimes.\n"
let test_operand_sample original behavior at mutate=
 T.reset ?at();mode:=behavior;selected:="test expand";Queue.clear delayed;
 let text=Bytes.to_string(Bytes.of_string"A\004?\003x\005B")in
 let value={Shell_fields.marked_text=text;marked_unquoted=false;marked_literal=false;marked_at=false}in
 let expand ~split word=T.record"test flags"[string_of_bool split;word];response"test expand"[](fun()->value)in
 T.conversion_hook:=(fun name _->if mutate&&name="pattern"then Obj.set_field(Obj.repr value)0(Obj.repr"CHANGED"));
 let result=try`Promise((if original then RO.test_callback else RN.test_callback)expand"BORROWED WORD")with error->`Thrown(normalize error)in
 let snapshot()=(match result with`Promise promise->channel_state promise|`Thrown error->`Thrown error),List.rev !T.events in
 let barriers=ref[snapshot()]in
 while not(Queue.is_empty delayed)do(Queue.take delayed)();barriers:=snapshot()::!barriers done;
 T.fault:=None;
 (match result with`Promise promise when Lwt.is_sleeping promise->Lwt.cancel promise;barriers:=snapshot()::!barriers|_->());
 T.conversion_hook:=(fun _ _->());List.rev !barriers
let ()=
 List.iter(fun mutate->for behavior=0 to 5 do for at= -1 to 5 do
  let at=if at<0 then None else Some at in
  let before=test_operand_sample true behavior at mutate and after=test_operand_sample false behavior at mutate in
  incr checks;if before<>after then failwith"test operand flags/record snapshot/conversion order/map/fault phase changed"
 done done)[false;true];
 Printf.printf"PASS: test operands preserve false split, borrowed marked text snapshot, pattern-before-display and protected map invocation/deferred faults.\n"
let test_weak_handles=ref(fun()->[||])
let test_weak_seen=ref[]
let test_weak_construct original=
 T.reset();
 let weak value=let cell=Weak.create 1 in Weak.set cell 0(Some value);fun()->Weak.check cell 0 in
 let text=Bytes.to_string(Bytes.of_string"A\004?\003x\005B")and word=Bytes.to_string(Bytes.of_string"BORROWED WORD")and marker=ref"PROVIDER"in
 let value={Shell_fields.marked_text=text;marked_unquoted=false;marked_literal=false;marked_at=false}in
 let expand ~split:_ _=ignore(Sys.opaque_identity marker);Lwt.return value in
 let roots=[weak value;weak text;weak word;weak expand;weak marker]in
 test_weak_handles:=(fun()->Array.of_list(List.map(fun check->check())roots));
 T.conversion_hook:=(fun name _->Gc.full_major();Gc.full_major();test_weak_seen:=(name,(!test_weak_handles)())::!test_weak_seen);
 if original then RO.test_callback expand word else RN.test_callback expand word
let test_weak_sample original=
 test_weak_seen:=[];let promise=test_weak_construct original in
 T.conversion_hook:=(fun _ _->());T.events:=[];
 Gc.full_major();Gc.full_major();let after=(!test_weak_handles)()in
 ignore(Sys.opaque_identity promise);List.rev !test_weak_seen,after,channel_state promise
let ()=
 let before=test_weak_sample true and after=test_weak_sample false in
 if before<>after then begin
  let show(rows,terminal,_)=let flags a=String.concat"/"(Array.to_list(Array.map string_of_bool a))in
   String.concat","(List.map(fun(name,row)->name^":"^flags row)rows)^" terminal="^flags terminal in
  Printf.eprintf"test operand lifetime raw=%s Source=%s\n%!"(show before)(show after);failwith"test operand provider/marked-record/text snapshot lifetime changed"end;
 let rows,terminal,_=before in
 let expected=[|Sys.backend_type=Sys.Bytecode;true;false;false;false|]in
 if List.exists(fun(_,row)->row<>expected)rows||Array.exists Fun.id terminal then failwith"raw test conversion Weak oracle lost backend sensitivity";
 if List.map fst rows<>["pattern";"display"]then failwith"raw tuple projection ordering probe lost sensitivity";
 Printf.printf"PASS: genuine-tail test operand conversion callbacks retain the same marked record/text/provider objects on each backend.\n"

let ()=Printf.printf"PASS: final total %d exact differential comparisons.\n" !checks

(* A genuine public caller must not retain a consumed source through the
   independently migrated lexer facade. Observe the actual lexer completion
   and parser entry, rather than only the eventual error/output callback. *)
let entry_source=Weak.create 1
let entry_observations=ref[]
let[@inline never] invoke_entry_source original=
 T.reset();T.force_parse_none:=false;
 T.hook:=(fun name->if name="lex done"||name="parse"then begin
  Gc.full_major();Gc.full_major();entry_observations:=(name,Weak.check entry_source 0)::!entry_observations end);
 let text=String.make 65536 ' 'in
 Weak.set entry_source 0(Some text);
 if original then
  let io=O.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  O.run_script io text~stdin:(fun()->Lwt.return""){O.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}
 else
  let io=N.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  N.run_script io text~stdin:(fun()->Lwt.return""){N.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}
let ()=
 let saved= !T.force_parse_none in
 Fun.protect~finally:(fun()->T.force_parse_none:=saved;T.reset())(fun()->
  let observe original=entry_observations:=[];
   let promise=invoke_entry_source original in
   (match Lwt.state promise with Lwt.Return 0->()|_->failwith"entry source fixture did not complete normally");
   List.rev !entry_observations in
  let old=observe true and fresh=observe false in
  if old<>fresh then failwith"script preparation retained consumed source through lexical materialization";
  let retained=match Sys.backend_type with Sys.Native->false|Sys.Bytecode->true|Sys.Other _->failwith"unsupported entry source backend"in
  if old<>["lex done",retained;"parse",retained]then failwith"entry source lifetime witness lost backend sensitivity";
  Printf.printf"PASS: actual lexer completion/parser entry preserve native source release and bytecode caller retention.\n%!")
