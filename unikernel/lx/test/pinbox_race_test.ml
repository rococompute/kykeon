(* Original call expression with individual scalar/sleep/exchange primitives
   injected. No catch surrounds call invocation. *)
open Lwt.Infix
module A=Pinbox_protocol_adapter
module P=Pinbox_protocol
exception Fault of string
let checked=ref 0
type mode=Return|Throw|Fail|Delay|Delay_fail|Pending
let show=function Fault m->"fault:"^m|Failure m->"failure:"^m|Lwt.Canceled->"canceled"|exn->Printexc.to_string exn
let run ?fault original timeout sleep_mode exchange_mode wake=
 let events=ref [] and serial=ref 0 and cleanup=ref false in
 let sleep_wake=ref None and exchange_wake=ref None in
 let cancelers=ref [] and tied=ref [] in
 let observe name args=if not !cleanup then events:=(name,args)::!events in
 let emit name args=if not !cleanup then begin events:=(name,args)::!events;let i= !serial in incr serial;
  if fault=Some i then raise(Fault name)end in
 let attach name promise=
  Lwt.on_cancel promise(fun()->observe("cancel "^name)[]);
  cancelers:=(fun()->Lwt.cancel promise)::!cancelers;promise in
 let perform name mode value on_pending=match mode with
 |Return->Lwt.return value|Throw->raise(Fault(name^" throw"))|Fail->Lwt.fail(Fault(name^" fail"))
 |Delay->attach name(Lwt.pause()>|=fun()->emit(name^" completion")[];value)
 |Delay_fail->attach name(Lwt.pause()>>=fun()->emit(name^" completion")[];Lwt.fail(Fault(name^" fail")))
 |Pending->let promise,wakener=Lwt.task()in on_pending:=Some(fun()->if Lwt.is_sleeping promise then(observe("wake "^name)[];Lwt.wakeup_later wakener value));attach name promise in
 let native={
  P.native_duration=(fun value->emit "duration"[Int64.to_string(Int64.bits_of_float value)];A.timer_native.P.native_duration value);
  native_timeout_format=(fun value->emit "format"[];A.timer_native.P.native_timeout_format value)}in
 let ops:(int64,int*string)A.race_operations={
  A.sleep=(fun duration->emit "sleep"[Int64.to_string duration];perform "sleep"sleep_mode()sleep_wake);
  exchange=(fun()->emit "exchange"[];perform "exchange"exchange_mode(200,"response")exchange_wake);
 }in
 let failure message=Failure message in
 (* Lwt.pick randomizes already-resolved ties using a private PRNG.
    Ordered input states remain exact; each tied winner must be in that set. *)
 let pick pending=
  let resolved=List.filter_map(fun promise->match Lwt.state promise with Lwt.Return value->Some(`Value value)|Lwt.Fail exn->Some(`Error(show exn))|Lwt.Sleep->None)pending in
  let states=List.map(fun promise->match Lwt.state promise with Lwt.Return(n,s)->Printf.sprintf "return:%d:%s"n s|Lwt.Fail exn->"fail:"^show exn|Lwt.Sleep->"pending")pending in
  emit "pick"states;
  if List.length resolved>1 then tied:=resolved;
  Lwt.pick pending in
 let original_call()=
  pick[ops.exchange();
   (ops.sleep(native.P.native_duration timeout)>>=fun()->
     raise(failure("the inbox didn't answer in "^native.P.native_timeout_format timeout^"s")))]in
 let invoked=try `Promise(if original then original_call()else A.call_with ~pick native ops failure timeout)with exn->`Throw(show exn)in
 let result=match invoked with
 |`Throw message->`Throw message
 |`Promise promise->
   (match wake with
    |0->Option.iter(fun f->f())!sleep_wake
    |1->Option.iter(fun f->f())!exchange_wake
    |3->observe "cancel outer"[];Lwt.cancel promise
    |_->());
   if sleep_mode=Pending && exchange_mode=Pending && wake=2 then `Pending
   else `Promise(try `Value(Lwt_main.run promise)with exn->`Error(show exn))in
 let result=match result with
 |`Promise value when !tied<>[]->if not(List.mem value !tied)then failwith "pick winner outside resolved set";`Tie
 |value->value in
 let before=List.rev !events in cleanup:=true;List.iter(fun f->f())!cancelers;
 result,before
let compare ?fault timeout sm em wake=
 let expected=run ?fault true timeout sm em wake in let actual=run ?fault false timeout sm em wake in
 incr checked;if expected<>actual then begin
  let dump(result,events)=Printf.eprintf "phase %s\n"(match result with `Throw m->"throw:"^m|`Pending->"pending"|`Tie->"resolved tie"|`Promise(`Error m)->"failed:"^m|`Promise(`Value(n,s))->Printf.sprintf "%d:%S"n s);
   List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","args))events in
  Printf.eprintf "race mismatch #%d\n" !checked;dump expected;dump actual;failwith "race differs"end
let ()=
 let modes=[Return;Throw;Fail;Delay;Delay_fail;Pending]in
 List.iter(fun timeout->List.iter(fun sm->List.iter(fun em->List.iter(fun wake->
  compare timeout sm em wake;
  let _,events=run true timeout sm em wake in
  for fault=0 to List.length events do compare ~fault timeout sm em wake done
 )[0;1;2;3])modes)modes)[0.;-0.;0.5;30.;nan;infinity;neg_infinity;1e300;-1e300];
 List.iter(fun original->
  let result,events=run original 0. Return Return 0 in
  (match result with `Throw _->()|_->failwith "ready timer did not throw before exchange");
  if List.exists(fun(name,_)->name="exchange")events then failwith "exchange started before ready timer failure";
  let result,events=run original 0. Pending Throw 0 in
  (match result with `Throw _->()|_->failwith "exchange invocation newly caught");
  if List.exists(fun(name,_)->name="cancel sleep")events then failwith "timer newly canceled before pick"
 )[true;false];
 Printf.printf "PASS: %d inbox timer/exchange construction, result, phase, primitive-fault and loser-cancellation comparisons match original OCaml.\n" !checked
