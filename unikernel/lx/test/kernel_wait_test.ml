open Lwt.Infix
module O=Ocaml_kernel_wait_reference
module Frozen=Kernel_wait_adapter
module A=Kernel_wait
module P=Kernel_wait
let checked=ref 0
let view promise=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"
let capture f driver cancel=match try `Promise(f())with e->`Throw(Printexc.to_string e)with
|`Throw e->"throw",Error e
|`Promise promise->let initial=view promise in
 driver();if cancel then Lwt.cancel promise;Lwt_main.run(Lwt.pause());
 let result=if Lwt.is_sleeping promise then Error"pending"else try Ok(Lwt_main.run promise)with e->Error(Printexc.to_string e)in
 initial,result
let thread id={O.id;alive=true;sigmask=0;pending=[];interrupt=None}
let reset ?fault ?(kind=0)()=
 O.events:=[];O.count:=0;O.fault:=fault;O.fault_kind:=kind;O.identities:=[];Hashtbl.clear O.futexes;
 O.now:=0;O.real:=0.;O.duration:=None;O.memory:=7;O.translation:=13;
 O.on_translate:=(fun()->());O.on_store:=(fun()->());O.on_lookup:=(fun()->());O.observe_wait:=(fun _ _->());O.observe_map:=(fun _->());O.changed:=Lwt.return_unit;O.sleep:=(fun _->Lwt.return_unit)
let base arg : (O.thread, unit Lwt.u) A.futex_operations = {
 A.arg;read32=O.Guest.get_u32;timespec=O.ts_ns;futex_clock=O.mono_ns;realtime=(fun()->int_of_float(O.real_s()*.1e9));
 translate=O.Guest.tr;lookup=O.Hashtbl.find_opt O.futexes;store=O.Hashtbl.replace O.futexes;remove=O.Hashtbl.remove O.futexes;
 set_interrupt=(fun thread value->thread.O.interrupt<-value);deliverable=O.deliverable;wake=O.futex_wake;
 new_wait=O.Lwt.wait;map_unit=O.Lwt.map;futex_sleep=O.sleep_ns;futex_pick=O.Lwt.pick;immediate=Lwt.return;map_result=O.Lwt.map;
 wake_later=Lwt.wakeup_later;same_thread=(==)}
let futex original ?fault ?(kind=0) ?(now=100) ?(real=0.000000051) ?arguments operation timeout mode mask mismatch=
 reset ?fault ~kind();O.duration:=timeout;O.now:=now;O.real:=real;
 if mismatch then O.memory:=8;
 let th=thread 1 and other=thread 2 in th.sigmask<-mask;if mode=5 then th.pending<-[2];
 let waits=ref[]and sleeps=ref[]and maps=ref[]in
 let tick,tick_w=Lwt.task()in O.sleep:=(fun _->sleeps:=(fun()->view tick)::!sleeps;
  match mode with 2->Lwt.return_unit|6->Lwt.fail(Failure"timer failed")|_->tick);
 let arg index=O.emit("arg:"^string_of_int index);match arguments with Some values->values.(index)|None->match index with 0->1000|1->operation|2->7|3->55|4->2000|_->0 in
 let initial,_=Lwt.wait()in ignore initial;
 let _,other_w=Lwt.wait()in Hashtbl.add O.futexes 1013[other,other_w];
 O.observe_wait:=(fun promise resolver->waits:= !waits@[promise,resolver]);
 O.observe_map:=(fun state->maps:=state::!maps;
  if List.length !maps=1 then begin
   if mode=3 then(match th.interrupt with Some f->f();f()|None->());
   if mode=4 then(match !waits with(promise,resolver)::_ when Lwt.is_sleeping promise->Lwt.wakeup_later resolver()|_->())
  end);
 let ops=base arg in
 let driver()=
  match mode with
  |0|4|5->(match !waits with (promise,resolver)::_ when Lwt.is_sleeping promise->Lwt.wakeup_later resolver()|_->())
  |1|3->(match th.interrupt with Some f->f();f()|None->())
  |7->if Lwt.is_sleeping tick then Lwt.wakeup_exn tick_w(Failure"timer delayed failure")
  |_->()in
 let result=Lwt.with_value O.context(Some 31)(fun()->capture(fun()->if original then O.futex th arg else A.futex ops th)driver(mode=8))in
 let snapshot=Hashtbl.fold(fun address values acc->(address,List.map(fun(thread,_)->thread.O.id)values)::acc)O.futexes[]|>List.sort compare in
 result,List.rev !(O.events),snapshot,(th.interrupt<>None),List.map(fun(p,_)->view p)!waits,List.map(fun f->f())!sleeps,List.map(fun f->f())!maps
