module O=Ocaml_shell_set_channel_reference
module P=Shell_channel
module A=Shell_channel_adapter
module N=Shell_set_channel_production
module R=Ocaml_shell_set_channel_trace_reference
module T=Shell_set_channel_trace
exception Fault of string
let checks=ref 0
let ensure message ok=incr checks;if not ok then failwith message
let weak value=let w=Weak.create 1 in Weak.set w 0(Some value);fun()->Weak.check w 0
let channel name={Shell.input=(fun _->raise(Fault(name^" input")));output=(fun _->raise(Fault(name^" output")))}
let io()=Shell.make_io~read:(fun _ _->raise(Fault"read"))~write:(fun _ _->raise(Fault"write"))~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->raise(Fault"action"))()
let rec cells=function []->[]|_::rest as cell->cell::cells rest
let identity value values=let rec loop n=function []-> -1|candidate::rest->if candidate==value then n else loop(n+1)rest in loop 0 values
let describe before value after=
 let old_cells=cells before and old_pairs=before in
 List.map(fun cell->let pair=List.hd cell in
  fst pair,snd pair==value,identity cell old_cells,identity pair old_pairs,identity(snd pair)(List.map snd before))(cells after)
let public_check descriptors fd=
 let values=List.init 5(fun n->channel(string_of_int n))in
 let before=List.map(fun(key,value)->key,List.nth values value)descriptors in
 let value=channel"replacement"in
 let run original=let state=io()in state.channels<-before;
  (if original then O.set_channel else Shell.set_channel)state fd value;state.channels in
 let old=run true and current=run false in
 ensure"public setter changed duplicate removal, pair identity, or shared suffix"(describe before value old=describe before value current);
 List.iter(fun result->ensure"fresh setter head missing"(fst(List.hd result)=fd&&snd(List.hd result)==value);
  ensure"new cons or pair reused an old entry"(identity result(cells before)= -1&&identity(List.hd result)before= -1)) [old;current];
 let again=run false in ensure"successive installations reused the fresh pair/cons"(again!=current&&List.hd again!=List.hd current)
let ()=
 let cases=[[];[1,0];[1,0;1,1];[2,0;1,1;1,2;3,3];[2,0;3,1;4,2];[-1,0;min_int,1;max_int,2]]in
 List.iter(fun descriptors->List.iter(public_check descriptors)[min_int;-1;0;1;2;3;max_int])cases;
 let random=Random.State.make[|81;701;33|]in
 for _=1 to 1000 do
  let descriptors=List.init(Random.State.int random 20)(fun _->Random.State.int random 7,Random.State.int random 5)in
  public_check descriptors(Random.State.int random 10)
 done;
 Printf.printf"PASS: %d actual public setter duplicate/absent/fresh pair/list/shared suffix checks.\n%!" !checks
let generic key before value=
 let state=ref before and removed=ref None in
 let native={P.setter_channels=(fun()-> !state);
  setter_remove=(fun key before->let result=List.remove_assoc key before in removed:=Some result;result);
  setter_store=(fun()after->state:=after;after)}in
 let result=A.set native()key value in
 ensure"setter lost opaque native return"(result== !state);
 ensure"setter copied the borrowed removal result"(List.tl result==Option.get !removed);
 ensure"setter reconstructed key or value"(fst(List.hd result)==key&&snd(List.hd result)==value);
 result
let ()=
 let value=ref 9 and old=ref 4 in
 let a=Bytes.to_string(Bytes.of_string"same")and b=Bytes.to_string(Bytes.of_string"same")in
 let result=generic a[b,old;a,old]value in ensure"stdlib first structurally equal key not removed"(List.tl result=[a,old]);
 let nan=Sys.opaque_identity(0./.0.)in
 ensure"stdlib NaN compare semantics changed"(List.tl(generic nan[nan,old]value)=[]);
 let f=Sys.opaque_identity(fun n->n+1)and g=Sys.opaque_identity(fun n->n+2)in
 ensure"shared function key compare shortcut changed"(List.tl(generic f[f,old]value)=[]);
 let message invoke=try ignore(invoke());None with Invalid_argument text->Some text in
 ensure"distinct function key exception changed"
  (message(fun()->List.remove_assoc f[g,old])=message(fun()->generic f[g,old]value));
 Printf.printf"PASS: generic canonical stdlib compare, NaN/function keys, borrowed values/tails, and native return identity.\n%!"
