module N=Kernel_flow_native
module O=Ocaml_kernel_flow_reference
module P=Kernel_flow_bindings
module OO=Ocaml_kernel_flow_observed_reference
module PP=Kernel_flow_observed_bindings
module T=Kernel_flow_trace
exception Token
let checks=ref 0
let mode=ref 0
let pending:(unit->unit)Queue.t=Queue.create()
let promise_state promise=match Lwt.state promise with Lwt.Return()->`Return|Lwt.Sleep->`Sleep|Lwt.Fail error->`Fail(Printexc.to_string error,error==Token)
let issue name value=
 T.record name[];
 match !mode with
 |0->Lwt.return(value())|1->raise Token|2->Lwt.fail Token
 |kind->let promise,resolver=Lwt.task()in
  Lwt.on_cancel promise(fun()->T.record("cancel "^name)[]);
  if kind<>5 then Queue.add(fun()->if Lwt.is_sleeping promise then
   let result=try T.record("complete "^name)[];if kind=4 then Error Token else Ok(value())with error->Error error in
   match result with Ok value->Lwt.wakeup resolver value|Error error->Lwt.wakeup_exn resolver error)pending;promise
let socket queue:N.sock={domain=2;stype=1;flow=None;connecting=false;rx=Buffer.create 1;eof=false;serr=0;lport=0;peer=None;udpq=Queue.create();wq=queue;sgen=0}
let flow close:Net.flow={read=(fun()->Lwt.return `Eof);write=(fun _->Lwt.return(Ok()));close}
let close_case ?at observed original queue_mode close_mode cancel=
 T.observing:=true;T.events:=[];T.serial:=0;T.fault:=at;T.expected_close:=None;Queue.clear pending;
 let errors=ref[]in let old_hook= !Lwt.async_exception_hook in Lwt.async_exception_hook:=(fun error->errors:=(Printexc.to_string error,error==Token):: !errors);
 let current=ref Lwt.return_unit in
 let queued=if queue_mode=0 then Lwt.return_unit else if queue_mode=1||queue_mode=2 then Lwt.fail Token else
  let promise,resolver=Lwt.task()in
  Lwt.on_cancel promise(fun()->T.record "cancel queue"[]);
  if queue_mode<>5 then Queue.add(fun()->if Lwt.is_sleeping promise then
   let result=try T.record "complete queue"[];if queue_mode=4 then Error Token else Ok()with error->Error error in
   match result with Ok()->Lwt.wakeup resolver()|Error error->Lwt.wakeup_exn resolver error)pending;promise in
 let s=socket queued in
 let close()=mode:=close_mode;let promise=issue "close"(fun()->())in current:=promise;promise in
 let f=flow close in T.expected_close:=Some(Obj.repr close);
 let result=Lwt.with_value T.key(Some 41)(fun()->try
  (if observed then(if original then OO.async_close s f else PP.async_close s f)else if original then O.async_close s f else P.async_close s f);`Returned
  with error->`Thrown(Printexc.to_string error,error==Token))in
 let snapshot()=result,List.rev !T.events,List.rev !errors,promise_state queued,promise_state !current in
 let snapshots=ref[snapshot()]in
 Lwt.with_value T.key(Some 99)(fun()->while not(Queue.is_empty pending)do let resolve=Queue.take pending in
  (try resolve()with error->errors:=(Printexc.to_string error,error==Token):: !errors);snapshots:=snapshot():: !snapshots done);
 if cancel then begin Lwt.with_value T.key(Some 73)(fun()->Lwt.cancel queued;Lwt.cancel !current);snapshots:=snapshot():: !snapshots end;
 T.expected_close:=None;Lwt.async_exception_hook:=old_hook;List.rev !snapshots
let compare_close ?at observed queue_mode close_mode cancel=
 let old=close_case ?at observed true queue_mode close_mode cancel and fresh=close_case ?at observed false queue_mode close_mode cancel in
 incr checks;if old<>fresh then begin Printf.eprintf "close mismatch observed%b queue%d close%d fault%s\n"observed queue_mode close_mode(match at with None->"none"|Some n->string_of_int n);failwith "close sequencing/fault/phase changed"end;
 let _,events,_,_,_=List.hd(List.rev old)in List.length events
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let[@inline never] close_lifetime original stage=
 let queued,queue_wake=Lwt.task()and closing,_=Lwt.task()in
 let marker=Bytes.create 2048 in let close()=ignore(Sys.opaque_identity marker);closing in
 let f=flow close and s=socket queued in
 let ws=weak s and wf=weak f and wc=weak close in
 if stage=1 then Lwt.wakeup queue_wake();
 (if original then O.async_close s f else P.async_close s f);
 ws,wf,wc,queued,closing
let close_weak()=
 T.observing:=false;T.expected_close:=None;
 List.iter(fun stage->let os,ofl,oc,oq,op=close_lifetime true stage and ns,nf,nc,nq,np=close_lifetime false stage in
  Gc.full_major();Gc.full_major();let old=os(),ofl(),oc()and fresh=ns(),nf(),nc()in
  let expected=false,false,stage=0 in
  if old<>expected then failwith "original close lifetime probe lost sensitivity";
  if fresh<>expected then begin let a,b,c=fresh in Printf.eprintf "close lifetime%d Source%b/%b/%b\n"stage a b c;failwith "close retains socket/flow or drops callback"end;
  Lwt.cancel oq;Lwt.cancel nq;Lwt.cancel op;Lwt.cancel np;Gc.full_major();Gc.full_major();
  if os()||ofl()||oc()||ns()||nf()||nc()then failwith "close retains state after cancel";
  ignore(Sys.opaque_identity oq);ignore(Sys.opaque_identity op);ignore(Sys.opaque_identity nq);ignore(Sys.opaque_identity np)
 )[0;1];T.observing:=true;
 Printf.printf "PASS: actual production close socket/flow/raw-callback Weak lifetimes match frozen closure.\n%!"
let close_live_queue()=
 List.iter(fun original->
  let prior,wake=Lwt.task()in let socket=socket prior and calls=ref 0 in
  let flow=flow(fun()->incr calls;Lwt.return_unit)in
  (if original then O.async_close socket flow else P.async_close socket flow);
  socket.N.wq<-Lwt.return_unit;
  if !calls<>0 then failwith "close reread a replacement queue";
  Lwt.wakeup wake();if !calls<>1 then failwith "close did not bind the live initial queue"
 )[true;false];
 Printf.printf "PASS: close selects live queue at invocation and preserves its promise after replacement.\n%!"
let ()=
 close_weak();close_live_queue();
 for queue_mode=0 to 5 do for close_mode=0 to 5 do List.iter(fun cancel->
 ignore(compare_close false queue_mode close_mode cancel);
 let amount=compare_close true queue_mode close_mode cancel in
 for at=0 to amount do ignore(compare_close ~at true queue_mode close_mode cancel)done
 )[false;true]done done;
 Printf.printf "PASS: %d raw/extracted-production close identity/context/async-hook/fault/cancellation comparisons match.\n%!" !checks
