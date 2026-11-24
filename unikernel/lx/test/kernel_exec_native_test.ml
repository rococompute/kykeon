(* Test-only native boundary probes, independent of the generated executor. *)
module E=Kernel_exec
module F=Ocaml_kernel_exec_adapter_reference
exception Marker of string
let count=ref 0
let check label value=incr count;if not value then failwith("exec native: "^label)
let scope= Lwt.new_key()
let make_effects () : (string,string,string,string) E.NativeBindings.effects={
 search={E.SearchBindings.cwd=(fun _->"/cwd");lookup=(fun _ _->None);normalize=(fun ~cwd path->cwd^path)};
 sp_register=31;pc_register=32;pstate_register=33;tls_register=34;
 parent=Fun.id;builtin=(fun _->None);threads=(fun _->[]);same_thread=(==);
 alive=(fun _ _->());assign_threads=(fun _ _->());close=ignore;text=(fun _ _ _->());texts=(fun _ _ _->());word=(fun _ _ _->());
 brk_read=(fun _->0);release=ignore;run_builtin=(fun _ _ _ _->());
 classify=(fun e->E.Exec_unknown_error e);head=(fun _ _->Lwt.return "");
 clear_maps=ignore;leave_fixed=ignore;drop_space=ignore;without_translation=(fun run->run());
 load=(fun _ n->Lwt.return n);image=(fun _->{E.exec_maps=[];exec_fixed=[];exec_break=0;exec_entry=0});
 add_map=(fun _ _ _->());file_maps=(fun _ _->());stack=(fun _ _ _ _->0,(0,0));allocate=(fun _->Some 0);
 bad=(fun message->Marker message);poke=(fun _ _->());sync=(fun()->());register=(fun _ _ _->());warn=(fun _ _->())
}
let frozen_search (e:('p,'n)E.SearchBindings.effects)={F.cwd=e.cwd;lookup=(fun ~cwd path->e.lookup cwd path);normalize=e.normalize}
let frozen (e:('p,'t,'n,'i)E.NativeBindings.effects)={
 F.search=frozen_search e.search;sp_register=e.sp_register;pc_register=e.pc_register;pstate_register=e.pstate_register;tls_register=e.tls_register;
 parent=e.parent;builtin=e.builtin;threads=e.threads;same_thread=e.same_thread;alive=e.alive;set_threads=e.assign_threads;close=e.close;
 text=e.text;texts=e.texts;word=e.word;brk_read=e.brk_read;release=e.release;run_builtin=e.run_builtin;classify=e.classify;head=e.head;
 clear_maps=e.clear_maps;leave_fixed=e.leave_fixed;drop_space=e.drop_space;without_translation=e.without_translation;load=e.load;image=e.image;
 add_map=e.add_map;file_maps=e.file_maps;stack=e.stack;allocate=e.allocate;bad=e.bad;poke=e.poke;sync=e.sync;register=e.register;warn=e.warn}
let perform native ops action=if native then E.perform ops action else F.perform(frozen ops)action
let compare label f=let raw=f false in let native=f true in check label(raw=native)
let outcome errors answer=match answer with
 | Error e->`Throw(List.map(fun error->e==error)errors,Printexc.to_string e)
 | Ok p->match Lwt.state p with
  |Lwt.Sleep->`Sleep|Lwt.Return n->`Return n
  |Lwt.Fail e->`Fail(List.map(fun error->e==error)errors,Printexc.to_string e)
let run f=try Ok(f())with error->Error error
let promise_probes ()=
 for kind=0 to 1 do for mode=0 to 7 do
 compare "head/load promise phase, payload identity, cancellation and context" (fun native->
  let error=Marker(String.make 29 'e')and next_error=Marker(String.make 31 'n')in
  let payload=String.make 127 'x'and events=ref[]in
  let log name=events:=(name,Lwt.get scope)::!events in
  let pending,wake=Lwt.task()in Lwt.on_cancel pending(fun()->log "cancel");
  let provide ()=log "provide";match mode with
   |0|7->Lwt.return payload|1->Lwt.fail error|2|3|4|6->pending|_->raise error in
  let ops={ (make_effects())with E.NativeBindings.head=(fun _ _->provide());load=(fun _ _->provide())}in
  let next text=log "next";check "head/load borrows exact payload"(text==payload);
   if mode=7 then raise next_error else E.Exec_done min_int in
  let action=if kind=0 then E.Exec_head("node",256,next)else E.Exec_load("process","node",next)in
  let answer=run(fun()->Lwt.with_value scope(Some 17)(fun()->perform native ops action))in
  let before=outcome[error;next_error]answer,List.rev !events in
  Lwt.with_value scope(Some 99)(fun()->match mode,answer with
   |2,_->Lwt.wakeup wake payload|3,_->Lwt.wakeup_exn wake error
   |4,Ok result->Lwt.cancel result|6,_->Lwt.cancel pending|_->());
  before,(outcome[error;next_error]answer,List.rev !events),Lwt.state pending=Lwt.Sleep)
 done done
