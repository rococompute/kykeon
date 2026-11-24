open Lwt.Infix
module T=Workspace_control_trace
module O=Ocaml_workspace_control_reference
module A=Workspace_control_adapter
module P=Workspace_control
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let view promise=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"
let operations ()={A.create_lock=T.Lwt_mutex.create;normalize=T.Vfs.normalize ~cwd:"/";
 make=(fun host port token root lock->{T.host;port;token;root;lock});sleep=(fun ns->T.Mirage_sleep.ns(Int64.of_int ns));
 exchange=(fun w fields->(!T.exchange)w fields);pick=T.pick;
 token=(fun(w:T.workspace)->w.token);root=(fun(w:T.workspace)->w.root);lock=(fun(w:T.workspace)->w.lock);
 apply=(fun root bytes->(!T.apply)root bytes);snapshot=(fun root->(!T.snapshot)root);with_lock=T.Lwt_mutex.with_lock}
let checked_operations () =
 let e = operations () in {
  P.create_lock=e.create_lock;normalize=e.normalize;make=e.make;sleep=e.sleep;exchange=e.exchange;pick=e.pick;
  workspace_token=e.token;workspace_root=e.root;workspace_lock=e.lock;apply=e.apply;snapshot=e.snapshot;with_lock=e.with_lock;
 }

let run_create ?fault ?(token="cap") ?(root="relative") ?(port=(-9)) ?(mutate=false) original=
 T.reset();let host=Bytes.to_string(Bytes.of_string"host")and token=Bytes.to_string(Bytes.of_string token)and root=Bytes.to_string(Bytes.of_string root)in
 T.hook:=(fun event->if mutate&&event="mutex.create"then begin
  Bytes.set(Bytes.unsafe_of_string host)0 'x';if String.length token>0 then Bytes.set(Bytes.unsafe_of_string token)0 'x';
  if String.length root>1 then Bytes.set(Bytes.unsafe_of_string root)1 'x'end);
 T.fault:=fault;
 let result=observe(fun()->let w=if original then O.create ~host ~port ~token ~root else P.create(checked_operations())host port token root in
  w.host,w.port,w.token,w.root,T.lock_id w.lock,w.host==host,w.token==token,Lwt_mutex.is_locked w.lock)in
 result,List.rev !(T.events),List.length !(T.locks)
let check_create ?fault ?token ?root ?port ?mutate()=
 let old=run_create ?fault ?token ?root ?port ?mutate true and fresh=run_create ?fault ?token ?root ?port ?mutate false in
 incr checked;if old<>fresh then failwith(Printf.sprintf"create mismatch #%d" !checked)
