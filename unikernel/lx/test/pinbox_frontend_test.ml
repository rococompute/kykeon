module O=Ocaml_pinbox_frontend_reference
module A=Pinbox_frontend_adapter
module P=Pinbox_frontend
let checked=ref 0
let events=ref []
let serial=ref 0
let fault=ref None
let fault_failed=ref false
let emit name args=events:=(name,args)::!events;let index= !serial in incr serial;
 if !fault=Some index then if !fault_failed then raise(O.Failed name)else raise(O.Fault name)
type mode=Value|Throw_failed|Throw_other|Reject_failed|Reject_other|Later|Later_failed|Later_other|Pending
let selected=ref []
let calls=ref 0
let wakes:(unit->unit)list ref=ref []
let expected_args:string list option ref=ref None
let expected_usage:string option ref=ref None
let inbox=ref(ref 17)
let on_configuration=ref(fun()->())
let invoke name args value=
 emit name args;let index= !calls in incr calls;
 let mode=try List.nth !selected index with _->Value in
 match mode with
 |Value->Lwt.return(value())|Throw_failed->raise(O.Failed name)|Throw_other->raise(O.Fault name)
 |Reject_failed->Lwt.fail(O.Failed name)|Reject_other->Lwt.fail(O.Fault name)
 |Later|Later_failed|Later_other|Pending->let promise,wake=Lwt.task()in
   Lwt.on_cancel promise(fun()->emit "cancel"[string_of_int index]);
   if mode<>Pending then wakes:= !wakes@[fun()->if Lwt.is_sleeping promise then begin
    let completion=try emit "complete"[name];match mode with
     |Later->Ok(value())|Later_failed->Error(O.Failed name)|_->Error(O.Fault name)
     with error->Error error in
    (* Only the fake native completion is protected here; Source continuations
       run outside this try, through the runtime's own bind/map callbacks. *)
    match completion with Ok value->Lwt.wakeup wake value|Error error->Lwt.wakeup_exn wake error end];promise
let configure()=invoke "configure"[](fun()-> !on_configuration();!inbox)
let out text=emit "out identity"[string_of_bool(Option.fold ~none:false ~some:(fun original->original==text)!expected_usage)];invoke "out"[text](fun()->())
let backend name node args=
 let original=Option.get !expected_args in
 let expected=if name="wait"then List.tl original else original in
 emit(name^" factory")[string_of_bool(node== !inbox);string_of_bool(args==expected)];
 invoke name args(fun()->37)
let err text=invoke "err"[text](fun()->())
let old_ops: int ref O.operations={O.configure;out;wait=backend"wait";command=backend"command";err}
let new_ops: int ref A.operations={A.configure;out;wait=backend"wait";command=backend"command";err;caught=O.CP.caught;
 classify=(function O.Failed message->P.Frontend_failed message|error->P.Frontend_other error)}
let show=function O.Failed text->"failed:"^text|O.Fault text->"fault:"^text|exn->Printexc.to_string exn
let state promise=match Lwt.state promise with Lwt.Return value->`Value value|Lwt.Fail exn->`Fail(show exn)|Lwt.Sleep->`Sleep
let run ?at ?(failed=false) ?(modes=[]) ?(mutate_wait=false) original usage args=
 let args=if mutate_wait then List.map(fun text->Bytes.to_string(Bytes.of_string text))args else args in
 let old_hook= !Lwt.async_exception_hook in let async_errors=ref []in Lwt.async_exception_hook:=(fun exn->async_errors:=show exn::!async_errors);
 events:=[];serial:=0;fault:=at;fault_failed:=failed;selected:=modes;calls:=0;wakes:=[];expected_args:=Some args;expected_usage:=Some usage;inbox:=ref 17;
 on_configuration:=(if mutate_wait then(fun()->Bytes.blit_string "wait"0(Bytes.unsafe_of_string(List.hd args))0 4)else(fun()->()));
 let invoked=try `Promise(if original then O.run_with old_ops usage args else A.run_with new_ops usage args)with exn->`Throw(show exn)in
 let snapshot()=(match invoked with `Throw error->`Throw error|`Promise promise->`Promise(state promise)),List.rev !events in
 let before=snapshot()in
 let rec wake()=match !wakes with []->()|next::rest->wakes:=rest;(try next()with exn->async_errors:=show exn::!async_errors);wake()in
 wake();let after=snapshot()in
 (match invoked with `Promise promise when Lwt.is_sleeping promise->Lwt.cancel promise|_->());let cancelled=snapshot()in
 expected_args:=None;expected_usage:=None;on_configuration:=(fun()->());Lwt.async_exception_hook:=old_hook;before,after,cancelled,List.rev !async_errors
