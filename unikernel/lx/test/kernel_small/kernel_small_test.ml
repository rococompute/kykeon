open Small_fixture
module Old=Ocaml_small_reference
module New=Small_production
let checks=ref 0
let check label condition=incr checks;if not condition then raise(Driver_failure label)
let proc pid={process_state={Process.proc_pid=pid};fds=Stdlib.Hashtbl.create 8}
let seed()=
 Stdlib.Hashtbl.clear shared_maps;
 List.iter(fun(key,value)->Stdlib.Hashtbl.add shared_maps key value)[1,[0,8,16;8,4,32];2,[2,3,7];3,[]]
let table()=List.sort compare(Stdlib.Hashtbl.fold(fun key value acc->(key,value)::acc)shared_maps[])
type 'a observed=Value of 'a|Raised of int
let observe call=try Value(call())with Fault n->Raised n
let run cap mutate call=
 reset();seed();remaining:=cap;mutation:=mutate;
 let result=observe call in
 let events=List.rev !events and table=table()in
 reset();result,events,table
let differential label setup first second=
 for cap=(-1)to 15 do
  let cap=if cap<0 then None else Some cap in
  let execute f=let call,mutate=setup f in run cap mutate call in
  let old=execute first and fresh=execute second in check label(old=fresh)
 done
let argument values index=event("arg:"^string_of_int index);values.(index)
let test_differential()=
 List.iter(fun value->
  differential"sleep fault/order"(fun f->(fun()->ignore(f value)),fun _->())Old.sleep_ns New.sleep_ns)
 [min_int;min_int+1;-100;-1;0;1;max_int];
 for ino=0 to 4 do
  differential"ranges fault/order"(fun f->(fun()->f ino),fun _->())Old.shared_ranges New.shared_ranges
 done;
 List.iter(fun offset->List.iter(fun length->List.iter(fun address->
  differential"record live inode/fault prefix"(fun f->let node={Vfs.ino=1}in
   (fun()->f node offset length address),
   (fun label->if label="find:1"then node.Vfs.ino<-2))Old.record_shared New.record_shared)
  [min_int;-1;0;max_int])[-1;0;4096;max_int])[-1;0;max_int];
 List.iter(fun address->List.iter(fun length->
  differential"unmap live fold/order/fault"(fun f->let p=proc 7 in
   (fun()->ignore(f p(argument[|address;length|]))),
   (fun label->if String.starts_with ~prefix:"fold.item:"label then
    let key=int_of_string(String.sub label 10(String.length label-10))in
    Stdlib.Hashtbl.replace shared_maps key[21,22,23]))Old.unmap New.unmap)
 [min_int;-1;0;max_int])[min_int;-1;0;max_int];
 List.iter(fun fd->List.iter(fun present->
  differential"flock function payload/order/fault"(fun f->let p=proc 8 in
   if present then Stdlib.Hashtbl.add p.fds fd(fun()->());
   (fun()->match Lwt.state(f p(argument[|fd|]))with Lwt.Return n->n|_->raise(Driver_failure"flock unexpectedly pending")),fun _->())Old.flock New.flock)
 [false;true])[min_int;-1;0;1;max_int]
let test_record_identity()=
 List.iter(fun record->
  reset();Stdlib.Hashtbl.clear shared_maps;
  let tail=List.init 3(fun n->n,n+1,n+2)in
  Stdlib.Hashtbl.add shared_maps 1 tail;
  let n={Vfs.ino=1}in mutation:=(fun label->if label="find:1"then n.ino<-2);
  record n 3 4 5;
  let stored=Stdlib.Hashtbl.find shared_maps 2 in
  check"exact captured tail"(List.tl stored==tail);
  check"two inode reads"(List.rev !events=["find:1";"replace:2"]);
  check"first table preserved"(Stdlib.Hashtbl.find shared_maps 1==tail);
  reset()) [Old.record_shared;New.record_shared]
let test_log()=
 List.iter(fun high_log->
  reset();Log.callbacks:=[];Log.messages:=[];
  let p=proc 1 in trace:=false;high_log p min_int max_int;
  check"false trace skips logger"(!events=[] && !Log.callbacks=[]);
  trace:=true;high_log p min_int max_int;
  check"true trace only submits"(List.rev !events=["log"] && !Log.messages=[]);
  p.process_state<-{Process.proc_pid=42};Log.invoke();
  p.process_state<-{Process.proc_pid=(-7)};Log.invoke();
  check"deferred repeated live pid"(!Log.messages=[Printf.sprintf"[%d] high reservation %#x-%#x"(-7)min_int max_int;Printf.sprintf"[%d] high reservation %#x-%#x"42 min_int max_int]);
  Log.callbacks:=[];Log.messages:=[];reset()) [Old.high_log;New.high_log];
 differential"log faults"(fun f->trace:=true;let p=proc 2 in (fun()->f p 3 4),fun _->())Old.high_log New.high_log;
 Log.callbacks:=[]