let run ?fault ?(fault_kind=0) ?(timer_mode=5) ?(exchange_mode=0) ?(snapshot_mode=0)
 ?(mutation=0) ?(queued=false) ?(cancel=false) ?(reply=["reply"]) operation original=
 T.reset();let old_lock=Lwt_mutex.create()in let workspace={T.host="before";port=(-3);token="before-token";root="/before-root";lock=old_lock}in
 let alternate=Lwt_mutex.create()in let pending=ref[]and cancel_pending=ref[]and sent=ref[]and applied=ref[]and snapshots=ref[]in
 let perform name mode compute=
  T.emit(name^".start");let finish()=T.emit(name^".finish");compute()in
  let promise=match mode with 0->Lwt.return(finish())|1->Lwt.pause()>|=finish|2->Lwt.fail(Failure(name^" failed"))
   |3->failwith(name^" threw")|4->Lwt.pause()>>=fun()->T.emit(name^".reject");Lwt.fail(Failure(name^" rejected"))|_->fst(Lwt.task())in
  pending:=(name,(fun()->view promise))::!pending;cancel_pending:=(fun()->Lwt.cancel promise)::!cancel_pending;promise in
 T.sleep:=(fun duration->perform("sleep:"^Int64.to_string duration)timer_mode(fun()->()));
 T.exchange:=(fun w fields->sent:=(w.T.host,w.port,fields)::!sent;perform"exchange"exchange_mode(fun()->reply));
 T.snapshot:=(fun root->snapshots:=root::!snapshots;perform("snapshot:"^root)snapshot_mode(fun()->"bytes:"^root));
 T.apply:=(fun root bytes->T.emit("apply:"^root^":"^bytes);applied:=(root,bytes,(match reply with [value]->bytes==value|_->false))::!applied);
 T.state:=(fun()->Marshal.to_string(workspace.host,workspace.port,workspace.token,workspace.root,T.lock_id workspace.lock,
  Lwt_mutex.is_locked old_lock,List.length !sent,List.length !snapshots)[]);
 T.hook:=(fun event->if mutation=1 && String.starts_with ~prefix:"sleep:"event then begin workspace.host<-"after-timer";workspace.port<-99;workspace.token<-"timer-token"end
  else if mutation=2 && String.starts_with ~prefix:"snapshot:"event && String.ends_with ~suffix:".finish"event then begin workspace.token<-"after-snapshot";workspace.root<-"unused-root"end
  else if mutation=3 && event="exchange.finish"then workspace.root<-"after-call"
  else if mutation=4 && event="lock.acquired:0"then workspace.root<-"at-acquire");
 T.fault:=fault;T.inject:=(fun()->match fault_kind with 0->raise T.Fault|1->failwith"control injected"|_->invalid_arg"control injected");
 if queued&&operation=2 then Lwt_main.run(Lwt_mutex.lock old_lock);
 let invoked=Lwt.with_value T.context(Some 42)(fun()->try `Promise(
  if original then match operation with 0->O.call workspace["request"]>|=fun fields->String.concat"|"fields
   |1->O.fetch workspace>|=fun()->"fetched"|_->O.checkpoint workspace>|=fun()->"saved"
  else match operation with 0->P.run_call(checked_operations())workspace["request"]>|=fun fields->String.concat"|"fields
   |1->P.run_fetch(checked_operations())workspace>|=fun()->"fetched"|_->P.run_checkpoint(checked_operations())workspace>|=fun()->"saved")with e->`Thrown(Printexc.to_string e))in
 let result=match invoked with `Thrown e->"throw",Error e
 |`Promise promise->let phase=view promise in
  if cancel||exchange_mode=5||snapshot_mode=5 then Lwt.cancel promise;
  let cancelled_locked=Lwt_mutex.is_locked old_lock in
  if queued&&operation=2 then begin workspace.root<-"after-lock";workspace.token<-"after-lock-token";workspace.lock<-alternate;Lwt_mutex.unlock old_lock end;
  let result=Lwt.with_value T.context(Some 99)(fun()->observe(fun()->Lwt_main.run promise))in
  phase^":"^string_of_bool cancelled_locked,result in
 if Lwt_mutex.is_locked old_lock then Lwt_mutex.unlock old_lock;
 let outcome=result,List.rev !(T.events),List.rev !sent,List.rev !applied,List.rev !snapshots,workspace.host,workspace.port,workspace.token,workspace.root,
 T.lock_id workspace.lock,Lwt_mutex.is_locked old_lock,List.rev_map(fun(name,f)->name,f())!pending in
 (* Snapshot before test isolation: legacy synchronous exchange failure can
    leave its already-created timer pending. Do not let that timer's later
    callbacks contaminate the following independent oracle execution. *)
 T.hook:=(fun _->());List.iter(fun cancel->cancel())!cancel_pending;
 ignore(Lwt_main.run(Lwt.pause()));outcome