let compare ?at ?failed ?modes ?mutate_wait usage args=
 let expected=run ?at ?failed ?modes ?mutate_wait true usage args in let actual=run ?at ?failed ?modes ?mutate_wait false usage args in incr checked;
 if expected<>actual then begin Printf.eprintf "frontend mismatch #%d\n" !checked;
 let dump(a,b,c,errors)=let one(status,entries)=Printf.eprintf"status %s\n"(match status with `Throw e->"throw:"^e|`Promise(`Fail e)->"fail:"^e|`Promise `Sleep->"sleep"|`Promise(`Value n)->"value:"^string_of_int n);
 List.iter(fun(name,args)->Printf.eprintf"%s %s\n"name(String.concat","(List.map(Printf.sprintf"%S")args)))entries in one a;one b;one c;List.iter(Printf.eprintf"async %s\n")errors in dump expected;dump actual;failwith"frontend differs"end
let inspect ?modes usage args=
 compare ?modes usage args;let _,_,(_,entries),_=run ?modes true usage args in
 for at=0 to List.length entries do compare ~at ?modes usage args;compare ~at ~failed:true ?modes usage args done
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let[@inline never] prepare_lifetime original stage help=
 events:=[];serial:=0;fault:=None;selected:=(if stage=0 then[Pending]else[Value;Pending]);calls:=0;wakes:=[];inbox:=ref 17;
 let usage=Bytes.to_string(Bytes.make 2048 'u')in
 let args=if help then List.init 1(fun _->Bytes.to_string(Bytes.of_string"--help"))else
  List.init 2(fun i->if i=0 then Bytes.to_string(Bytes.of_string"status")else Bytes.to_string(Bytes.make 2048 'x'))in
 let wa=weak args and wu=weak usage in expected_args:=Some args;expected_usage:=Some usage;
 let promise=if original then O.run_with old_ops usage args else A.run_with new_ops usage args in
 events:=[];expected_args:=None;expected_usage:=None;wa,wu,promise
let lifetime_check()=
 List.iter(fun(stage,help)->let oa,ou,op=prepare_lifetime true stage help and na,nu,np=prepare_lifetime false stage help in
 Gc.full_major();Gc.full_major();let expected=not help&&stage=0,false in
 if(oa(),ou())<>expected then failwith"original frontend lifetime probe lost sensitivity";
 if(na(),nu())<>expected then failwith"Source frontend retains consumed arguments/usage";
 Lwt.cancel op;Lwt.cancel np;Gc.full_major();Gc.full_major();
 if oa()||ou()||na()||nu()then failwith"frontend retains data after cancellation";
 ignore(Sys.opaque_identity op);ignore(Sys.opaque_identity np)
 )[0,false;1,false;0,true];
 Printf.printf"PASS: 3 frontend configuration/backend/help pending-cancelled argument/usage Weak lifetimes match original.\n"
let canonical_report_check()=
 let newline=Pinbox_command.newline in
 let saved=Bytes.to_string(Bytes.of_string newline)in
 Fun.protect ~finally:(fun()->Bytes.blit_string saved 0(Bytes.unsafe_of_string newline)0(String.length saved))
 (fun()->Bytes.set(Bytes.unsafe_of_string newline)0 'X';
  let captured=ref ""in
  let context:Cmd.ctx={cwd="/";env=[];out=(fun _->raise(Pinbox.Failed "problem"));
   err=(fun text->captured:=text;Lwt.return_unit);stdin=(fun()->assert false);piped=false;
   run=(fun _ ~stdin:_ ~out:_->assert false)}in
  let expected,status=Pinbox_command.caught "problem"in
  let actual=Lwt_main.run(Pinbox.run context["--help"])in
  if actual<>status|| !captured<>expected then failwith "public frontend report lost canonical newline alias");
 Printf.printf "PASS: public frontend reporting preserves the canonical checked formatter's newline alias.\n"
let phase_check()=
 List.iter(fun original->
  let before,_,_,_=run ~modes:[Throw_failed;Throw_other]original "usage"["status"]in
  (match fst before with `Throw "fault:err"->()|_->failwith "immediate error callback was newly protected");
  let _,after,_,_=run ~modes:[Later_failed;Throw_other]original "usage"["status"]in
  (match fst after with `Promise(`Fail "fault:err")->()|_->failwith "deferred error callback phase changed");
  List.iter(fun delayed->
   let error=O.Fault "physical-unhandled"in
   let promise,wake=Lwt.task()in
   let configure()=if delayed then promise else raise error in
   let result=if original then O.run_with {old_ops with O.configure} "usage"["status"]
    else A.run_with {new_ops with A.configure} "usage"["status"]in
   if delayed then Lwt.wakeup_exn wake error;
   match Lwt.state result with Lwt.Fail found when found==error->()|_->failwith "unhandled exception identity changed"
  )[false;true]
 )[true;false];
 Printf.printf "PASS: frontend error callbacks stay outside catch and unhandled exceptions retain identity.\n"
let ()=
 canonical_report_check();
 phase_check();
 lifetime_check();
 let usage="test usage\n"in
 let corpus=[[];["-h"];["--help"];["help"];["wait"];["wait";"3"];["status"];["unknown";"operand"];["help";"extra"];[""];["waix"]]in
 List.iter(inspect usage)corpus;
 (* Selection must read the borrowed word after configuration, rather than
    caching a backend choice while the configuration read is pending. *)
 List.iter(fun modes->compare ~mutate_wait:true ~modes usage["xxxx";"3"])[[Value];[Later]];
 let modes=[Value;Throw_failed;Throw_other;Reject_failed;Reject_other;Later;Later_failed;Later_other;Pending]in
 List.iter(fun first->List.iter(fun second->List.iter(fun args->inspect ~modes:[first;second]usage args)corpus)modes)modes;
 (* Reporting failures must never re-enter the outer report handler. *)
 List.iter(fun first->List.iter(fun report->compare ~modes:[first;report]usage["status"])modes)
 [Throw_failed;Reject_failed;Later_failed];
 let huge=Bytes.to_string(Bytes.make(8*1024*1024)'q')in
 compare usage[huge];compare usage[huge;"arg"];compare usage["wait";huge];
 let original=[huge;"arg"]in let before=Gc.allocated_bytes()in
 (match P.after_configure original(ref 1)with P.Frontend_command(_,borrowed)when borrowed==original->()|_->failwith"nonwait arguments copied");
 if Gc.allocated_bytes()-.before>65536. then failwith"frontend selection copied a long command suffix";
 Printf.printf"PASS: %d frontend stage/order/identity/phase/cancellation/fault comparisons match original OCaml.\n" !checked