let test_promises()=
 List.iter(fun sleep->
  let pending,_=Lwt.task()in
  List.iter(fun promise->reset();Mirage_sleep.result:=promise;check"sleep raw promise"(sleep(-1)==promise))
   [Lwt.return_unit;Lwt.fail(Fault 9);pending];
  let pending,_=Lwt.task()in Mirage_sleep.result:=pending;let result=sleep 0 in Lwt.cancel result;
  check"sleep direct cancellation"(Lwt.state pending=Lwt.Fail Lwt.Canceled)) [Old.sleep_ns;New.sleep_ns];
 List.iter(fun unmap->
  let pending,_=Lwt.task()in
  List.iter(fun promise->reset();seed();Mapping_runtime.result:=promise;
   let result=unmap(proc 3)(argument[|4;5|])in
   check"unmap raw promise"(result==promise);
   check"canonical plan identity"(Option.get !Mapping_runtime.last==Option.get !Mapping.last))
   [Lwt.return 7;Lwt.fail(Fault 8);pending];
  let pending,_=Lwt.task()in Mapping_runtime.result:=pending;
  let result=unmap(proc 3)(argument[|4;5|])in Lwt.cancel result;
  check"unmap direct cancellation"(Lwt.state pending=Lwt.Fail Lwt.Canceled)) [Old.unmap;New.unmap];
 reset();Mirage_sleep.result:=Lwt.return_unit;Mapping_runtime.result:=Lwt.return 0
let collect()=Gc.full_major();Gc.full_major()
let weak value=let w=Weak.create 1 in Weak.set w 0(Some value);w
let provider_slot:Bytes.t Weak.t=Weak.create 1
let[@inline never] invoke_provider unmap()=
 let token=Bytes.make 100000 'a'in Weak.set provider_slot 0(Some token);
 let argument index=ignore(Sys.opaque_identity token);event("arg:"^string_of_int index);index in
 unmap(proc 4)argument
let provider_phases unmap=
 reset();seed();let states=ref[]in
 mutation:=(fun phase->if phase="arg:1"||phase="arg:0"||phase="effects"||
  String.starts_with ~prefix:"plan:"phase||String.starts_with ~prefix:"perform:"phase then
  (collect();states:=(phase,Weak.check provider_slot 0)::!states));
 ignore(invoke_provider unmap());reset();List.rev !states
let test_provider_phases()=
 let original=provider_phases Old.unmap and actual=provider_phases New.unmap in
 let expected=match Sys.backend_type with
 |Native->[true;false;false;false;false]
 |Bytecode->[true;true;true;true;false]
 |Other _->List.map snd original in
 check"original five-phase provider contract"(List.map fst original=["arg:1";"arg:0";"plan:0:1";"effects";"perform:4"] && List.map snd original=expected);
 check"actual production five-phase provider lifetime"(actual=original);
 Printf.printf"unmap provider phases: old=%s Source=%s\n%!"
  (String.concat","(List.map(fun(_,alive)->string_of_bool alive)original))
  (String.concat","(List.map(fun(_,alive)->string_of_bool alive)actual))
let flock_provider_phases flock=
 reset();let states=ref[]in
 mutation:=(fun phase->if phase="arg:0"||String.starts_with ~prefix:"fd:"phase||
  String.starts_with ~prefix:"return:"phase then
  (collect();states:=(phase,Weak.check provider_slot 0)::!states));
 ignore(invoke_provider flock());reset();List.rev !states
let test_flock_provider_phases()=
 let original=flock_provider_phases Old.flock and actual=flock_provider_phases New.flock in
 let expected=match Sys.backend_type with Native->[false;false;false]|Bytecode->[true;true;false]|Other _->List.map snd original in
 check"original three-phase flock provider contract"(List.map fst original=["arg:0";"fd:0";"return:-9"] && List.map snd original=expected);
 check"actual production three-phase flock provider lifetime"(actual=original);
 Printf.printf"flock provider phases: old=%s Source=%s\n%!"
  (String.concat","(List.map(fun(_,alive)->string_of_bool alive)original))
  (String.concat","(List.map(fun(_,alive)->string_of_bool alive)actual))
let test_lifetime()=
 (* Strong tail callers: consumed argument closure must not be retained by a
    new interpreter frame at the final native perform boundary. *)
 List.iter(fun unmap->
  reset();seed();let slot=ref None in
  let invoke()=
   let token=Bytes.make 100000 'x'in let w=weak token in slot:=Some w;
   let arg index=ignore(Sys.opaque_identity token);argument[|1;2|]index in
   unmap(proc 4)arg in
  mutation:=(fun label->if label="perform:4"then(collect();check"consumed argument released before perform"(not(Weak.check(Option.get !slot)0))));
  ignore(invoke());reset();collect();check"argument eventually released"(not(Weak.check(Option.get !slot)0))) [Old.unmap;New.unmap];
 List.iter(fun high_log->
  reset();trace:=true;Log.callbacks:=[];
  let invoke()=let p=proc 11 in let w=weak p in high_log p 1 2;w in
  let w=invoke()in collect();check"deferred callback retains process"(Weak.check w 0);
  Log.invoke();Log.callbacks:=[];collect();check"logger releases process"(not(Weak.check w 0))) [Old.high_log;New.high_log]