let check_futex ?fault ?kind ?now ?real ?arguments operation timeout mode mask mismatch=
 let old=futex true ?fault ?kind ?now ?real ?arguments operation timeout mode mask mismatch and fresh=futex false ?fault ?kind ?now ?real ?arguments operation timeout mode mask mismatch in
 incr checked;if old<>fresh then begin
  let _,left,_,_,_,_,_=old and _,right,_,_,_,_,_=fresh in
  failwith(Printf.sprintf"kernel futex #%d op=%d mode=%d fault=%s\n%s\n%s" !checked operation mode(match fault with None->"none"|Some n->string_of_int n)(String.concat"|"left)(String.concat"|"right))end
let wait original ?fault ?(kind=0) deadline alive pending mode found=
 reset ?fault ~kind();let th=thread 1 in th.alive<-alive;th.pending<-pending;
 let iterations=ref 0 in
 let condition()=O.emit("condition:"^string_of_int !iterations);incr iterations;
  if !iterations>=found then Some"ready"else None in
 let changed,wake=Lwt.task()in O.changed:=changed;
 let tick,tick_w=Lwt.task()in O.sleep:=(fun _->if mode=2 then Lwt.fail(Failure"sleep failed")else tick);
 let ops:O.thread A.wait_operations={alive=(fun t->t.O.alive);signals=O.deliverable;clock=O.mono_ns;
  changed=(fun()->O.Lwt_condition.wait());sleep=O.sleep_ns;pick=O.Lwt.pick}in
 let driver()=Lwt.with_value O.context(Some 73)(fun()->
  if mode=0 then begin O.changed:=Lwt.return_unit;if Lwt.is_sleeping changed then Lwt.wakeup wake()end
  else if mode=1 then begin O.now:=max_int;if Lwt.is_sleeping tick then Lwt.wakeup tick_w()end
  else if mode=3 then if Lwt.is_sleeping changed then Lwt.wakeup_exn wake(Failure"changed failed"))in
 let result=Lwt.with_value O.context(Some 31)(fun()->capture(fun()->
  if original then O.wait_until ~deadline th condition else A.wait_until ops (Some deadline) th condition)driver(mode=4))in
 result,List.rev !(O.events),!iterations,view changed,view tick
let check_wait ?fault ?kind deadline alive pending mode found=
 let old=wait true ?fault ?kind deadline alive pending mode found and fresh=wait false ?fault ?kind deadline alive pending mode found in
 incr checked;if old<>fresh then begin let _,left,_,_,_=old and _,right,_,_,_=fresh in
 failwith(Printf.sprintf"kernel wait #%d deadline=%d mode=%d\n%s\n%s" !checked deadline mode(String.concat"|"left)(String.concat"|"right))end