let ()=
 for fault= -1 to 2 do
  let events=ref[]and ordinal=ref 0 and state=ref[1,"old";1,"second"]in
  let event label=events:=label::!events;let n= !ordinal in incr ordinal;if n=fault then raise(Fault label)in
  let native={P.setter_channels=(fun()->event"read";!state);
   setter_remove=(fun fd before->event"remove";state:=[9,"reentrant"];List.remove_assoc fd before);
   setter_store=(fun()after->event"store";state:=after;17)}in
  let result=try Ok(A.set native()1"new")with error->Error error in
  if fault<0 then ensure"reentry or final store changed"(result=Ok 17&& !state=[1,"new";1,"second"]&&List.rev !events=["read";"remove";"store"])
  else begin
   ensure"primitive exception or prefix changed"(List.length !events=fault+1&&match result with Error(Fault label)->label=List.hd !events|_->false);
   ensure"failed primitive unexpectedly stored"(!state=(if fault<2 then[1,"old";1,"second"]else[9,"reentrant"]))
  end
 done;
 Printf.printf"PASS: live load, reentrant removal, terminal overwrite, and exact native fault prefixes.\n%!"
let ()=
 let invoke original mode=
  T.reset();let state=N.make_io~read:(fun _ _->raise(Fault"read"))~write:(fun _ _->raise(Fault"write"))~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->raise(Fault"action"))()in
  let a={N.input=(fun _->Lwt.return"a");output=(fun _->Lwt.return_unit)}and b={N.input=(fun _->Lwt.return"b");output=(fun _->Lwt.return_unit)}in
  let before=[1,a;1,b;2,a]in state.channels<-before;let log=ref[]in
  let nested()=T.reset();(if original then R.set_channel else N.set_channel)state 8 b in
  let hook stage()=log:=stage::!log;
   if mode=stage then raise(Fault"remove hook");
   if mode=stage+2 then nested()in
  T.before_remove:=hook 0;T.after_remove:=hook 1;
  let outcome=try(if original then R.set_channel else N.set_channel)state 1 b;`Return with Fault text->`Throw text in
  T.reset();outcome,!log,List.map(fun(fd,value)->fd,value==a,value==b)state.channels,describe before b state.channels in
 List.iter(fun mode->ensure"full actual public removal callback/reentry/exception changed"(invoke true mode=invoke false mode))[-1;0;1;2;3];
 Printf.printf"PASS: observed full production setter and frozen public helper preserve reentry/exception scope.\n%!"
let ()=
 let values=channel"large"in
 let before=List.init 20000(fun fd->fd,values)in
 let measure original=
  let state=io()in state.channels<-before;Gc.full_major();let allocated=Gc.allocated_bytes()in
  (if original then O.set_channel else Shell.set_channel)state 30000 values;
  let bytes=Gc.allocated_bytes()-.allocated in
  ensure"large absence lost order or borrowed values"(List.length state.channels=20001&&List.for_all(fun(_,value)->value==values)state.channels);bytes in
 let old=measure true and current=measure false in
 ensure"setter adds per-entry or action-program allocations"(current<=old+.1024.);
 let deep=List.init 1000000(fun fd->fd,values)in
 let outcome original=let state=io()in state.channels<-deep;
  try(if original then O.set_channel else Shell.set_channel)state(-1)values;`Return(List.length state.channels)
  with Stack_overflow->`Stack_overflow in
 ensure"canonical non-tail removal stack behavior changed"(outcome true=outcome false);
 Printf.printf"PASS: 20k removal allocation %.0f/%.0f bytes and 1M canonical stdlib stack outcome match.\n%!"old current