let translation_probes ()=
 for mode=0 to 4 do
 compare "translation scope keeps raw callback/promise ABI and repeated invocation" (fun native->
  let events=ref[]and saved=ref None in
  let error=Marker(String.make 43 'z')in let pending,_=Lwt.task()in
  let provider body=events:=("provider",Lwt.get scope)::!events;saved:=Some body;
   match mode with
   |0->pending
   |1->Lwt.with_value scope None(fun()->ignore(body());body())
   |2->Lwt.with_value scope None(fun()->ignore(body());pending)
   |3->raise error|_->Lwt.fail error in
  let ops={(make_effects())with E.NativeBindings.without_translation=provider;
   text=(fun _ _ _->events:=("text",Lwt.get scope)::!events)}in
  let answer=run(fun()->Lwt.with_value scope(Some 17)(fun()->perform native ops(E.Exec_without_translation(E.Exec_text("p",E.Exec_exe,"text",E.Exec_done max_int)))))in
  let same=match answer with Ok p when mode=0||mode=2->p==pending|_->true in
  check "translation provider's promise is returned exactly" same;
  let first=outcome[error]answer,List.rev !events in
  let later=match !saved with None->None|Some body->Some(Lwt.with_value scope(Some 55)(fun()->Lwt.state(body())))in
  first,later,List.rev !events)
 done
let catch_probes ()=
 for mode=0 to 7 do
 compare "catch classifier/handler boundary and exception identity"(fun native->
  let first=Marker(String.make 45 'a')and second=Marker(String.make 47 'b')in
  let events=ref[]and calls=ref 0 in
  let pending,wake=Lwt.wait()in
  let ops={(make_effects())with E.NativeBindings.bad=(fun _->first);
   head=(fun _ _->pending);classify=(fun error->incr calls;events:=("classify",Lwt.get scope,error==first)::!events;
    if mode=5 then raise second else E.Exec_unknown_error error)}in
  let body()=events:=("body",Lwt.get scope,true)::!events;match mode with
   |0|3|5|6->E.Exec_bad "error"|1->E.Exec_fail first|2|4|7->E.Exec_head("n",1,(fun _->E.Exec_done 0))|_->assert false in
  let handler error=events:=("handler",Lwt.get scope,(match error with E.Exec_unknown_error e->e==first|_->false))::!events;
   if mode=3||mode=6 then raise second else if mode=4 then E.Exec_fail second else E.Exec_done 123 in
  let answer=run(fun()->Lwt.with_value scope(Some 17)(fun()->perform native ops(E.Exec_catch(body,handler))))in
  let before=outcome[first;second]answer,List.rev !events in
  if mode=2||mode=4||mode=7 then Lwt.with_value scope(Some 99)(fun()->Lwt.wakeup_exn wake first);
  check "handler failure is not reclassified"(!calls<=1);
  before,(outcome[first;second]answer,List.rev !events),!calls)
 done
let error_and_alias_probes ()=
 List.iter(fun native->
  let message=String.make 91 'm'and error=Marker(String.make 93 'e')in
  let ops={(make_effects())with E.NativeBindings.bad=(fun text->check "bad message borrowed"(text==message);error)}in
  check "bad raises exact exception synchronously"(match run(fun()->perform native ops(E.Exec_bad message))with Error e->e==error|_->false);
  check "fail returns exact exception in failed promise"(match run(fun()->perform native ops(E.Exec_fail error))with Ok p->(match Lwt.state p with Lwt.Fail e->e==error|_->false)|_->false);
  let tail()=match run(fun()->perform native ops E.Exec_tl_failure)with Error(Failure text as e)->text,e|_->failwith"tail must throw"in
  let text,error=tail()in let text2,error2=tail()in
  check "tail borrows static message but allocates fresh failure"(text="tl"&&text==text2&&error!=error2);
  let proc=String.make 101 'p'and thread=String.make 103 't'and node=String.make 107 'n'and image=String.make 109 'i'in
  let argv=[String.make 113 'a']and env=[String.make 127 'e']in
  let called=ref false in
  let ops={ops with E.NativeBindings.stack=(fun actual args vars full->called:=true;
    check "stack borrows image/argv/env/path"(actual==image&&args==argv&&vars==env&&full==node);min_int,(max_int,-1));
   register=(fun actual index value->check "register borrows thread and exact signed word"(actual==thread&&index=37&&value=min_int));
   run_builtin=(fun actual name args vars->check "builtin preserves arguments"(actual==proc&&name==node&&args==argv&&vars==env))}in
  let next sp base length=check "stack preserves nested tuple values"(sp=min_int&&base=max_int&&length= -1);E.Exec_register(thread,37,sp,E.Exec_run_builtin(proc,node,argv,env,E.Exec_done max_int))in
  let p=perform native ops(E.Exec_stack(image,argv,env,node,next))in
  check "stack callback ran before return"(!called&&Lwt.state p=Lwt.Return max_int)
 )[false;true]
