open Lwt.Infix
module O=Ocaml_kernel_system_reference
module A=Kernel_system_adapter
module P=Kernel_system
module D=Kernel_syscall
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let view promise=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"
let action=function
|D.Sys_clock_gettime->P.clock_gettime()|D.Sys_clock_getres->P.clock_getres()|D.Sys_gettimeofday->P.gettimeofday()
|D.Sys_nanosleep->P.nanosleep()|D.Sys_clock_nanosleep->P.clock_nanosleep()|D.Sys_yield->P.yield()|D.Sys_affinity->P.affinity()
|D.Sys_uname->P.uname()|D.Sys_getlimit legacy->P.getlimit legacy|D.Sys_getusage->P.getusage()|D.Sys_times->P.times()
|D.Sys_sysinfo->P.sysinfo()|D.Sys_getrandom->P.getrandom()|_->assert false
let ops :float A.operations={A.arg=O.arg;clock=O.mono_ns;realtime_ns=(fun()->O.int_of_float(O.real_s()*.1e9));real=O.real_s;
 seconds=O.int_of_float;micros=(fun t->O.int_of_float((t-.O.Float.of_int(O.int_of_float t))*.1e6));
 timespec=O.ts_ns;write_ts=O.write_ts;write64=O.Guest.set_u64;write32=O.Guest.set_u32;zero=O.Guest.memset;
 free=O.Mem.total_free;random=O.Mirage_crypto_rng.generate;poke=O.Guest.poke;uname=O.uname_buf;
 wait=(fun deadline->O.wait_until ~deadline()(fun()->None));pause=O.Lwt.pause}
type implementation=Original|Frozen|Source
let source_ops (effects:float A.operations) : float P.operations={
 P.arg=effects.arg;clock=effects.clock;realtime_ns=effects.realtime_ns;real=effects.real;
 seconds=effects.seconds;micros=effects.micros;timespec=effects.timespec;
 write_ts=effects.write_ts;write64=effects.write64;write32=effects.write32;zero_bytes=effects.zero;
 free=effects.free;random=effects.random;poke=effects.poke;uname_buffer=effects.uname;
 wait=effects.wait;pause=effects.pause;
}
let execute implementation effects kind=match implementation with
|Original->O.syscall()effects.A.arg kind
|Frozen->A.run effects(action kind)
|Source->P.run (source_ops effects)(action kind)
let run original ?fault ?(fault_kind=0) ?(mutate=false) kind args real now duration mode reply=
 O.events:=[];O.count:=0;O.fault:=fault;O.fault_kind:=fault_kind;O.mutate:=mutate;O.arguments:=Array.copy args;
 O.real:=real;O.now:=now;O.clocks:=[now;now+73;now-29];O.duration:=duration;O.free:=now;O.last_random:="";
 let wait,wake=Lwt.task()and pause,pause_wake=Lwt.task()in
 let select promise result=match mode with
 |0->Lwt.return result|1->failwith"async threw"|2->Lwt.fail(Failure"async failed")|_->promise in
 O.wait:=(fun _->select wait reply);O.pause_effect:=(fun()->select pause());
 let value=Lwt.with_value O.context(Some 31)(fun()->match try `Promise(execute original ops kind)with e->`Thrown(Printexc.to_string e)with
 |`Thrown error->"throw",Error error
 |`Promise promise->let initial=view promise in
  Lwt.with_value O.context(Some 73)(fun()->
   if mode=3 then begin Lwt.wakeup wake reply;Lwt.wakeup pause_wake()end
   else if mode=4 then begin Lwt.wakeup_exn wake(Failure"async delayed failure");Lwt.wakeup_exn pause_wake(Failure"async delayed failure")end
   else if mode=5 then Lwt.cancel promise);
  initial,(if Lwt.is_sleeping promise then Error"pending"else observe(fun()->Lwt_main.run promise)))in
 value,List.rev !(O.events),Array.to_list !(O.arguments),view wait,view pause
let check ?fault ?fault_kind ?mutate kind args real now duration mode reply=
 let old=run Original ?fault ?fault_kind ?mutate kind args real now duration mode reply
 and frozen=run Frozen ?fault ?fault_kind ?mutate kind args real now duration mode reply
 and fresh=run Source ?fault ?fault_kind ?mutate kind args real now duration mode reply in
 incr checked;if old<>fresh || frozen<>fresh then let _,left,_,_,_=old and _,right,_,_,_=fresh in
 failwith(Printf.sprintf"kernel system #%d mode=%d fault=%s\n%s\n%s" !checked mode(match fault with None->"none"|Some n->string_of_int n)(String.concat"|"left)(String.concat"|"right))
