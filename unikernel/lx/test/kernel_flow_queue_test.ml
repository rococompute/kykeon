module N=Kernel_flow_native
module O=Ocaml_kernel_flow_reference
module P=Kernel_flow_bindings
module OO=Ocaml_kernel_flow_observed_reference
module PP=Kernel_flow_observed_bindings
module T=Kernel_flow_trace
exception Token
let checks=ref 0
let pending:(unit->unit)Queue.t=Queue.create()
let fail error=match error with T.Harness_failure _->raise error|Assert_failure _->"assert",false|_->Printexc.to_string error,error==Token
let state promise=match Lwt.state promise with Lwt.Return()->`Return|Lwt.Sleep->`Sleep|Lwt.Fail error->`Fail(fail error)
let socket queue:N.sock={domain=2;stype=1;flow=None;connecting=false;rx=Buffer.create 1;eof=false;serr=0;lport=0;peer=None;udpq=Queue.create();wq=queue;sgen=0}
let returned kind name value=
 T.record name[];match kind with
 |0|6->Lwt.return(value())|1->raise Token|2->Lwt.fail Token
 |kind->let promise,resolver=Lwt.task()in Lwt.on_cancel promise(fun()->T.record("cancel "^name)[]);
  if kind<>5 then Queue.add(fun()->if Lwt.is_sleeping promise then
   let result=try T.record("complete "^name)[];if kind=4 then Error Token else Ok(value())with error->Error error in
   match result with Ok result->Lwt.wakeup resolver result|Error error->Lwt.wakeup_exn resolver error)pending;promise
let initial_queue kind=
 if kind=0 then Lwt.return_unit else if kind=1 then Lwt.fail Token else
 let promise,resolver=Lwt.task()in Lwt.on_cancel promise(fun()->T.record "cancel queue"[]);
 if kind=2||kind=3 then Queue.add(fun()->if Lwt.is_sleeping promise then
  let result=try T.record "complete queue"[];if kind=3 then Error Token else Ok()with error->Error error in
  match result with Ok()->Lwt.wakeup resolver()|Error error->Lwt.wakeup_exn resolver error)pending;
 if kind=5 then Lwt.cancel promise;promise
let case ?at observed original queue_mode write_mode mutation flow_present cancel=
 T.observing:=true;T.events:=[];T.serial:=0;T.fault:=None;T.expected_close:=None;T.last_bind:=None;T.last_map:=None;Queue.clear pending;
 let errors=ref[]in let old_hook= !Lwt.async_exception_hook in Lwt.async_exception_hook:=(fun error->errors:=fail error:: !errors);
 let prior=initial_queue queue_mode in let s=socket prior in
 let data=Bytes.to_string(Bytes.of_string "borrowed data")in
 let sentinel,_=Lwt.task()in let complete_count=ref 0 and written=ref[]in
 let flow number:Net.flow={read=(fun()->Lwt.return `Eof);close=(fun()->Lwt.return_unit);
  write=(fun supplied->T.record "write alias"[string_of_bool(supplied==data)];written:=number:: !written;
   returned write_mode("write"^string_of_int number)(fun()->if write_mode=6 then Error "error payload"else Ok()))}in
 let first=flow 1 and second=flow 2 in if flow_present then s.flow<-Some first;
 let invoke data complete=if observed then(if original then OO.queue_write s data complete else PP.queue_write s data complete)
  else if original then O.queue_write s data complete else P.queue_write s data complete in
 let nested=ref false in
 let complete success=T.record "complete"[string_of_bool success];incr complete_count;
  (match mutation with 1->raise Token|2->s.wq<-sentinel|3->s.flow<-None
   |4 when not !nested->nested:=true;invoke data(fun answer->T.record "nested complete"[string_of_bool answer])
   |_->())in
 T.fault:=at;
 let call=Lwt.with_value T.key(Some 41)(fun()->try invoke data complete;`Returned with error->`Thrown(fail error))in
 let snapshot()=call,state s.wq,state prior,state sentinel,List.rev !written,!complete_count,
  s.wq==prior,s.wq==sentinel,Option.fold~none:false~some:(fun promise->promise==Obj.repr s.wq)!T.last_bind,
  List.rev !T.events,List.rev !errors in
 let snapshots=ref[snapshot()]in
 (* The second write captures the currently selected flow, not whichever flow
    exists by the time an earlier queue/write promise completes. *)
 if mutation=5 then begin s.flow<-Some second;(try Lwt.with_value T.key(Some 42)(fun()->invoke data complete)with error->errors:=fail error:: !errors);s.flow<-None;snapshots:=snapshot():: !snapshots end;
 Lwt.with_value T.key(Some 99)(fun()->while not(Queue.is_empty pending)do let resolve=Queue.take pending in
  (try resolve()with error->errors:=fail error:: !errors);snapshots:=snapshot():: !snapshots done);
 if cancel then begin Lwt.with_value T.key(Some 73)(fun()->Lwt.cancel s.wq);snapshots:=snapshot():: !snapshots end;
 Lwt.async_exception_hook:=old_hook;T.last_bind:=None;T.last_map:=None;List.rev !snapshots
