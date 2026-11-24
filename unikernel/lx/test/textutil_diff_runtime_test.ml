module P=Textutil_diff_command
module N=Textutil_diff_command_adapter
module O=Ocaml_textutil_diff_command_adapter_reference
exception Fault of int
let checks=ref 0
let ensure label condition=incr checks;if not condition then failwith label
let flags={P.strip_cr=false;ignore_case=false;all_space=false;space_change=false;trailing_space=false}
let old_ops (n:(string,string,string)N.operations):(string,string,string)O.operations={
 lookup=n.lookup;resolve=n.resolve;entries=n.entries;sort_unique=n.sort_unique;basename=n.basename;
 stdin=n.stdin;clock=n.clock;read=n.read;mtime=n.mtime;builtin=n.builtin;make_file=n.make_file;
 changes=n.changes;blank=n.blank;render=n.render;out=n.out;error=n.error;
}
let trial ?(lifetimes=false) original mode fault recipe=
 let key=Lwt.new_key()and events=ref[]and calls=ref 0 and error=Fault fault in
 let watched=Weak.create 1 in
 let observe()=if lifetimes then (Gc.full_major();Gc.full_major();[Weak.check watched 0])else[]in
 let emit name=incr calls;events:=(name,Lwt.get key,observe())::!events;if !calls=fault then raise error in
 let text=Bytes.to_string(Bytes.make 1009 't')and node=Bytes.to_string(Bytes.make 1013 'n')in
 let string_pending,string_wake=Lwt.task()and unit_pending,unit_wake=Lwt.task()in
 let promise name immediate pending=emit name;match mode with 0->Lwt.return immediate|1->Lwt.fail error|2|3|4->pending|_->raise error in
 let n:(string,string,string)N.operations={
 lookup=(fun _->emit"lookup";Some{P.node_handle=node;kind=P.Node_regular});
 resolve=(fun _->emit"resolve";Some{P.node_handle=node;kind=P.Node_regular});
 entries=(fun _->emit"entries";[text]);sort_unique=(fun names->emit"sort";names);basename=(fun _->emit"basename";text);
 stdin=(fun()->promise"stdin"text string_pending);clock=(fun()->emit"clock";text);
 read=(fun _->promise"read"text string_pending);mtime=(fun _->emit"mtime";text);builtin=(fun _->emit"builtin";text);
 make_file=(fun _ _ _ _->emit"make";text);changes=(fun _ _ _->emit"changes";[]);
 blank=(fun _ _ _->emit"blank";true);render=(fun _ _ _ _ _->emit"render";text);
 out=(fun _->promise"out"()unit_pending);error=(fun _->promise"error"()unit_pending);
 }in
 let[@inline never] start()=let action=recipe emit text node in
  Weak.set watched 0(Some(Obj.repr action));
  if original then O.run_action_with "zero"(old_ops n)action else N.run_action_with "zero"n action in
 let pending=try `Promise(Lwt.with_value key(Some 17)start)with e->`Throw(e==error,Printexc.to_string e)in
 let state()=match pending with `Throw e->`Throw e|`Promise p->match Lwt.state p with
 |Lwt.Sleep->`Sleep|Lwt.Return status->`Return status|Lwt.Fail e->`Fail(e==error,Printexc.to_string e)in
 let initial=state()in
 if lifetimes then emit "lifetime.pending";
 Lwt.with_value key(Some 99)(fun()->match mode,pending with
 |2,_->if Lwt.is_sleeping string_pending then Lwt.wakeup string_wake text;
        if Lwt.is_sleeping unit_pending then Lwt.wakeup unit_wake()
 |3,_->if Lwt.is_sleeping string_pending then Lwt.wakeup_exn string_wake error;
        if Lwt.is_sleeping unit_pending then Lwt.wakeup_exn unit_wake error
 |4,`Promise p->Lwt.cancel p|_->());
 if lifetimes then emit "lifetime.after";
 initial,state(),List.rev !events
let done_=P.Command_done 7
let next emit name _=emit name;done_
let recipes=[
 "done",(fun _ _ _->done_);
 "out",(fun _ text _->P.Command_out(text,done_));
 "error",(fun _ text _->P.Command_error(text,done_));
 "lookup",(fun emit text _->P.Command_lookup(text,next emit"lookup.next"));
 "resolve",(fun emit text _->P.Command_resolve(text,next emit"resolve.next"));
 "entries",(fun emit _ node->P.Command_entries(node,next emit"entries.next"));
 "sort",(fun emit text _->P.Command_sort_unique([text],next emit"sort.next"));
 "basename",(fun emit text _->P.Command_basename(text,next emit"basename.next"));
 "clock",(fun emit _ _->P.Command_clock(next emit"clock.next"));
 "mtime",(fun emit _ node->P.Command_time(node,next emit"mtime.next"));
 "builtin",(fun emit text _->P.Command_builtin(text,next emit"builtin.next"));
 "stdin",(fun emit _ node->P.Command_stdin(fun text->emit"stdin.next";P.Map_clock(fun time->emit"map.clock.next";
  P.Map_time(node,fun _->emit"map.time.next";P.Map_loaded(P.Load_file{P.loaded_text=text;loaded_time=time;loaded_label=text},next emit"loaded.next")))));
 "read",(fun emit _ node->P.Command_read(node,fun text->emit"read.next";P.Map_time(node,fun time->emit"read.time.next";
  P.Map_loaded(P.Load_file{P.loaded_text=text;loaded_time=time;loaded_label=text},next emit"read.loaded.next"))));
 "loaded",(fun emit _ _->P.Command_loaded(P.Load_missing,next emit"loaded.next"));
 "barrier",(fun _ _ _->P.Command_barrier done_);
 "iteration.done",(fun emit _ _->P.Command_iteration(fun()->emit"iteration.next";done_));
 "iteration.barrier",(fun emit _ _->P.Command_iteration(fun()->emit"iteration.next";P.Command_barrier done_));
 "make",(fun emit text _->P.Command_make_file(text,[text],true,text,next emit"make.next"));
 "changes",(fun emit text _->P.Command_changes(flags,text,text,next emit"changes.next"));
 "blank",(fun emit text _->P.Command_blank(text,0,1,next emit"blank.next"));
 "render",(fun emit text _->P.Command_render(false,3,text,text,[],next emit"render.next"));
 "empty.work",(fun _ _ _->P.Command_work(O.options[],[],9));
 "nested",(fun emit text node->P.Command_out(text,P.Command_iteration(fun()->emit"nested.iteration";
  P.Command_barrier(P.Command_read(node,fun text->emit"nested.read";P.Map_clock(fun time->
   P.Map_loaded(P.Load_file{P.loaded_text=text;loaded_time=time;loaded_label=text},fun _->P.Command_error(text,done_))))))))
]
let ()=
 List.iter(fun(name,recipe)->for mode=0 to 5 do
  let _,_,events=trial true mode max_int recipe in
  for fault=0 to List.length events+1 do
   let expected=trial true mode fault recipe and actual=trial false mode fault recipe in
   ensure(Printf.sprintf"diff executor %s mode%d fault%d"name mode fault)(expected=actual)
  done
 done)recipes;
 List.iter(fun(name,recipe)->for mode=0 to 5 do
  let expected=trial ~lifetimes:true true mode max_int recipe and actual=trial ~lifetimes:true false mode max_int recipe in
  if expected<>actual then begin
   let describe(_,_,events)=String.concat ";"(List.map(fun(name,_,roots)->name^":"^String.concat ""(List.map(fun root->if root then "1"else "0")roots))events)in
   failwith(Printf.sprintf "diff executor lifetime %s mode%d old=%s new=%s"name mode(describe expected)(describe actual))end;
  ensure("diff executor incoming action lifetime "^name)(expected=actual)
 done)recipes;
 let recipe _ _ _=
  let rec command count=if count=0 then done_ else P.Command_basename("x",fun _->command(count-1))in command 100001 in
 ensure"unbounded synchronous command execution"(trial true 0 max_int recipe=trial false 0 max_int recipe);
 Printf.printf"PASS: %d frozen diff executor comparisons, all action families, exact faults, provider/map/apply/bind timing, context, wakeup/rejection/cancellation and 100001 steps.\n%!" !checks
let mapped_lifetime original kind=
 let watched=Weak.create 1 and stages=ref[]in
 let sample name=Gc.full_major();Gc.full_major();stages:=(name,Weak.check watched 0)::!stages in
 let unused _=assert false in
 let n:(string,string,string)N.operations={
 lookup=unused;resolve=unused;entries=unused;sort_unique=unused;basename=unused;stdin=unused;
 clock=(fun()->sample"clock";"time");read=unused;mtime=(fun _->sample"mtime";"time");builtin=unused;
 make_file=(fun _ _ _ _->assert false);changes=(fun _ _ _->assert false);blank=(fun _ _ _->assert false);
 render=(fun _ _ _ _ _->assert false);out=unused;error=unused;
 }in
 let[@inline never] start()=
  let following _=sample"next";P.Map_loaded(P.Load_missing,(fun _->17))in
  let mapping=if kind=0 then P.Map_clock following else P.Map_time("node",following)in
  Weak.set watched 0(Some(Obj.repr mapping));
  if original then O.mapped_load(old_ops n)mapping else N.mapped_load n mapping in
 let result,next=start()in sample"after";ensure"mapped load returned callback"(next result=17);List.rev !stages
let ()=for kind=0 to 1 do
 let old=mapped_lifetime true kind and current=mapped_lifetime false kind in
 if old<>current then failwith(Printf.sprintf"mapped load lifetime%d old=%s new=%s"kind
  (String.concat ";"(List.map(fun(name,alive)->name^":"^string_of_bool alive)old))
  (String.concat ";"(List.map(fun(name,alive)->name^":"^string_of_bool alive)current)))
 done;print_endline"PASS: frozen mapped-load incoming frame lifetimes match through clock/time and tail result"
