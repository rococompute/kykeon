module F=Creation_fixture
module P=Creation_production
module O=Ocaml_creation_reference
module S=Kernel_process
let count=ref 0
let check condition message=if not condition then raise(F.Driver_failure message)
let clear()=
 F.events:=[];F.remaining:=None;F.mutation:=(fun _->());F.created_tables:=[];F.last_state:=None;Stdlib.Hashtbl.clear F.procs
let base identifier=
 {F.process_state=S.initial identifier None(Stdlib.Hashtbl.create 8)(Stdlib.Hashtbl.create 8)}
let thread process identifier=
 {F.tid=identifier;proc=process;ctx=ref identifier;clear_tid=91;alive=false;sigmask=13;altstack=(1,3,4);pending=[4;2];interrupt=None}
let parent_fixture identifier size=
 let parent=base identifier in
 let previous=List.init size(fun index->thread parent index)in
 let state=parent.F.process_state in
 parent.process_state<-{state with S.proc_cwd="/parent";proc_exe="parent-exe";proc_cmdline=["parent";"arg"];
  proc_env=["ONE=1"];proc_brk_lo=7;proc_brk=8;proc_brk_hi=9;proc_sigreturn_pc=10;
  proc_threads=previous;proc_status=Some 71;proc_reaped=true;proc_maps=[3,4];proc_fmaps=[5,6];
  proc_umask=63;proc_pgid=identifier-1;proc_fixed=[11;12];proc_space=13;proc_gspace=Some(ref());
  proc_owned_space=Some((14,15),16)};
 Stdlib.Hashtbl.add parent.process_state.S.proc_fds 9(ref 97);
 Stdlib.Hashtbl.add parent.process_state.S.proc_sigact 2"action";parent