let compare ?at observed queue_mode write_mode mutation present cancel=
 let old=case ?at observed true queue_mode write_mode mutation present cancel and fresh=case ?at observed false queue_mode write_mode mutation present cancel in
 incr checks;if old<>fresh then begin
 Printf.eprintf "queue mismatch observed%b prior%d write%d mutation%d flow%b cancel%b fault%s\n"observed queue_mode write_mode mutation present cancel(match at with None->"none"|Some n->string_of_int n);
 let dump label values=Printf.eprintf "%s\n"label;List.iter(fun(_,status,_,_,writes,count,prior,sentinel,bound,events,_)->
  Printf.eprintf "state%s writes%s count%d prior%b sentinel%b bound%b\n"(match status with`Return->"return"|`Sleep->"sleep"|_->"fail")(String.concat","(List.map string_of_int writes))count prior sentinel bound;
  List.iter(fun(n,args,ctx)->Printf.eprintf "%s [%s] ctx%s\n"n(String.concat","args)(Option.fold~none:"none"~some:string_of_int ctx))events)values in
 dump "old"old;dump "Source"fresh;failwith "queue control/publication/fault/phase differs"end;
 let _,_,_,_,_,_,_,_,_,events,_=List.hd(List.rev old)in List.length events
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let[@inline never] prepare_lifetime original stage=
 let prior,wake=Lwt.task()and writing,_=Lwt.task()in
 let data=Bytes.to_string(Bytes.make 2048 'd')and marker=Bytes.create 2048 in
 let complete _=ignore(Sys.opaque_identity marker)in
 let flow:Net.flow={read=(fun()->Lwt.return `Eof);close=(fun()->Lwt.return_unit);write=(fun _->writing)}in
 let s=socket prior in s.flow<-Some flow;
 let ws=weak s and wf=weak flow and wd=weak data and wc=weak complete in
 if stage=1 then Lwt.wakeup wake();
 (if original then O.queue_write s data complete else P.queue_write s data complete);
 let result=s.wq in ws,wf,wd,wc,prior,writing,result
let lifetime()=
 T.observing:=false;T.last_bind:=None;T.last_map:=None;T.expected_close:=None;
 for stage=0 to 1 do
  let os,ofl,od,oc,oq,ow,op=prepare_lifetime true stage and ns,nf,nd,nc,nq,nw,np=prepare_lifetime false stage in
  Gc.full_major();Gc.full_major();let old=os(),ofl(),od(),oc()and fresh=ns(),nf(),nd(),nc()in
  let expected=false,stage=0,stage=0,true in
  if old<>expected then failwith "original queue lifetime probe lost sensitivity";
  if fresh<>expected then begin let a,b,c,d=fresh in Printf.eprintf "queue lifetime%d new%b/%b/%b/%b\n"stage a b c d;failwith "queue retains socket/consumed flow/data or loses completion"end;
  Lwt.cancel op;Lwt.cancel np;Gc.full_major();Gc.full_major();
  if os()||ofl()||od()||oc()||ns()||nf()||nd()||nc()then failwith "queue retains data after cancel";
  List.iter(fun p->ignore(Sys.opaque_identity p))[oq;op;nq;np];ignore(Sys.opaque_identity ow);ignore(Sys.opaque_identity nw)
 done;T.observing:=true;
 Printf.printf "PASS: actual queue pending/cancelled socket/flow/data/complete Weak lifetimes match frozen closure.\n%!"
let[@inline never] callback_liveness original error_result=
 let ws=Weak.create 1 and wf=Weak.create 1 and wd=Weak.create 1 and we=Weak.create 1 in
 let observed=ref[]in
 let see phase=Gc.full_major();Gc.full_major();observed:=(phase,Weak.check ws 0,Weak.check wf 0,Weak.check wd 0,Weak.check we 0):: !observed in
 let data=Bytes.to_string(Bytes.make 4096 'd')in Weak.set wd 0(Some data);
 let write supplied=ignore(Sys.opaque_identity(String.length supplied));see "write";
  if error_result then let error=Bytes.to_string(Bytes.make 65536 'e')in Weak.set we 0(Some error);Lwt.return(Error error)
  else Lwt.return(Ok())in
 let flow:Net.flow={read=(fun()->Lwt.return `Eof);write;close=(fun()->Lwt.return_unit)}in
 let socket=socket Lwt.return_unit in socket.flow<-Some flow;Weak.set ws 0(Some socket);Weak.set wf 0(Some flow);
 let complete success=ignore(Sys.opaque_identity success);see "complete"in
 (if original then O.queue_write socket data complete else P.queue_write socket data complete);
 List.rev !observed