let ()=
 List.iter(fun operation->List.iter(fun timeout->List.iter(fun mode->
  List.iter(fun mask->List.iter(fun mismatch->check_futex operation timeout mode mask mismatch)[false;true])[0;2]
 )[0;1;2;3;4;5;6;7;8])[None;Some 0;Some 100;Some min_int;Some max_int])
 [0;1;3;4;5;9;10;127;128;137;265;393];
 List.iter(fun operation->List.iter(fun mode->for kind=0 to 2 do for fault=0 to 24 do
  check_futex ~fault ~kind operation(Some 100)mode 0 false
 done done)[0;1;2;3;5;6;8])[0;1;5;9;265];
 List.iter(fun deadline->List.iter(fun alive->List.iter(fun pending->List.iter(fun mode->
  List.iter(fun found->check_wait deadline alive pending mode found)[1;2;5]
 )[0;1;2;3;4])[[];[2]])[false;true])[min_int;0;100;max_int];
 for kind=0 to 2 do for fault=0 to 12 do
  check_wait ~fault ~kind 100 true[]0 3;check_wait ~fault ~kind max_int true[]3 2
 done done;
 Printf.printf"PASS: %d kernel wait/futex result/state/primitive-order/fault/promise-scope/cancellation comparisons matched\n" !checked
let[@inline never] retained original=
 reset();let marker=Bytes.make(1024*1024)'a'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let th=thread 1 and waiters=ref[]in
 O.observe_wait:=(fun promise resolver->waiters:= !waiters@[promise,resolver]);
 let arg index=match index with 0->1000+(Bytes.length(Sys.opaque_identity marker)land 1)|1->0|2->7|_->0 in
 let pending=if original then O.futex th arg else A.futex(base arg)th in
 let _,wake=List.hd !waiters in
 O.observe_wait:=(fun _ _->());O.observe_map:=(fun _->());O.identities:=[];
 weak,pending,wake
let gc_regression ()=
 let old,op,ow=retained true and fresh,np,nw=retained false in
 Gc.full_major();Gc.full_major();
 if Weak.check old 0||Weak.check fresh 0 then failwith"futex terminal mapper retains argument operations";
 if not(Lwt.is_sleeping op&&Lwt.is_sleeping np)then failwith"GC fixture completed early";
 Lwt.wakeup_later ow();Lwt.wakeup_later nw();
 if Lwt_main.run op<>0||Lwt_main.run np<>0 then failwith"GC fixture result";incr checked
let large ()=
 let perform original=
  reset();let th=thread 1 in let iterations=ref 0 in
  let condition()=incr iterations;if !iterations=100000 then Some !iterations else None in
  let ops:O.thread A.wait_operations={alive=(fun t->t.O.alive);signals=O.deliverable;clock=O.mono_ns;
   changed=(fun()->O.Lwt_condition.wait());sleep=O.sleep_ns;pick=O.Lwt.pick}in
  let result=Lwt_main.run(if original then O.wait_until th condition else A.wait_until ops None th condition)in result,!iterations in
 if perform true<>perform false then failwith"large unbounded wait retry";incr checked;
 let cleanup original=
  reset();let th=thread 1 and other=thread 1 in th.pending<-[2];other.pending<-th.pending;
  O.on_lookup:=(fun()->other.interrupt<-th.interrupt);
  let _,resolver=Lwt.wait()in let pair=other,resolver in
  Hashtbl.replace O.futexes 1013(List.init 1000000(fun _->pair));
  let arg=function 0->1000|1->0|2->7|_->0 in
  let result=Lwt_main.run(if original then O.futex th arg else A.futex(base arg)th)in
  let kept=Hashtbl.find O.futexes 1013 in
  result,List.length kept,List.hd kept==pair,(th.interrupt=None)in
 let old=cleanup true and fresh=cleanup false in
 if old<>fresh||fresh<>(-4,1000000,true,true)then failwith"large physical waiter cleanup";incr checked