let check ?fault ?fault_kind ?timer_mode ?exchange_mode ?snapshot_mode ?mutation ?queued ?cancel ?reply operation=
 let old=run ?fault ?fault_kind ?timer_mode ?exchange_mode ?snapshot_mode ?mutation ?queued ?cancel ?reply operation true
 and fresh=run ?fault ?fault_kind ?timer_mode ?exchange_mode ?snapshot_mode ?mutation ?queued ?cancel ?reply operation false in
 incr checked;if old<>fresh then begin
  Printf.eprintf"Workspace control mismatch #%d op=%d timer=%d exchange=%d snapshot=%d fault=%s\n" !checked operation(Option.value timer_mode~default:5)(Option.value exchange_mode~default:0)(Option.value snapshot_mode~default:0)(match fault with None->"none"|Some n->string_of_int n);
  let orv,oe,_,_,_,_,_,_,_,_,_,_=old and nrv,ne,_,_,_,_,_,_,_,_,_,_=fresh in
  let render(phase,result)=phase^":"^(match result with Ok value->value|Error e->e)in Printf.eprintf"old=%s new=%s\n"(render orv)(render nrv);
  let rec first i l r=match l,r with a::aa,b::bb when a=b->first(i+1)aa bb|a::_,b::_->Printf.eprintf"event %d old=%S new=%S\n"i a b|_->Printf.eprintf"event lengths %d/%d\n"(List.length oe)(List.length ne)in first 0 oe ne;failwith"control differs"end
let[@inline never] retained_handle original operation=
 T.reset();let sleep,sleep_wake=Lwt.task()and exchange,exchange_wake=Lwt.task()in
 T.sleep:=(fun _->sleep);T.exchange:=(fun _ _->exchange);T.snapshot:=(fun _->Lwt.return "snapshot");T.apply:=(fun _ _->());
 let lock=Lwt_mutex.create()in let workspace={T.host="h";port=1;token="cap";root="/root";lock}in
 if operation=2 then Lwt_main.run(Lwt_mutex.lock lock);
 let weak=Weak.create 1 in Weak.set weak 0(Some workspace);
 let promise=if original then match operation with 0->O.call workspace["request"]>|=ignore|1->O.fetch workspace|_->O.checkpoint workspace
  else match operation with 0->P.run_call(checked_operations())workspace["request"]>|=ignore|1->P.run_fetch(checked_operations())workspace|_->P.run_checkpoint(checked_operations())workspace in
 weak,promise,lock,sleep_wake,exchange_wake
let handle_retention_regressions ()=
 for operation=0 to 2 do List.iter(fun original->
  let weak,promise,lock,_,wake=retained_handle original operation in
  Gc.full_major();Gc.full_major();
  let expected=operation<>0 in
  if Weak.check weak 0<>expected then failwith "control handle retention differs from legacy lifetime";
  if operation=2 then begin Lwt_mutex.unlock lock;ignore(Lwt_main.run(Lwt.pause()))end;
  Lwt.wakeup wake["reply"];ignore(Lwt_main.run promise)
 )[true;false]done;
 Printf.printf "PASS: call/fetch/queued-checkpoint handle Weak/GC lifetimes match original\n"
