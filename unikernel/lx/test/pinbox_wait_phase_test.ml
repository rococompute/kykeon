(* Unwrapped original lost-request fold and its remaining continuation.
   Deliberately no outer Lwt.catch: invocation throws and failed promises differ. *)
open Lwt.Infix
module P=Pinbox_wait
module A=Pinbox_wait_adapter
type implementation=Original|Frozen|Source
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
 let plan=P.Wait_seek(inbox,0.,0.,[json;json],None) in
 let invoked=try `Promise(match original with
 |Original->original_helper()
 |Frozen->A.run_from_with native ops(fun message->Failure message)plan
 |Source->let current={P.clock=ops.clock;json=ops.json;seen=ops.seen;remember=ops.remember;out=ops.out}in
   P.run_from_with native current (fun message->Failure message) plan)
 with exn->`Throw(show exn)in
 let result=match invoked with `Throw message->`Throw message|`Promise promise->
  `Promise(try `Value(Lwt_main.run promise)with exn->`Error(show exn))in
 result,List.rev !events
let compare ?fault ?miss_first j r w d=
 let expected=run ?fault ?miss_first Original j r w d
 and frozen=run ?fault ?miss_first Frozen j r w d
 and actual=run ?fault ?miss_first Source j r w d in
 incr checked;if expected<>actual || frozen<>actual then begin
  let dump(result,events)=Printf.eprintf "phase %s\n"(match result with `Throw m->"throw:"^m|`Promise(`Error m)->"failed:"^m|`Promise(`Value n)->string_of_int n);
   List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map(Printf.sprintf "%S")args)))events in
  Printf.eprintf "wait phase mismatch #%d\n" !checked;dump expected;dump frozen;dump actual;failwith "wait phases differ"end
let ()=
 let modes=[Return;Throw;Fail;Delay;Delay_fail]in
 List.iter(fun miss_first->List.iter(fun j->List.iter(fun r->List.iter(fun w->List.iter(fun d->
  compare ~miss_first j r w d;
  let _,events=run ~miss_first Original j r w d in
  for fault=0 to List.length events do compare ~fault ~miss_first j r w d done
 )modes)modes)modes)modes)[false;true];
 (* These assertions ensure the phase audit cannot silently merge exceptions. *)
 let phase original j r w d=fst(run original j r w d)in
 List.iter(fun original->
  (match phase original Throw Return Return Return with `Promise(`Error _)->()|_->failwith "fold invocation is not protected");
  (match phase original Return Throw Return Return with `Throw _->()|_->failwith "remember newly protected");
  (match phase original Return Return Throw Return with `Throw _->()|_->failwith "output newly protected");
  (match phase original Delay Throw Return Return with `Promise(`Error _)->()|_->failwith "delayed failure phase changed")
 )[Original;Frozen;Source];
 Printf.printf "PASS: %d unwrapped inbox recovery fold/remember/output invocation and promise phase comparisons match original OCaml.\n" !checked

let key=Lwt.new_key ()
let checked_run source native (ops:(_,_,_) A.operations) failure plan =
 if source then P.run_from_with native
  {P.clock=ops.clock;json=ops.json;seen=ops.seen;remember=ops.remember;out=ops.out} failure plan
 else A.run_from_with native ops failure plan

let () =
 let fault=Fault (Sys.opaque_identity "boxed lookup failure") in
 let body=Pinbox.Obj["status",Pinbox.Str "finished:test"] in
 let observe source branch mode =
  let seen=ref [] in
  let record stage=seen:=(stage,Lwt.get key):: !seen in
  let native={Pinbox.wait_native with P.text=(fun field value->
   if value!=body then failwith "wait copied the JSON payload";
   record ("text:"^field);Pinbox.text field value)} in
  let raw,wake=Lwt.task () in
  let unused _=assert false in
  let path ()=record "path";if mode=0 then raise fault else "/request" in
  let ops={A.clock=unused;seen=unused;remember=unused;out=unused;
   json=(fun actual timeout meth path text->
    if actual!=inbox || timeout<>None || meth<>"GET" || text<>"" || path<>"/request" then
      failwith "wait changed the raw request arguments";
    record "json";
    match mode with 1->raise fault|2->Lwt.fail fault|3|4|5->raw|_->Lwt.return(Ok body))} in
  let finish ()=record "next";P.Wait_done 17 in
  let plan=match branch with
   | 0 -> P.Wait_json_found(inbox,"GET",path,"",(function
     |Some value when value==body->finish ()|_->failwith "wait changed mapped request identity"))
   | 1 -> P.Wait_json_finished(inbox,"GET","/request","",(fun value->
     if not value then failwith "wait missed finished status";finish ()))
   | _ -> P.Wait_json(inbox,None,"GET","/request","",(function
     |P.Inl value when value==body->finish ()|_->failwith "wait changed unmapped response identity")) in
  let result=try `Promise(Lwt.with_value key(Some 21)(fun ()->
    checked_run source native ops (fun message->Failure message) plan))
   with raised when raised==fault->`Thrown in
  let phase ()=match result with
   | `Thrown->"thrown"
   | `Promise p->match Lwt.state p with
     |Lwt.Return 17->"ready"|Lwt.Sleep->"pending"|Lwt.Fail Lwt.Canceled->"cancelled"
     |Lwt.Fail error when error==fault->"rejected"|_->failwith "wait changed the result or exception" in
  let initial=phase (),List.rev !seen in
  if mode=3 then Lwt.with_value key(Some 33)(fun ()->Lwt.wakeup wake (Ok body))
  else if mode=4 then Lwt.with_value key(Some 33)(fun ()->Lwt.wakeup_exn wake fault)
  else if mode=5 then (match result with `Promise p->Lwt.cancel p|_->assert false);
  initial,(phase (),List.rev !seen),(match Lwt.state raw with Lwt.Fail Lwt.Canceled->true|_->false) in
 for branch=0 to 2 do
  for mode=0 to 6 do
   let old=observe false branch mode and actual=observe true branch mode in
   incr checked;
   if actual<>old then failwith "wait changed exact found/finished/plain JSON exception or callback phase"
  done
 done;
 Printf.printf "PASS: wait preserves raw JSON aliases, path invocation, boxed faults, saved Lwt scope and cancellation\n%!"

let[@inline never] borrowed_query source =
 let inbox_slot=Weak.create 1 and path_slot=Weak.create 1 in
 let raw,wake=Lwt.task () and trace=ref [] in
 let record stage =
  Gc.full_major ();Gc.full_major ();
  trace:=(stage,Weak.check inbox_slot 0,Weak.check path_slot 0,Lwt.get key):: !trace in
 let[@inline never] make_inbox () =
  let value={inbox with Pinbox_config.token=Bytes.to_string (Bytes.of_string "borrowed-token")} in
  Weak.set inbox_slot 0 (Some value);value in
 let[@inline never] make_path () =
  let borrowed=Bytes.to_string (Bytes.of_string "raw-path") in
  Weak.set path_slot 0 (Some borrowed);fun ()->record "path";borrowed in
 let unused _=assert false in
 let ops={A.clock=unused;seen=unused;remember=unused;out=unused;
  json=(fun received _ _ path _->
   (match Weak.get inbox_slot 0,Weak.get path_slot 0 with
    |Some parent,Some text when received==parent && path==text->()
    |_->failwith "wait copied the request or path handle");
   record "json";raw)} in
 let result=Lwt.with_value key(Some 47)(fun ()->
  checked_run source Pinbox.wait_native ops (fun message->Failure message)
    (P.Wait_json_found(make_inbox (),"GET",make_path (),"",fun _->record "next";P.Wait_done 0))) in
 if not (Lwt.is_sleeping result) then failwith "wait raw query is not pending";
 record "pending";
 Lwt.with_value key(Some 59)(fun ()->Lwt.wakeup wake (Ok json));
 record "settled";
 List.rev !trace

let () =
 let old=borrowed_query false and actual=borrowed_query true in
 incr checked;
 if old<>actual then begin
  let show label trace=List.iter(fun (stage,inbox,path,scope)->
   Printf.eprintf "%s %s inbox=%b path=%b scope=%s\n" label stage inbox path
    (Option.fold ~none:"none" ~some:string_of_int scope))trace in
  show "Frozen" old;show "Source" actual;
  failwith "wait changed a borrowed request Weak window"
 end;
 Printf.printf "PASS: wait request and path Weak windows match frozen through raw provider and settlement\n%!"

let () =
 let count=100001 in
 let pending=List.init count (fun _->json) in
 let native={Pinbox.wait_native with P.description=(fun _->"done")} in
 let measure source =
  let stored=ref [] and lines=ref [] in
  let unused _=assert false in
  let ops={A.clock=unused;seen=unused;json=(fun _ _ _ _ _->assert false);
   remember=(fun id->stored:=id:: !stored;Lwt.return_unit);
   out=(fun text->lines:=text:: !lines;Lwt.return_unit)} in
  Gc.full_major ();
  let before=Gc.allocated_bytes () in
  let result=checked_run source native ops (fun message->Failure message)
    (P.Wait_seek(inbox,0.,0.,pending,Some json)) in
  let allocated=Gc.allocated_bytes () -. before in
  if Lwt.state result<>Lwt.Return 0 || !stored<>["request-id"] || List.length !lines<>2 then
   failwith "wait changed the unbounded recovery scan";
  allocated in
 let frozen=measure false and source=measure true in
 if source -. frozen>4096. then failwith "wait adds per-request skip allocation";
 incr checked;
 Printf.printf "PASS: wait %d recovery skips, frozen %.0f B Source %.0f B (%d total checks)\n%!"
  count frozen source !checked