let ()=
 let rng=Random.State.make[|1729;0x57414954|]in
 let word()=match Random.State.int rng 6 with 0->min_int|1->max_int|2->0|_->Random.State.bits rng in
 for _=1 to 5000 do
  let operation=List.nth[0;1;3;4;5;9;10;127;128;137;265;393](Random.State.int rng 12)in
  let arguments=[|word();operation;(if Random.State.bool rng then 7 else word());word();word()|]in
  let timeout=if Random.State.bool rng then None else Some(word())in
  let real=List.nth[0.;nan;infinity;neg_infinity;0.000000051;1e20;-1e20](Random.State.int rng 7)in
  check_futex ~now:(word()) ~real ~arguments operation timeout(Random.State.int rng 9)(word())(Random.State.bool rng)
 done;
 gc_regression();large();
 Printf.printf"PASS: %d total kernel wait/futex comparisons including float/nativeword extremes, Weak-GC pruning and unbounded/million-waiter stress\n" !checked
let ()=
 reset();let th=thread 1 in
 let ops:O.thread A.wait_operations={alive=(fun t->t.O.alive);signals=O.deliverable;clock=O.mono_ns;
  changed=(fun()->O.Lwt_condition.wait());sleep=O.sleep_ns;pick=O.Lwt.pick}in
 let value=Sys.opaque_identity(fun n->n+1)in
 let condition()=Some value in
 let check promise=match Lwt_main.run promise with `Ok returned when returned==value->()|_->failwith"polymorphic wait result identity"in
 check(O.wait_until th condition);check(A.wait_until ops None th condition);incr checked;
 Printf.printf"PASS: %d final kernel wait/futex comparisons with polymorphic wait result identity\n" !checked
let ()=
 reset();let th=thread 1 in
 (match Lwt_main.run(Kernel_wait_production_bridge.wait_until th(fun()->Some 17))with `Ok 17->()|_->failwith"production wait bridge");
 O.memory:=8;
 let arg=function 0->1000|1->0|2->7|_->0 in
 if Lwt_main.run(Kernel_wait_production_bridge.futex th arg)<>(-11)then failwith"production futex bridge";
 checked:= !checked+2;
 Printf.printf"PASS: %d kernel wait/futex comparisons including actual extracted production bridge typechecks\n" !checked

let () =
  let thread = thread 51 in
  let result = Bytes.to_string (Bytes.make 8192 'r') in
  let failure = Failure "wait condition" in
  let changed () = assert false and sleep _ = assert false and pick _ = assert false in
  let alive _ = true and signals _ = false and clock () = assert false in
  let frozen = { Frozen.alive; signals; clock; changed; sleep; pick } in
  let source = { A.alive; signals; clock; changed; sleep; pick } in
  let run label wait =
    (match Lwt.state (wait (fun () -> Some result)) with
     | Lwt.Return (`Ok returned) when returned == result -> ()
     | _ -> failwith (label ^ " changed ready payload or promise phase"));
    let same = try ignore (wait (fun () -> raise failure)); false with error -> error == failure in
    if not same then failwith (label ^ " changed synchronous condition exception")
  in
  run "frozen" (Frozen.wait_until frozen thread);
  run "Soma" (A.wait_until source None thread);
  print_endline "PASS: exact frozen wait adapter and Source preserve ready payload and synchronous exception identity."

let () =
  let module O = Kernel_proc_layout.Layout in
  let proc : O.proc =
    { process_state = Kernel_process.initial 17 None (Hashtbl.create 4) (Hashtbl.create 4) } in
  let thread : O.thread =
    { tid=19; proc; ctx=0; clear_tid=0; alive=true; sigmask=0; altstack=(0,0,0);
      pending=[]; interrupt=None } in
  let alive, set_interrupt = Kernel_wait_root.native_fields in
  let ready = Kernel_wait_root.signal_reader in
  assert (alive thread && not (ready thread));
  thread.pending <- [2];
  assert (ready thread);
  thread.sigmask <- 1 lsl (2 - 1);
  assert (not (ready thread));
  thread.alive <- false;
  let interrupt () = failwith "uninvoked wait interrupt" in
  set_interrupt thread (Some interrupt);
  assert (not (alive thread) && Option.get thread.interrupt == interrupt);
  set_interrupt thread None;
  assert (thread.interrupt = None);
  print_endline "PASS: checked wait field providers reread the live thread and preserve interrupt identity."