module Allocation_gc=struct
 let active=ref false
 let observations=ref[]
 let phase=ref 0
 let handles=ref(fun()->[||])
 let last=ref None
 let[@inline never] retained_channel payload={N.input=(fun _->ignore(Sys.opaque_identity payload);Lwt.return"");output=(fun _->Lwt.return_unit)}
 let[@inline never] clear_then_observe state=fun()->state.N.channels<-[];phase:=1;active:=true
 let[@inline never] invoke original tail=
  active:=false;
  let state=N.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let payload=Bytes.make 256 'x'in let removed=retained_channel payload in
  let keep={N.input=(fun _->Lwt.return"");output=(fun _->Lwt.return_unit)}and value={N.input=(fun _->Lwt.return"");output=(fun _->Lwt.return_unit)}in
  let suffix=[1,keep]in let pair=0,removed in let before=(11,keep)::pair::suffix in
  let wb=weak before and wp=weak pair and wo=weak payload and ws=weak suffix and wv=weak value in
  state.channels<-before;last:=Some state;
  handles:=(fun()->[|wb();wp();wo();ws();wv()|]);
  T.before_remove:=(fun()->phase:=0;active:=true);T.after_remove:=clear_then_observe state;
  if tail then(if original then R.set_channel else N.set_channel)state 0 value
  else Fun.id((if original then R.set_channel else N.set_channel)state 0 value)
 let sample original tail=
  T.reset();Gc.full_major();observations:=[];let alarms=ref 0 and before_store=ref 0 and errors=ref[]in
  ensure"allocation profiler unexpectedly already active"(not(Gc.Memprof.is_sampling()));
  let tracker={Gc.Memprof.null_tracker with alloc_minor=(fun _->
   if !active then(try
    Gc.full_major();Gc.full_major();incr alarms;
    if (Option.get !last).N.channels=[]then incr before_store;
    observations:=(!phase,(!handles)())::!observations
   with error->errors:=Printexc.to_string error::!errors);None)}in
  let profile=Gc.Memprof.start~sampling_rate:1.~callstack_size:0 tracker in
  Fun.protect~finally:(fun()->active:=false;Gc.Memprof.stop();Gc.Memprof.discard profile;T.reset();last:=None)(fun()->
   for _=1 to 500 do invoke original tail;active:=false done;
   ensure"allocation-time GC callback failed"(!errors=[]);
   ensure"allocation-time probe did not run before final field store"(!before_store>0);
   !alarms,List.sort_uniq Stdlib.compare !observations)
 let run()=
  let config=Gc.get()in Fun.protect~finally:(fun()->Gc.set config)(fun()->
   Gc.set{config with minor_heap_size=1024;space_overhead=1;major_heap_increment=1};
   List.iter(fun tail->
    let old_count,before=sample true tail and new_count,after=sample false tail in
    let show rows=String.concat","(List.map(fun(phase,row)->string_of_int phase^":"^String.concat"/"(Array.to_list(Array.map string_of_bool row)))rows)in
    if before<>after then Printf.eprintf"setter allocation GC tail=%b old=%s Source=%s\n%!"tail(show before)(show after);
    ensure"actual public removal/allocation GC lifetimes differ"(before=after);
    ensure"setter allocation GC observation is vacuous"(old_count>0&&new_count>0&&before<>[]);
    let installed=if Sys.backend_type=Sys.Bytecode && not tail then[|true;true;true;true;true|]else[|false;false;false;true;true|]in
    ensure"raw removal/installation GC probe lost backend/caller sensitivity"
     (before=[0,[|true;true;true;true;true|];1,installed]);
    Printf.printf"setter GC tail=%b baseline=%s alarms=%d/%d\n%!"tail(show before)old_count new_count
   )[false;true]);
  Printf.printf"PASS: actual full production pair/cons allocation GC after reentrant removal matches frozen public setter.\n%!"
end
let ()=Allocation_gc.run()
let[@inline never] payload_channel payload={Shell.input=(fun _->ignore(Sys.opaque_identity payload);Lwt.return"");output=(fun _->Lwt.return_unit)}
let[@inline never] prepare_lifetime original=
 let state=io()in let removed=Bytes.make 1024 'r'and replacement=Bytes.make 1024 'n'in
 let old=payload_channel removed and value=payload_channel replacement in
 let table=[7,old]in state.channels<-table;
 let wo=weak removed and wn=weak replacement and wt=weak table and wi=weak state in
 (if original then O.set_channel else Shell.set_channel)state 7 value;
 ref(Some state),wo,wn,wt,wi
let ()=
 let run original=
  let holder,wo,wn,wt,wi=prepare_lifetime original in
  Gc.full_major();Gc.full_major();let installed=wo(),wn(),wt(),wi()in
  (Option.get !holder).Shell.channels<-[];Gc.full_major();Gc.full_major();let cleared=wo(),wn(),wt(),wi()in
  holder:=None;Gc.full_major();Gc.full_major();installed,cleared,wi()in
 let before=run true and after=run false in
 ensure"public setter retains consumed inputs, removed payload, or current value"(before=after);
 ensure"public setter Weak fixture lost sensitivity"(before=((false,true,false,true),(false,false,false,true),false));
 Printf.printf"PASS: real public setter releases removed table/payload and retains replacement only through IO storage.\n%!"