let callback_contracts()=
 T.observing:=false;T.last_bind:=None;T.last_map:=None;
 List.iter(fun error_result->let old=callback_liveness true error_result and fresh=callback_liveness false error_result in
  if old<>fresh then begin
   List.iter(fun(label,items)->List.iter(fun(phase,s,f,d,e)->Printf.eprintf "%s %s socket%b flow%b data%b error%b\n"label phase s f d e)items)["old",old;"Source",fresh];
   failwith "queue callback object liveness changed"end
 )[false;true];T.observing:=true;
 Printf.printf "PASS: actual write/complete callback socket/flow/data/error-payload Weak observations match original.\n%!"
let ()=
 lifetime();callback_contracts();
 for prior=0 to 5 do for write=0 to 6 do for mutation=0 to 5 do List.iter(fun present->List.iter(fun cancel->
  ignore(compare false prior write mutation present cancel);
  let amount=compare true prior write mutation present cancel in
  for at=0 to amount do ignore(compare ~at true prior write mutation present cancel)done
 )[false;true])[false;true]done done done;
 Printf.printf "PASS: %d raw/actual-production write queue result/alias/publication/reentrancy/context/fault/cancel comparisons match.\n%!" !checks

let () =
 let key = Lwt.new_key () in
 let payload = Bytes.to_string (Bytes.make 4096 'f') in
 let trace run =
  let before, wake_before = Lwt.task () in
  let written, wake_written = Lwt.task () in
  let published = ref None and stages = ref [] in
  let socket = ref 31 and flow = ref 29 in
  let note name = stages := (name,Lwt.get key) :: !stages in
  let check_socket actual = if actual != socket then failwith "queue copied borrowed socket" in
  let select actual = check_socket actual; note "flow"; Some flow in
  let current actual = check_socket actual; note "current"; before in
  let publish actual pending = check_socket actual; note "publish"; published := Some pending in
  let write actual text =
   if actual != flow || text != payload then failwith "queue copied borrowed flow or write text";
   note "write"; written
  in
  let complete success = if not success then failwith "queue lost Ok result";note "complete" in
  Lwt.with_value key (Some 19) (fun () -> run select current publish write socket payload complete);
  let pending = Option.get !published in
  if not (Lwt.is_sleeping pending) then failwith "queue published a settled bind";
  Lwt.with_value key (Some 31) (fun () -> Lwt.wakeup wake_before ());
  if not (Lwt.is_sleeping pending) then failwith "queued write settled before its provider";
  Lwt.with_value key (Some 47) (fun () -> Lwt.wakeup wake_written (Ok ()));
  Lwt.state pending,List.rev !stages
 in
 let old = trace (fun queue_flow queue_current queue_publish flow_write ->
  Kernel_flow_adapter.queue_write {queue_flow;queue_current;queue_publish;flow_write;no_flow=(fun () -> assert false)}) in
 let fresh = trace (fun queue_flow queue_current queue_publish flow_write ->
  Kernel_flow_runtime.queue_write Kernel_flow_runtime.native_operators
    {queue_flow;queue_current;queue_publish;flow_write;no_flow=(fun () -> assert false)}) in
 if old <> fresh then failwith "byte-exact frozen queue timing or saved context changed";
 print_endline "PASS: byte-exact frozen queue stage, socket/flow/buffer aliases and saved Lwt context."