let search_probes ()=
 List.iter(fun native->
  let cwd=String.make 131 'c'and path=String.make 137 'p'and full=String.make 139 'f'and node=String.make 149 'n'in
  let normalizer ~cwd:directory actual=check "normalizer raw labels and argument aliases"(directory==cwd&&actual==path);full in
  let ops={E.SearchBindings.cwd=(fun _->cwd);lookup=(fun _ _->Some node);normalize=normalizer}in
  check "normalizer kept as same function value"(ops.normalize==normalizer);
  let action=E.Find_normalize(cwd,path,(fun actual->check "normalization reply borrowed"(actual==full);E.Find_done(Some(node,actual))))in
  let result=if native then E.find ops action else F.find(frozen_search ops)action in
  check "search preserves result node/path"(match result with Some(n,p)->n==node&&p==full|_->false)
 )[false;true]
let long_work_probes ()=
 List.iter(fun native->
  let threads=List.init 100001(fun i->string_of_int i)and maps=List.init 100001(fun i->i,-i)in
  let alive=ref 0 and mapped=ref 0 in
  let ops={(make_effects())with E.NativeBindings.alive=(fun _ _->incr alive);add_map=(fun _ _ _->incr mapped)}in
  let result=perform native ops(E.Exec_end_threads(None,threads,E.Exec_map_list("p",maps,E.Exec_done 17)))in
  check "unbounded thread/map work"(!alive=100001&& !mapped=100001&&Lwt.state result=Lwt.Return 17)
 )[false;true]
(* Observe whether completed nodes and consumed payloads stay alive through
   later callbacks. Neither the fixture nor its snapshots retain the objects. *)
let lifetime_probes ()=
 compare "consumed action owner and head payload Weak lifetimes"(fun native->
  let weak=Weak.create 3 and snapshots=ref[]in
  let sample label=Gc.full_major();Gc.full_major();snapshots:=(label,List.init 3(fun i->Weak.check weak i))::!snapshots in
  let ops={(make_effects())with E.NativeBindings.text=(fun _ _ _->sample "text");
   head=(fun _ _->let value=String.make 1009 'x'in Weak.set weak 1(Some value);Lwt.return value)}in
  let[@inline never] action ()=
   let owner=String.make 1001 'p'in Weak.set weak 0(Some owner);
   E.Exec_text(owner,E.Exec_exe,"before",E.Exec_head("n",256,(fun _->
    sample "head.next";
    let tail=String.make 1013 't'in Weak.set weak 2(Some tail);
    E.Exec_text(tail,E.Exec_exe,"after",E.Exec_done 17))))in
  let result=perform native ops(action())in
  sample "returned";
  check "Weak fixture completed"(Lwt.state result=Lwt.Return 17);
  List.rev !snapshots)