let allocated call=
 collect();let before=Gc.allocated_bytes()in let value=call()in
 let bytes=Gc.allocated_bytes()-.before in ignore(Sys.opaque_identity value);bytes
let test_capabilities()=
 (* The option payload is selected before the native tuple materializer runs.
    An aliased native option box may change during that callback. *)
 let first=[ref 1] and second=[ref 2]in
 let box=Some first in
 let stored=ref[]in
 Kernel_small_adapter.record(fun()->box)
  (fun _ _ _->Obj.set_field(Obj.repr box)0(Obj.repr second);ref 3)
  (fun()entries->stored:=entries)()0 0 0;
 check"tail selected before native materializer"(List.tl !stored==first);
 let node=ref 1 and log=ref[]in
 let lookup n=log:=("lookup",!n)::!log;Some first in
 let build _ _ _=node:=2;ref 4 in
 let replace n entries=log:=("replace",!n)::!log;stored:=entries in
 Kernel_small_adapter.record lookup build replace node 0 0 0;
 check"opaque live node reused after materialization"(!log=["replace",2;"lookup",1] && List.tl !stored==first);
 let plans=ref None and effects=ref None in
 let original_plan=ref 3 and original_effects=ref 4 in
 let result=ref 9 in
 let actual=Kernel_small_adapter.unmap(fun()->[]) (fun n->n)
  (fun _ _ _->plans:=Some original_plan;original_plan)
  (fun()->effects:=Some original_effects;original_effects)
  (fun e m->check"opaque plan/effects identity"(e==original_effects && m==original_plan);result)in
 check"opaque performer result identity"(actual==result);
 List.iter(fun bad->check"flock wrapping negative"(Kernel_small_adapter.flock(fun _->0)(fun _->None)bad = -bad)) [min_int;-1;0;1;max_int];
 (* A primitive-invocation failure is synchronous, independent of a returned
    failed promise. The observation helper catches only our explicit Fault. *)
 let token=ref 1 in
 (try ignore(Kernel_small_adapter.sleep(fun _->raise(Fault 11))(fun _->token)0);raise(Driver_failure"missing conversion exception")with Fault 11->incr checks);
 (try ignore(Kernel_small_adapter.sleep(fun value->value)(fun _->raise(Fault 12))0);raise(Driver_failure"missing sleep invocation exception")with Fault 12->incr checks)
let test_large()=
 let count=200000 in
 let entries=List.init count(fun n->n,n+1,n+2)in
 Stdlib.Hashtbl.clear shared_maps;Stdlib.Hashtbl.add shared_maps 1 entries;
 let old=allocated(fun()->Old.shared_ranges 1)and fresh=allocated(fun()->New.shared_ranges 1)in
 Printf.printf"range map %d: old %.0fB Source %.0fB\n%!"count old fresh;
 check"range map bounded extra allocation"(abs_float(fresh-.old)<4096.);
 let output=New.shared_ranges 1 in check"large range map count"(List.length output=count);
 check"range materialization"(List.hd output=((0,1),2));
 reset();Stdlib.Hashtbl.clear shared_maps;
 for i=1 to 100000 do Stdlib.Hashtbl.add shared_maps i[]done;
 let call unmap()=ignore(unmap(proc 1)(fun _->0))in
 let old=allocated(call Old.unmap)and fresh=allocated(call New.unmap)in
 Printf.printf"empty table fold 100000: old %.0fB Source %.0fB\n%!"old fresh;
 check"fold bounded extra allocation"(abs_float(fresh-.old)<8192.);
 (* Explicit generic callback capabilities: the fold's stored value may contain
    a function; neither Source nor the native fold may compare or traverse it. *)
 let sentinel=ref 0 in
 let ranges key=incr sentinel;[key]in
 let fold callback acc=callback 7(fun()->raise Exit)acc in
 check"generic native fold"(Kernel_small_adapter.flatten fold ranges=[7] && !sentinel=1);
 let ranges=Kernel_small.shared_ranges(fun()->Some[ref 1])List.map(fun Kernel_small.Shared_range_layout x->x)()in
 check"generic projection capability"(List.length ranges=1)
let ()=
 test_differential();test_record_identity();test_log();test_promises();test_provider_phases();test_flock_provider_phases();test_lifetime();test_capabilities();test_large();
 Printf.printf"kernel small: %d strict comparisons/contracts passed (%s)\n%!"!checks
 (match Sys.backend_type with Native->"native"|Bytecode->"bytecode"|Other name->name)
