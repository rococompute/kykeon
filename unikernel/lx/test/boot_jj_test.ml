open Lwt.Infix
module O=Ocaml_boot_jj_reference
module A=Boot_jj_adapter
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let phase ~cancel f=match try `Promise(f())with e->`Thrown(Printexc.to_string e)with
 |`Thrown e->"throw",Error e
 |`Promise promise->let state=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"in
  if cancel then Lwt.cancel promise;
  state,observe(fun()->Lwt_main.run promise)
let view promise=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->Printexc.to_string e|Lwt.Sleep->"sleep"
let run ?fault ?(kind=0) ?(dir="/work") ?(presence=1) ?(init=0) ?(commit=0) ?(init_mode=0) ?(commit_mode=0)
 ?(logging=1) ?(mutate=false) ?(cancel=false) ?(err=" \tbroken\r\n") ?(clock=min_int) original=
 O.events:=[];O.count:=0;O.after:=fault;O.fault_kind:=kind;O.logging:=logging;O.deferred:=[];
 let state=ref 0 and calls=ref 0 and now=ref clock and aliases=ref []and promises=ref[]in
 let env=["key","value"]in let error=Bytes.to_string(Bytes.of_string err)in
 O.on_log:=(fun()->if mutate then begin incr state;if String.length error>0 then Bytes.set(Bytes.unsafe_of_string error)0 'x'end);
 let perform argv=
  let initial=List.mem "init"argv in let name=if initial then"init"else"commit"in
  let mode=if initial then init_mode else commit_mode in
  O.emit(name^".start");incr calls;
  let finish()=O.emit(name^".finish");state:= !state+10;now:= !now+123456789;
   (if initial then init else commit),"ignored output",error in
  let promise=match mode with
   |0->Lwt.return(finish())|1->Lwt.pause()>|=finish|2->Lwt.fail(Failure(name^" failed"))
   |3->failwith(name^" threw")|4->Lwt.pause()>>=fun()->O.emit(name^".reject");Lwt.fail(Failure(name^" rejected"))
   |_->fst(Lwt.task())in promises:=(name,(fun()->view promise))::!promises;promise in
 let ops:O.operations={
  A.setting=(fun()->O.emit"setting";dir);
  lookup=(fun path->O.emit(Printf.sprintf"lookup:%s:%d"path !state);
   let bit=if path="/usr/bin/jj"then 0 else if String.ends_with ~suffix:"/.jj"path then 1 else 2 in
   if presence land(1 lsl bit)=0 then None else Some(100+ !state));
  clock=(fun()->O.emit("clock:"^string_of_int !now);let value= !now in incr now;value);
  run=(fun cwd actual argv->O.emit(Printf.sprintf"run:%s:%s:%d"cwd(String.concat"|"argv)!state);aliases:=(actual==env)::!aliases;perform argv);
  missing=O.missing;failed=O.failed;ready=O.ready;
 }in O.effects:=Some ops;
 let production={Boot_jj.setting=ops.setting;lookup=ops.lookup;clock=ops.clock;run_program=ops.run;
  missing=ops.missing;failed=ops.failed;ready=ops.ready}in
 let result=Lwt.with_value O.context(Some 12)(fun()->phase ~cancel:(cancel||init_mode=5||commit_mode=5)(fun()->if original then O.run env else Boot_jj.run production env))in
 let replay=Lwt.with_value O.context(Some 73)(fun()->List.rev_map observe !(O.deferred))in
 result,replay,List.rev !(O.events),!state,!calls,!now,!aliases,List.rev_map(fun(name,f)->name,f())!promises
let check ?fault ?kind ?dir ?presence ?init ?commit ?init_mode ?commit_mode ?logging ?mutate ?cancel ?err ?clock()=
 let old=run ?fault ?kind ?dir ?presence ?init ?commit ?init_mode ?commit_mode ?logging ?mutate ?cancel ?err ?clock true in
 let fresh=run ?fault ?kind ?dir ?presence ?init ?commit ?init_mode ?commit_mode ?logging ?mutate ?cancel ?err ?clock false in
 incr checked;if old<>fresh then begin
  Printf.eprintf"JJ mismatch #%d fault=%s init-mode=%d commit-mode=%d\n" !checked(match fault with None->"none"|Some n->string_of_int n)(Option.value init_mode~default:0)(Option.value commit_mode~default:0);
  let _,_,ol,_,_,_,_,_=old and _,_,nl,_,_,_,_,_=fresh in
  let rec first i l r=match l,r with a::aa,b::bb when a=b->first(i+1)aa bb|a::_,b::_->Printf.eprintf"event %d old=%S new=%S\n"i a b|_->Printf.eprintf"event lengths %d/%d\n"(List.length ol)(List.length nl)in first 0 ol nl;
  failwith"jj differs"end
let ()=
 for presence=0 to 7 do List.iter(fun dir->for logging=0 to 3 do
  List.iter(fun init->List.iter(fun commit->check ~presence ~dir ~logging ~init ~commit())[-1;0;1])[min_int;-1;0;1;max_int]
 done)["";"/work";"/odd/../dir/";"\000"]done;
 for init_mode=0 to 5 do for commit_mode=0 to 5 do for logging=0 to 3 do
  List.iter(fun init->List.iter(fun commit->check ~init ~commit ~init_mode ~commit_mode ~logging ~mutate:true()) [0;1])[0;1]
 done done done;
 List.iter(fun init->List.iter(fun commit->List.iter(fun logging->List.iter(fun init_mode->List.iter(fun commit_mode->
  let _,_,events,_,_,_,_,_=run ~init ~commit ~logging ~init_mode ~commit_mode ~mutate:true true in
  for kind=0 to 2 do for fault=0 to List.length events do check ~fault ~kind ~init ~commit ~logging ~init_mode ~commit_mode ~mutate:true()done done
 )[0;1])[0;1])[0;1;2;3])[0;1])[0;1];
 for init_mode=0 to 1 do for commit_mode=0 to 1 do check ~cancel:true ~init_mode ~commit_mode()done done;
 let random=Random.State.make[|0x4a4a;1729|]in
 for _=1 to 5000 do
  let err=String.init(Random.State.int random 100)(fun _->Char.chr(Random.State.int random 256))in
  check ~err ~presence:(Random.State.int random 8)~init:(Random.State.int random 3-1)~commit:(Random.State.int random 3-1)
   ~init_mode:(Random.State.int random 6)~commit_mode:(Random.State.int random 6)~logging:(Random.State.int random 4)
   ~mutate:(Random.State.bool random)~clock:(Random.State.bits random)()
 done;
 check ~init:1~err:(String.make(1024*1024)'x')();
 Printf.printf"PASS: %d boot JJ ordered program/state/lazy-log/fault/cancellation/promise-phase cases matched\n" !checked