let primitive_lifetime_matrix ()=
 let trials=[
  "find",(fun a b next->E.Exec_find(a,[b],"/path",(fun _->next)));
  "without_translation",(fun a _ next->E.Exec_without_translation(E.Exec_text(a,E.Exec_exe,"body",next)));
  "parent",(fun a _ next->E.Exec_parent(a,(fun _->next)));
  "builtin",(fun a _ next->E.Exec_builtin(a,(fun _->next)));
  "threads",(fun a _ next->E.Exec_threads(a,(fun _->next)));
  "same_thread",(fun a b next->E.Exec_same_thread(a,b,(fun _->next)));
  "alive",(fun a _ next->E.Exec_alive(a,false,next));
  "assign_threads",(fun a b next->E.Exec_set_threads(a,[b],next));
  "close",(fun a _ next->E.Exec_close(a,next));
  "text",(fun a b next->E.Exec_text(a,E.Exec_exe,b,next));
  "texts",(fun a b next->E.Exec_texts(a,E.Exec_env,[b],next));
  "word",(fun a _ next->E.Exec_word(a,E.Exec_brk,17,next));
  "brk_read",(fun a _ next->E.Exec_brk_read(a,(fun _->next)));
  "release",(fun a _ next->E.Exec_release(a,next));
  "builtin_run",(fun a b next->E.Exec_run_builtin(a,b,[a],[b],next));
  "head",(fun a _ next->E.Exec_head(a,256,(fun _->next)));
  "clear_maps",(fun a _ next->E.Exec_clear_maps(a,next));
  "leave_fixed",(fun a _ next->E.Exec_leave_fixed(a,next));
  "drop_space",(fun a _ next->E.Exec_drop_space(a,next));
  "load",(fun a b next->E.Exec_load(a,b,(fun _->next)));
  "image",(fun a _ next->E.Exec_image(a,(fun _->next)));
  "add_map",(fun a _ next->E.Exec_add_map(a,17,19,next));
  "file_maps",(fun a _ next->E.Exec_file_maps(a,[17,19],next));
  "stack",(fun a b next->E.Exec_stack(a,[a],[b],b,(fun _ _ _->next)));
  "poke",(fun a _ next->E.Exec_poke(17,a,next));
  "register",(fun a _ next->E.Exec_register(a,17,19,next));
  "warn",(fun a b next->E.Exec_warn(a,b,next))]in
 let failures=ref[]in
 List.iter(fun(label,build)->
  let trial native=
   let weak=Weak.create 3 and snapshots=ref[]in
   let sample phase=Gc.full_major();Gc.full_major();snapshots:=(phase,List.init 3(fun i->Weak.check weak i))::!snapshots in
   let seen value=sample "provider";value in
   let ops={(make_effects())with E.NativeBindings.search={E.SearchBindings.cwd=(fun _->sample "cwd";"directory");
     lookup=(fun _ _->sample "lookup";None);normalize=(fun ~cwd:_ _->sample "normalize";"normalized")};
    without_translation=(fun run->sample "translation";run());parent=(fun _->seen "p");builtin=(fun _->seen None);threads=(fun _->seen []);
    same_thread=(fun _ _->seen false);alive=(fun _ _->seen());assign_threads=(fun _ _->seen());close=(fun _->seen());
    text=(fun _ _ _->seen());texts=(fun _ _ _->seen());word=(fun _ _ _->seen());brk_read=(fun _->seen 0);
    release=(fun _->seen());run_builtin=(fun _ _ _ _->seen());head=(fun _ _->seen(Lwt.return "head"));
    clear_maps=(fun _->seen());leave_fixed=(fun _->seen());drop_space=(fun _->seen());load=(fun _ _->seen(Lwt.return "image"));
    image=(fun _->seen{E.exec_maps=[];exec_fixed=[];exec_break=0;exec_entry=0});add_map=(fun _ _ _->seen());file_maps=(fun _ _->seen());
    stack=(fun _ _ _ _->seen(17,(19,23)));poke=(fun _ _->seen());register=(fun _ _ _->seen());warn=(fun _ _->seen());
    sync=(fun()->sample "next")}in
   let[@inline never] action ()=
    let a=String.make 1001 'a'and b=String.make 1009 'b'in
    Weak.set weak 0(Some(Obj.repr a));Weak.set weak 1(Some(Obj.repr b));
    let action=build a b(E.Exec_sync(E.Exec_done 17))in Weak.set weak 2(Some(Obj.repr action));action in
   let result=perform native ops(action())in sample "returned";
   check "primitive fixture completes"(Lwt.state result=Lwt.Return 17);List.rev !snapshots in
  let raw=trial false and generated=trial true in
  if raw<>generated then begin
   List.iter(fun(name,rows)->List.iter(fun(phase,bits)->Printf.eprintf "%s %s %s %s\n"label name phase(String.concat ","(List.map string_of_bool bits)))rows)["raw",raw;"generated",generated];
   failures:=label::!failures
  end;
  incr count
 )trials;
 check "primitive callback owner/action lifetimes"(!failures=[])