let ()=
 List.iter(fun token->List.iter(fun root->List.iter(fun port->check_create ~token ~root ~port();check_create ~token ~root ~port ~mutate:true())
 [min_int;-1;0;1;max_int])["";"/";"relative";"///";"..";"/a/..";"/a/b";"\000"])["";"cap";"\000"];
 let _,events,_=run_create true in for fault=0 to List.length events do check_create ~fault()done;
 for operation=0 to 2 do for timer_mode=0 to 5 do for exchange_mode=0 to 5 do for snapshot_mode=0 to 5 do
  check ~timer_mode ~exchange_mode ~snapshot_mode operation
 done done done done;
 for operation=0 to 2 do for mutation=0 to 4 do List.iter(fun queued->List.iter(fun reply->check ~mutation ~queued ~exchange_mode:1 ~snapshot_mode:1 ~reply operation)
 [[];["one"];["one";"two"]])[false;true]done done;
 for operation=0 to 2 do for mutation=0 to 4 do List.iter(fun queued->
  let _,events,_,_,_,_,_,_,_,_,_,_=run ~mutation ~queued ~exchange_mode:1 ~snapshot_mode:1 operation true in
  for fault_kind=0 to 2 do for fault=0 to List.length events do check ~fault ~fault_kind ~mutation ~queued ~exchange_mode:1~snapshot_mode:1 operation done done
 )[false;true]done done;
 for operation=0 to 2 do List.iter(fun queued->check ~queued ~cancel:true ~exchange_mode:1~snapshot_mode:1 operation)[false;true]done;
 let random=Random.State.make[|0x435452;1729|]in
 for _=1 to 3000 do
  let reply=List.init(Random.State.int random 4)(fun _->String.init(Random.State.int random 40)(fun _->Char.chr(Random.State.int random 256)))in
  check ~timer_mode:(Random.State.int random 6)~exchange_mode:(Random.State.int random 6)~snapshot_mode:(Random.State.int random 6)
   ~mutation:(Random.State.int random 5)~queued:(Random.State.bool random)~cancel:(Random.State.bool random)~reply(Random.State.int random 3)
 done;
 handle_retention_regressions();
 Printf.printf"PASS: %d workspace create/race/fetch/lock/checkpoint/alias/fault/cancellation comparisons matched\n" !checked

let () =
 let failure = Failure (String.make 257 'f') in
 let e = operations () in
 let workspace = A.create e "host" 12 "capability" "directory" in
 let stages = ref [] in
 let never _ = stages := "sleep" :: !stages; fst (Lwt.task ()) in
 let exchange actual _ =
  if actual != workspace then failwith "workspace alias changed";
  stages := "exchange" :: !stages;
  raise failure
 in
 let frozen = {e with A.sleep=never;exchange} in
 let checked = { (checked_operations ()) with P.sleep=never;exchange } in
 let compare call =
  stages := [];
  let same = try ignore (call workspace ["fetch"]); false with error -> error == failure in
  same,List.rev !stages
 in
 if compare (A.run_call frozen) <> (true,["sleep";"exchange"])
    || compare (P.run_call checked) <> (true,["sleep";"exchange"]) then
  failwith "exact frozen workspace timer/exchange phase or fault alias changed";
 print_endline "PASS: frozen workspace call preserves exact synchronous fault and timer-before-exchange order."

let () =
 let host = Bytes.to_string (Bytes.of_string "a host") in
 let token = Bytes.to_string (Bytes.of_string "token") in
 let workspace = Workspace.create ~host ~port:(-9) ~token ~root:"tree/../directory" in
 let ops = Workspace.control_operations () in
 assert (workspace.host == host && workspace.token == token);
 assert (workspace.port = -9 && workspace.root = "/directory");
 assert (ops.workspace_token workspace == token && ops.workspace_root workspace == workspace.root);
 assert (ops.workspace_lock workspace == workspace.lock);
 assert (ops.exchange == Workspace.exchange && ops.apply == Workspace.apply && ops.snapshot == Workspace.snapshot);
 let scope = Lwt.new_key () in
 let pending, wake = Lwt.task () in
 let seen = ref false in
 let result = Lwt.with_value scope (Some 18) (fun () ->
   ops.with_lock workspace.lock (fun () ->
    assert (Lwt.get scope = Some 18 && Lwt_mutex.is_locked workspace.lock);
    Lwt.map (fun () -> assert (Lwt.get scope = Some 18); seen := true) pending)) in
 assert (Lwt.is_sleeping result && Lwt_mutex.is_locked workspace.lock);
 Lwt.wakeup wake ();
 assert (!seen && Lwt.state result = Lwt.Return () && not (Lwt_mutex.is_locked workspace.lock));
 print_endline "PASS: production workspace fields, callbacks and queued lock borrow the live values."
