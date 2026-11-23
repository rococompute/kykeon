(* Unwrapped original lost-request fold and its remaining continuation.
   Deliberately no outer Lwt.catch: invocation throws and failed promises differ. *)
open Lwt.Infix
module P=Pinbox_wait
module A=Pinbox_wait_adapter
exception Fault of string
let checked=ref 0
let json:Pinbox.json=Pinbox.Obj["id",Pinbox.Str "request-id"]
let inbox:Pinbox_config.inbox={host="host";addr="127.0.0.1";port=80;token="token"}
type mode=Return|Throw|Fail|Delay|Delay_fail
let show=function Fault message->message|exn->Printexc.to_string exn
let run ?fault ?(miss_first=false) original json_mode remember_mode warning_mode description_mode=
 let events=ref [] and serial=ref 0 and requests=ref 0 and outputs=ref 0 in
 let emit name args=events:=(name,args)::!events;let i= !serial in incr serial;
  if fault=Some i then raise(Fault name)in
 let perform name mode value=match mode with
 |Return->Lwt.return value|Throw->raise(Fault(name^" throw"))|Fail->Lwt.fail(Fault(name^" fail"))
 |Delay->Lwt.pause()>|=fun()->emit(name^" completion")[];value
 |Delay_fail->Lwt.pause()>>=fun()->emit(name^" completion")[];Lwt.fail(Fault(name^" fail"))in
 let native={Pinbox.wait_native with
  P.text=(fun field value->emit "text"[field];Pinbox.text field value);
  description=(fun _->emit "description"[];"description\n")}in
 let ops:(Pinbox_config.inbox,Pinbox.json,float)A.operations={
  A.clock=(fun()->assert false);seen=(fun()->assert false);
  json=(fun _ timeout meth path body->emit "json"[string_of_bool(timeout=None);meth;path;body];incr requests;
   perform "json" json_mode(if miss_first && !requests=1 then Error "missing"else Ok json));
  remember=(fun id->emit "remember"[id];perform "remember" remember_mode());
  out=(fun text->emit "out"[text];incr outputs;perform "out"(if !outputs=1 then warning_mode else description_mode)());
 }in
 let original_helper()=
  (* The callback body and map are exactly the original fold's None branch. *)
  Lwt_list.fold_left_s(fun found value->match found with
   |Some _->Lwt.return found
   |None->ops.json inbox None "GET"("/v1/request/"^native.P.text "id"value)""
      >|=function Ok value->Some value|Error _->None)None[json;json]
  >>=function
  |None->assert false
  |Some value->ops.remember(native.P.text "id"value)>>=fun()->
    ops.out("request "^native.P.text "id"value^" was taken for you before, but this machine never got it (a restart, or a dropped connection): it is still open, and yours to answer.\n")>>=fun()->
    ops.out(native.P.description value)>|=fun()->0 in
 let invoked=try `Promise(if original then original_helper()else
  A.run_from_with native ops(fun message->Failure message)(P.Wait_seek(inbox,0.,0.,[json;json],None)))with exn->`Throw(show exn)in
 let result=match invoked with `Throw message->`Throw message|`Promise promise->
  `Promise(try `Value(Lwt_main.run promise)with exn->`Error(show exn))in
 result,List.rev !events
let compare ?fault ?miss_first j r w d=
 let expected=run ?fault ?miss_first true j r w d in let actual=run ?fault ?miss_first false j r w d in
 incr checked;if expected<>actual then begin
  let dump(result,events)=Printf.eprintf "phase %s\n"(match result with `Throw m->"throw:"^m|`Promise(`Error m)->"failed:"^m|`Promise(`Value n)->string_of_int n);
   List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map(Printf.sprintf "%S")args)))events in
  Printf.eprintf "wait phase mismatch #%d\n" !checked;dump expected;dump actual;failwith "wait phases differ"end
let ()=
 let modes=[Return;Throw;Fail;Delay;Delay_fail]in
 List.iter(fun miss_first->List.iter(fun j->List.iter(fun r->List.iter(fun w->List.iter(fun d->
  compare ~miss_first j r w d;
  let _,events=run ~miss_first true j r w d in
  for fault=0 to List.length events do compare ~fault ~miss_first j r w d done
 )modes)modes)modes)modes)[false;true];
 (* These assertions ensure the phase audit cannot silently merge exceptions. *)
 let phase original j r w d=fst(run original j r w d)in
 List.iter(fun original->
  (match phase original Throw Return Return Return with `Promise(`Error _)->()|_->failwith "fold invocation is not protected");
  (match phase original Return Throw Return Return with `Throw _->()|_->failwith "remember newly protected");
  (match phase original Return Return Throw Return with `Throw _->()|_->failwith "output newly protected");
  (match phase original Delay Throw Return Return with `Promise(`Error _)->()|_->failwith "delayed failure phase changed")
 )[true;false];
 Printf.printf "PASS: %d unwrapped inbox recovery fold/remember/output invocation and promise phase comparisons match original OCaml.\n" !checked