let search_lifetime_matrix ()=
 List.iter(fun mode->
  let trial native=
   let weak=Weak.create 3 and snapshots=ref[]in
   let sample phase=Gc.full_major();Gc.full_major();snapshots:=(phase,List.init 3(fun i->Weak.check weak i))::!snapshots in
   let ops={E.SearchBindings.cwd=(fun _->sample "provider";"directory");lookup=(fun _ _->sample "provider";None);
    normalize=(fun ~cwd:_ _->sample "provider";"normalized")}in
   let next _=sample "next";E.Find_done None in
   let[@inline never] action ()=
    let a=String.make 1001 'a'and b=String.make 1009 'b'in
    Weak.set weak 0(Some(Obj.repr a));Weak.set weak 1(Some(Obj.repr b));
    let value=match mode with 0->E.Find_cwd(a,next)|1->E.Find_lookup(a,b,next)|_->E.Find_normalize(a,b,next)in
    Weak.set weak 2(Some(Obj.repr value));value in
   ignore(if native then E.find ops(action())else F.find(frozen_search ops)(action()));
   sample "returned";List.rev !snapshots in
  let raw=trial false and native=trial true in
  if raw<>native then List.iter(fun(name,rows)->List.iter(fun(phase,bits)->Printf.eprintf "search %d %s %s %s\n"mode name phase(String.concat ","(List.map string_of_bool bits)))rows)["raw",raw;"native",native];
  check "search borrowed owners/action phases"(raw=native)
 )[0;1;2]
let ()=
 promise_probes();translation_probes();catch_probes();error_and_alias_probes();search_probes();long_work_probes();lifetime_probes();primitive_lifetime_matrix();search_lifetime_matrix();
 Printf.printf"PASS: %d native exec boundary contracts: frozen adapter, exact promises/labels/aliases/exceptions, cancellation/context, scope reentry, 100001-item work and Weak lifetimes.\n" !count

let () =
  let module O = Kernel_proc_layout.Layout in
  let module P = Kernel_process in
  let module E = Kernel_exec in
  let module S = Kernel_exec_provider in
  let proc : O.proc =
    { process_state = P.initial 50 None (Stdlib.Hashtbl.create 4) (Stdlib.Hashtbl.create 4) } in
  let thread : O.thread =
    { tid=51; proc; ctx=88; clear_tid=0; alive=true; sigmask=0;
      altstack=(0,2,0); pending=[]; interrupt=None } in
  let search = S.search_effects (fun _ _ -> None) Vfs.normalize in
  proc.process_state <- P.with_cwd proc.process_state "/live";
  assert (search.E.SearchBindings.cwd proc = "/live");
  let effects = S.make search 31 32 33 34 S.builtin_of_node
    (fun _ -> ()) (fun _ -> ()) (fun _ _ _ _ -> ())
    (fun _ _ -> Lwt.return "")
    (fun _ -> ()) (fun _ -> ()) (fun body -> body ())
    (fun _ _ -> Lwt.fail Exit) (fun _ _ _ -> ()) (fun _ _ _ _ -> (0,(0,0)))
    (fun _ -> None) (fun _ _ -> ()) (fun () -> ()) (fun _ _ _ -> ()) (fun _ _ -> ()) in
  assert (effects.parent thread == proc && effects.same_thread thread thread);
  effects.alive thread false;
  assert (not thread.alive);
  effects.assign_threads proc [thread];
  assert (List.hd (effects.threads proc) == thread);
  let name = Bytes.to_string (Bytes.of_string "/program") and environ = ["VALUE=X"] in
  effects.text proc E.Exec_exe name;
  effects.texts proc E.Exec_cmdline [name];
  effects.texts proc E.Exec_env environ;
  effects.word proc E.Exec_brk_low 11;
  effects.word proc E.Exec_brk 22;
  effects.word proc E.Exec_brk_high 33;
  effects.word proc E.Exec_sigreturn 44;
  let state = proc.process_state in
  assert (state.P.proc_exe == name && List.hd state.proc_cmdline == name && state.proc_env == environ);
  assert (effects.brk_read proc = 11 && state.proc_brk = 22 && state.proc_brk_hi = 33 &&
    state.proc_sigreturn_pc = 44);
  let error = Failure name in
  (match effects.classify error with E.Exec_unknown_error value -> assert (value == error) | _ -> assert false);
  (match effects.classify (effects.bad name) with E.Exec_bad_error value -> assert (value == name) | _ -> assert false);
  (match effects.classify (Vfs.Err 109) with E.Exec_fs_error 109 -> () | _ -> assert false);
  let maps = [15,25] in
  let elf : Elf_layout.Layout.image =
    { entry=31; prog_entry=32; phdr=33; phnum=34; interp_base=35; brk=36;
      maps; fixed=[18,19,true;21,22,false] } in
  let observed = effects.image elf in
  assert (observed.exec_maps == maps && observed.exec_fixed = [18,19;21,22] &&
    observed.exec_break = 36 && observed.exec_entry = 31);
  Printf.printf "PASS: checked exec providers preserve live process aliases, exact native fault slots and ELF layout.\n"