let state_bytes state=Marshal.to_string state[]
let run original operation parent_present supplied seed mutation fault size=
 clear();F.next_pid:=seed;
 let parent=parent_fixture(seed-5)size in
 let before_parent=parent.F.process_state and context=ref 38 in
 let supplied_option=if supplied then Some(seed-7)else None in
 F.mutation:=(fun event->match mutation,event with
 |1,"counter.stored"->F.next_pid:=seed+77
 |2,"table.created"when List.length !F.created_tables=2->parent.process_state<-S.with_cwd parent.process_state"/after-tables"
 |3,"initial.done"->parent.process_state<-S.with_cwd parent.process_state"/after-initial"
 |4,"threads.update"->parent.process_state<-S.with_cwd parent.process_state"/during-update"
 |5,"identifier.done"->F.next_pid:=seed+99
 |_->());
 F.remaining:=fault;
 let outcome=try
  if operation=0 then begin
   let result=(if original then O.new_proc else P.new_proc)?parent:(if parent_present then Some parent else None)()in
   check(match !F.last_state with Some state->state==Obj.repr result.F.process_state|None->false)"creation copied the canonical initial record";
   check(Obj.repr result.process_state.S.proc_fds==List.nth !F.created_tables 1)"descriptor table evaluated in wrong position";
   check(Obj.repr result.process_state.S.proc_sigact==List.nth !F.created_tables 0)"signal table evaluated in wrong position";
   check(Stdlib.Hashtbl.find F.procs result.process_state.S.proc_pid==result)"process publication copied constructor result";
   `Process(state_bytes result.process_state,result==parent)
  end else begin
   let result=(if original then O.new_thread else P.new_thread)?tid:supplied_option parent context in
   check(result.F.proc==parent&&result.ctx==context)"thread rebuilt a native process/context";
   check(result.clear_tid=0&&result.alive&&result.sigmask=0&&result.altstack=(0,2,0)&&result.pending=[]&&result.interrupt=None)"thread defaults changed";
   (match parent.process_state.S.proc_threads with first::tail->check(first==result)"thread publication copied record";check(tail==before_parent.S.proc_threads)"thread publication rebuilt old thread tail"|_->assert false);
   `Thread(result.tid,state_bytes parent.process_state)
  end
 with F.Driver_failure _ as error->raise error|error->`Error(Printexc.to_string error)in
 F.remaining:=None;F.mutation:=(fun _->());
 let registered=Stdlib.Hashtbl.fold(fun key proc items->(key,state_bytes proc.F.process_state)::items)F.procs[]|>List.sort compare in
 outcome,!F.next_pid,List.rev !F.events,List.length !F.created_tables,registered,state_bytes parent.process_state
let compare operation parent supplied seed mutation fault size=
 let old=run true operation parent supplied seed mutation fault size in
 let current=run false operation parent supplied seed mutation fault size in
 incr count;if old<>current then failwith(Printf.sprintf"creation mismatch #%d op%d parent%b supplied%b seed%d mutation%d fault%s size%d\nold=%s\nnew=%s"!count operation parent supplied seed mutation(match fault with None->"none"|Some n->string_of_int n)size(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string current[])))
let corpus()=
 List.iter(fun seed->List.iter(fun parent->List.iter(fun supplied->
  for operation=0 to 1 do for mutation=0 to 5 do
   compare operation parent supplied seed mutation None 3;
   for fault=0 to 22 do compare operation parent supplied seed mutation(Some fault)3 done
  done done)[false;true])[false;true])[min_int;max_int;(-1);0;1;41];
 List.iter(fun seed->compare 0 true false seed 2 None 200000;compare 1 true false seed 0 None 200000)[0;max_int]
let stack_identity engine=
 clear();let parent=base 9 and context=ref 7 in
 let first=engine~tid:1 parent context and second=engine~tid:2 parent context in
 check(first.F.altstack==second.F.altstack)"initial native altstack tuple is no longer shared";
 let tuple=Obj.repr first.altstack in let previous=Obj.field tuple 1 in
 Fun.protect ~finally:(fun()->Obj.set_field tuple 1 previous)(fun()->Obj.set_field tuple 1(Obj.repr 37);
  let third=engine~tid:3 parent context in check(third.altstack==first.altstack&&third.altstack=(0,37,0))"shared altstack mutation disappeared")
let large_registry engine=
 clear();let existing=base 17 in
 for key=1 to 200000 do Stdlib.Hashtbl.replace F.procs key existing done;
 F.next_pid:=300000;
 Gc.full_major();let before=Gc.allocated_bytes()in let process=engine()in let amount=Gc.allocated_bytes()-.before in
 check(Stdlib.Hashtbl.length F.procs=200001)"creation copied/truncated existing process table";
 check(Stdlib.Hashtbl.find F.procs 17==existing)"creation rebuilt an existing process";
 check(Stdlib.Hashtbl.find F.procs 300001==process)"large registry publication changed result";
 amount
let table_resource()=
 let old=large_registry(fun()->O.new_proc())and current=large_registry(fun()->P.new_proc()) in
 check(current<old+.8192.)"process creation copied a large existing registry";
 Printf.printf"creation existing200k registry: old=%.0f Source=%.0f bytes\n%!"old current
let large_threads engine=
 clear();let parent=parent_fixture 9 200000 and context=ref 3 in
 let tail=parent.F.process_state.S.proc_threads in Gc.full_major();let before=Gc.allocated_bytes()in
 let thread=engine~tid:1 parent context in let amount=Gc.allocated_bytes()-.before in
 (match parent.process_state.S.proc_threads with head::rest->check(head==thread&&rest==tail)"creation copied a large existing thread list"|_->assert false);amount
let thread_resources()=
 let old=large_threads(fun~tid p c->O.new_thread~tid p c)and current=large_threads(fun~tid p c->P.new_thread~tid p c)in
 check(current<old+.8192.)"thread creation allocated in proportion to its existing list";
 Printf.printf"creation existing200k threads: old=%.0f Source=%.0f bytes\n%!"old current
let collision engine=
 clear();F.next_pid:=0;let existing=base 17 in Stdlib.Hashtbl.add F.procs 1 existing;Stdlib.Hashtbl.add F.procs 99 existing;
 let created=engine()in check(Stdlib.Hashtbl.length F.procs=2&&Stdlib.Hashtbl.find F.procs 1==created&&Stdlib.Hashtbl.find F.procs 99==existing)"creation lost native replacement/other-entry identity"
let gc()=Gc.full_major();Gc.full_major()
let parent_liveness engine=
 clear();
 let[@inline never] call()=
  let parent=parent_fixture 17 0 in let weak=Weak.create 1 in Weak.set weak 0(Some parent);
  let seen=ref None in F.mutation:=(fun event->if event="initial.done"then(gc();seen:=Some(Weak.check weak 0)));
  let result=engine~parent()in F.mutation:=(fun _->());
  weak,seen,result in
 let weak,seen,result=call()in gc();check(not(Weak.check weak 0))"process retained consumed parent after returning";
 ignore(Sys.opaque_identity result);!seen
let tail_parent_liveness engine=
 clear();let weak=Weak.create 1 and seen=ref None in
 F.mutation:=(fun event->if event="initial.done"then(gc();seen:=Some(Weak.check weak 0)));
 let[@inline never] launch()=let parent=parent_fixture 17 0 in Weak.set weak 0(Some parent);engine~parent()in
 let result=launch()in F.mutation:=(fun _->());gc();check(not(Weak.check weak 0))"tail call retained parent after creation";
 ignore(Sys.opaque_identity result);!seen
let tid_box_liveness engine=
 clear();let weak=Weak.create 1 and seen=ref None in let process=base 17 and context=ref 3 in
 F.mutation:=(fun event->if event="threads.update"then(gc();seen:=Some(Weak.check weak 0)));
 let[@inline never] launch()=let supplied=Some(Sys.opaque_identity 51)in Weak.set weak 0(Some supplied);engine ?tid:supplied process context in
 let result=launch()in F.mutation:=(fun _->());gc();check(not(Weak.check weak 0))"thread retained consumed supplied-tid box after returning";
 ignore(Sys.opaque_identity result);!seen
let lifetimes()=
 let old=parent_liveness(fun~parent()->O.new_proc~parent())and current=parent_liveness(fun~parent()->P.new_proc~parent()) in
 Printf.printf"creation parent during initial callback: old=%s Source=%s\n%!"(match old with None->"unobserved"|Some b->string_of_bool b)(match current with None->"unobserved"|Some b->string_of_bool b);
 check(old=current&&old<>None)"creation changed consumed parent lifetime";
 let old=tail_parent_liveness(fun~parent()->O.new_proc~parent())and current=tail_parent_liveness(fun~parent()->P.new_proc~parent())in
 Printf.printf"creation tail-parent during initial callback: old=%s Source=%s\n%!"(match old with None->"unobserved"|Some b->string_of_bool b)(match current with None->"unobserved"|Some b->string_of_bool b);
 check(old=current&&old<>None)"creation changed tail-parent lifetime";
 let old=tid_box_liveness O.new_thread and current=tid_box_liveness P.new_thread in
 Printf.printf"creation supplied-tid box during publication: old=%s Source=%s\n%!"(match old with None->"unobserved"|Some b->string_of_bool b)(match current with None->"unobserved"|Some b->string_of_bool b);
 check(old=current&&old<>None)"creation changed supplied-tid-box lifetime"
let ()=
 corpus();stack_identity(fun~tid p ctx->O.new_thread~tid p ctx);stack_identity(fun~tid p ctx->P.new_thread~tid p ctx);table_resource();thread_resources();collision(fun()->O.new_proc());collision(fun()->P.new_proc());lifetimes();
 Printf.printf"kernel creation: %d actual-production/frozen-original cases and identity/resource contracts passed\n%!"!count

let () =
  let counter = ref 40 and table = Hashtbl.create 8 in
  let stack, factory = Kernel_creation_provider.make in
  let effects = factory counter table Hashtbl.create Hashtbl.create in
  let create_process, create_thread = Kernel_creation_provider.operations effects in
  let first = create_process () in
  let inherited = create_process ~parent:first () in
  assert (!counter = 42 && Hashtbl.find table 41 == first && Hashtbl.find table 42 == inherited);
  let first_thread = create_thread ~tid:440 first 1 in
  let second_thread = create_thread first 2 in
  let state = first.Kernel_proc_layout.Layout.process_state in
  let open Kernel_proc_layout.Layout in
  assert (!counter = 43 && first_thread.tid = 440 && second_thread.tid = 43);
  assert (first_thread.proc == first && second_thread.proc == first);
  assert (first_thread.ctx = 1 && second_thread.ctx = 2);
  assert (first_thread.altstack == stack && second_thread.altstack == stack);
  assert (first_thread.alive && first_thread.clear_tid = 0 && first_thread.sigmask = 0);
  (match state.S.proc_threads with
  | newer :: older :: [] -> assert (newer == second_thread && older == first_thread)
  | _ -> assert false);
  Printf.printf "PASS: checked creation uses the original mutable process table, stack and thread links.\n"