let kinds=[D.Sys_clock_gettime;D.Sys_clock_getres;D.Sys_gettimeofday;D.Sys_nanosleep;D.Sys_clock_nanosleep;D.Sys_yield;D.Sys_affinity;
 D.Sys_uname;D.Sys_getlimit true;D.Sys_getlimit false;D.Sys_getusage;D.Sys_times;D.Sys_sysinfo;D.Sys_getrandom]
let ()=
 List.iter(fun kind->List.iter(fun arg0->List.iter(fun duration->List.iter(fun mode->
  check kind[|arg0;3;64;96;128;160|]17.25 123456789 duration mode`Intr;
  check ~mutate:true kind[|arg0;3;64;96;128;160|](-17.25)min_int duration mode`Timeout
 )[0;1;2;3;4;5])[None;Some 0;Some 100;Some min_int;Some max_int])[0;1;3;4;5;7;8;11;min_int;max_int])kinds;
 List.iter(fun kind->List.iter(fun mode->for fault_kind=0 to 2 do for fault=0 to 16 do
  check ~fault ~fault_kind ~mutate:true kind[|1;3;64;96;128;160|]17.25 123456789(Some 100)mode`Intr
 done done)[0;3;4;5])kinds;
 Printf.printf"PASS: %d kernel system primitive-order/state/fault/promise/cancellation comparisons matched\n" !checked
let[@inline never] retained original kind=
 O.events:=[];O.count:=0;O.fault:=None;O.mutate:=false;O.duration:=Some 1;O.clocks:=[0;0];
 let marker=Bytes.make(1024*1024)'x'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let arg index=64+index+(Bytes.length(Sys.opaque_identity marker)land 1)in
 let wait,wake=Lwt.task()and pause,pause_wake=Lwt.task()in
 O.wait:=(fun _->wait);O.pause_effect:=(fun()->pause);
 let effects={ops with A.arg;wait=(fun _->wait);pause=(fun()->pause)}in
 let pending=execute original effects kind in
 weak,pending,wake,pause_wake
let gc_regressions ()=
 List.iter(fun kind->let old,op,ow,opy=retained Original kind and frozen,fp,fw,fpy=retained Frozen kind
  and fresh,np,nw,npy=retained Source kind in
  Gc.full_major();Gc.full_major();
  if Weak.check old 0||Weak.check frozen 0||Weak.check fresh 0 then failwith"system terminal mapper retains argument reader";
  if not(Lwt.is_sleeping op&&Lwt.is_sleeping fp&&Lwt.is_sleeping np)then failwith"GC fixture resolved early";
  Lwt.wakeup ow`Timeout;Lwt.wakeup fw`Timeout;Lwt.wakeup nw`Timeout;
  Lwt.wakeup opy();Lwt.wakeup fpy();Lwt.wakeup npy();
  if Lwt_main.run op<>Lwt_main.run np || Lwt_main.run fp<>Lwt_main.run np then failwith"GC fixture result";incr checked
 )[D.Sys_nanosleep;D.Sys_clock_nanosleep;D.Sys_yield]
let ()=
 let rng=Random.State.make[|1729;0x53595354|]in
 let word()=match Random.State.int rng 7 with 0->min_int|1->max_int|2->0|_->Random.State.bits rng in
 let floats=[0.;-0.;nan;infinity;neg_infinity;max_float;min_float;epsilon_float;Float.of_int min_int;Float.of_int max_int;
  Int64.float_of_bits 0x7ff8000000000017L;Int64.float_of_bits 0xfff8000000000023L;17.25;-17.25]in
 for _=1 to 10000 do
  let kind=List.nth kinds(Random.State.int rng(List.length kinds))in
  let arguments=Array.init 6(fun _->word())in
  let duration=if Random.State.bool rng then None else Some(word())in
  let real=List.nth floats(Random.State.int rng(List.length floats))in
  let reply=List.nth[`Ok();`Intr;`Timeout;`Dead](Random.State.int rng 4)in
  check ~mutate:(Random.State.bool rng)kind arguments real(word())duration(Random.State.int rng 6)reply
 done;
 List.iter(fun real->for fault_kind=0 to 2 do for fault=0 to 14 do
  check ~fault ~fault_kind D.Sys_gettimeofday[|64;32;64;96;128;160|]real 0 None 0`Timeout
 done done)floats;
 gc_regressions();
 Printf.printf"PASS: %d total kernel system comparisons including exact float/nativeword extremes and Weak-GC terminal pruning\n" !checked
let ()=
 O.events:=[];O.count:=0;O.fault:=None;O.mutate:=false;O.arguments:=[|1;32;64;96;128;160|];O.duration:=None;
 if Lwt_main.run(Kernel_system_production.syscall()O.arg D.Sys_nanosleep)<>(-14)then failwith"production sleep bridge";
 if Lwt_main.run(Kernel_system_production.syscall()O.arg D.Sys_clock_getres)<>0 then failwith"production scalar bridge";
 checked:= !checked+2;
 Printf.printf"PASS: %d final kernel system comparisons including actual extracted production bridge typechecks\n" !checked
let ()=
 let size=64*1024*1024 in let raw=String.make size 'r'in
 O.random_override:=Some(fun length->if length<>size then failwith"large RNG length";raw);
 let invoke original=
  O.events:=[];O.count:=0;O.fault:=None;O.mutate:=false;O.arguments:=[|64;size;0;0;0;0|];
  Gc.full_major();let before=Gc.allocated_bytes()in
  let result=Lwt_main.run(execute original ops D.Sys_getrandom)in
  result,List.rev !(O.events),Gc.allocated_bytes()-.before in
 let a,at,bytes=invoke Original and c,ct,frozen=invoke Frozen and b,bt,fresh=invoke Source in
 if a<>size||a<>b||a<>c||at<>bt||at<>ct||fresh>bytes+.65536.||fresh>frozen+.4096. then failwith"large RNG result/alias/allocation changed";
 O.random_override:=None;O.last_random:="";incr checked;
 Printf.printf"PASS: %d kernel system comparisons;64MiB RNG original/frozen/Source %.0f/%.0f/%.0f allocated bytes\n" !checked bytes frozen fresh

exception Terminal_fault of string
let terminal_scope source pause mode =
 let key=Lwt.new_key () and trace=ref [] in
 let fault=Terminal_fault (Sys.opaque_identity "terminal") in
 let record stage=trace:=(stage,Lwt.get key):: !trace in
 let waiting,wake=Lwt.task () and pausing,pause_wake=Lwt.task () in
 let provider raw value =
  record "provider";
  if mode=0 then raise fault else if mode=1 then Lwt.fail fault
  else if mode=2 then Lwt.return value else raw in
 let map flag =
  record (if flag then "interrupt" else "continue");
  if mode=2 then raise fault else 71 in
 let effects={ops with A.wait=(fun deadline->if deadline<>213 then failwith "wrong deadline";provider waiting `Intr);
  pause=(fun ()->provider pausing ())} in
 let plan=if pause then P.Pause (fun ()->map false) else P.Wait(213,map) in
 let initial=try `Promise(Lwt.with_value key (Some 53) (fun ()->
  if source then P.run (source_ops effects) plan else A.run effects plan))
  with error when error==fault->`Throw in
 let phase()=match initial with
  | `Throw->"throw"
  | `Promise promise->match Lwt.state promise with
    |Lwt.Sleep->"pending"|Lwt.Return 71->"ready"
    |Lwt.Fail Lwt.Canceled->"cancelled"
    |Lwt.Fail error when error==fault->"reject"
    |_->failwith "kernel terminal changed result or exception identity" in
 let before=phase(),List.rev !trace in
 if mode=3 then Lwt.with_value key (Some 67) (fun ()->
  if pause then Lwt.wakeup pause_wake () else Lwt.wakeup wake `Intr)
 else if mode=4 then Lwt.with_value key (Some 67) (fun ()->
  if pause then Lwt.wakeup_exn pause_wake fault else Lwt.wakeup_exn wake fault)
 else if mode=5 then (match initial with `Promise p->Lwt.cancel p|_->assert false);
 before,(phase(),List.rev !trace),(view waiting,view pausing)
let () =
 List.iter(fun pause->for mode=0 to 5 do
  let old=terminal_scope false pause mode and current=terminal_scope true pause mode in
  if old<>current then failwith "system wait/pause callback phases or boxed faults changed";
  incr checked
 done)[false;true];
 Printf.printf "PASS: %d kernel system cases including raw wait/pause interruption, context and exception identity\n%!" !checked
