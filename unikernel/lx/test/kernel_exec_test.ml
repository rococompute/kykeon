module E=Kernel_exec
module A=Kernel_exec
module R=Ocaml_kernel_exec_reference
module P=Kernel_process
open R
let search={A.SearchBindings.cwd=(fun p->p.process_state.P.proc_cwd);lookup=(fun cwd path->R.Vfs.lookup ~cwd path);normalize=R.Vfs.normalize}
let effects={
 A.NativeBindings.search;sp_register=Guest.r_sp;pc_register=Guest.r_pc;pstate_register=Guest.r_pstate;tls_register=Guest.r_tpidr;
 parent=(fun t->t.proc);builtin=R.builtin_of_node;threads=(fun p->p.process_state.P.proc_threads);same_thread=(==);
 alive=R.set_alive;assign_threads=(fun p value->R.assign "threads" p(fun state->R.Process.with_threads state value));
 close=R.close_cloexec;text=(fun p E.Exec_exe value->R.assign "exe" p(fun state->R.Process.with_exe state value));
 texts=(fun p field value->match field with E.Exec_cmdline->R.assign "cmdline" p(fun state->R.Process.with_cmdline state value)|E.Exec_env->R.assign "env" p(fun state->R.Process.with_env state value));
 word=(fun p field value->match field with
 |E.Exec_sigreturn->R.assign "sigreturn" p(fun state->R.Process.with_sigreturn_pc state value)
 |E.Exec_brk_low->R.assign "brk.low" p(fun state->R.Process.with_brk_lo state value)
 |E.Exec_brk->R.assign "brk" p(fun state->R.Process.with_brk state value)
 |E.Exec_brk_high->R.assign "brk.high" p(fun state->R.Process.with_brk_hi state value));
 brk_read=(fun p->p.process_state.P.proc_brk_lo);release=R.release_vfork;run_builtin=R.run_builtin;
 classify=(function R.Elf.Bad m->E.Exec_bad_error m|R.Vfs.Err n->E.Exec_fs_error n|e->E.Exec_unknown_error e);
 head=R.Elf.head;clear_maps=(fun p->R.assign "maps.clear" p(fun state->R.Process.with_maps state[]));
 leave_fixed=R.leave_fixed;drop_space=R.drop_space;without_translation=(fun body->Guest.with_space None body);
 load=(fun p node->R.Elf.load ~claim:(R.claim_fixed p) ~resolve:(fun path->R.Vfs.lookup ~cwd:"/" path)node);
 image=(fun img->{E.exec_maps=img.Elf.maps;exec_fixed=List.map(fun(a,n,_)->a,n)img.Elf.fixed;exec_break=img.Elf.brk;exec_entry=img.Elf.entry});
 add_map=R.add_map;file_maps=(fun p maps->R.assign "file.maps" p(fun state->R.Process.with_fmaps state maps));
 stack=(fun img argv env full->R.Elf.setup_stack img ~argv ~envp:env ~execfn:full);
 allocate=R.Mem.alloc;bad=(fun m->R.Elf.Bad m);poke=Guest.poke;sync=Guest.sync_icache;register=R.set_reg;
 warn=(fun full message->R.Log.warn(fun f->f "execve %s: %s" full message))
}
module F=Ocaml_kernel_exec_adapter_reference
let frozen_search (e:('p,'n)A.SearchBindings.effects)={
 F.cwd=e.cwd;lookup=(fun ~cwd path->e.lookup cwd path);normalize=e.normalize}
let frozen_effects (e:('p,'t,'n,'i)A.NativeBindings.effects)={
 F.search=frozen_search e.search;
 sp_register=e.sp_register;
 pc_register=e.pc_register;
 pstate_register=e.pstate_register;
 tls_register=e.tls_register;
 parent=e.parent;
 builtin=e.builtin;
 threads=e.threads;
 same_thread=e.same_thread;
 alive=e.alive;
 set_threads=e.assign_threads;
 close=e.close;
 text=e.text;
 texts=e.texts;
 word=e.word;
 brk_read=e.brk_read;
 release=e.release;
 run_builtin=e.run_builtin;
 classify=e.classify;
 head=e.head;
 clear_maps=e.clear_maps;
 leave_fixed=e.leave_fixed;
 drop_space=e.drop_space;
 without_translation=e.without_translation;
 load=e.load;
 image=e.image;
 add_map=e.add_map;
 file_maps=e.file_maps;
 stack=e.stack;
 allocate=e.allocate;
 bad=e.bad;
 poke=e.poke;
 sync=e.sync;
 register=e.register;
 warn=e.warn;
}
let frozen_backend=ref false
let with_frozen f=Fun.protect ~finally:(fun()->frozen_backend:=false)(fun()->frozen_backend:=true;f())
let execute ops thread path argv env=if !frozen_backend then F.execute(frozen_effects ops)thread path argv env else A.execute ops thread path argv env
let find_exec ops process env path=if !frozen_backend then F.find_exec(frozen_search ops)process env path else A.find_exec_native ops process env path
let count=ref 0
let err=function Fault->"fault"|Unknown n->"unknown:"^string_of_int n|R.Elf.Bad m->"bad:"^m|R.Vfs.Err n->"fs:"^string_of_int n|e->Printexc.to_string e
let state p=match Lwt.state p with Lwt.Sleep->`Sleep|Lwt.Return n->`Return n|Lwt.Fail e->`Fail(err e)
let status=function Error e->`Throw e|Ok p->(state p:>[`Sleep|`Return of int|`Fail of string|`Throw of string])
let make_parent pid=
 let p={process_state=P.initial pid None(Hashtbl.create 8)()}in
 p.process_state<-{p.process_state with P.proc_ppid=3;proc_cwd="/cwd";proc_exe="old-exe";proc_cmdline=["old";"args"];
 proc_env=["OLD=1"];proc_brk_lo=11;proc_brk=12;proc_brk_hi=13;proc_sigreturn_pc=14;proc_status=Some 15;
 proc_reaped=true;proc_maps=[17,18];proc_fmaps=[19,20];proc_umask=0o077;proc_pgid=23;proc_fixed=[29;30];
 proc_space=31;proc_gspace=Some 32;proc_owned_space=Some((33,34),35);proc_hvm=Some 36;proc_vfork_waiter=Some 37};
 List.iter(fun n->Hashtbl.replace p.process_state.P.proc_fds n{id=80+n;cloexec=n mod 2=0;closed=false})[0;1;4];p
let make_thread p tid=
 {tid;proc=p;ctx={Guest.id=tid*10;registers=Array.init 40(fun i->tid*100+i)};alive=true;clear_tid=0x7770;sigmask=0x9988;altstack=(11,12,13);pending=[9;17]}
let process_snapshot p=
 let s=p.process_state in
 let fds=Hashtbl.fold(fun n fd acc->(n,fd.id,fd.cloexec,fd.closed)::acc)s.P.proc_fds[]|>List.sort compare in
 (s.P.proc_pid,s.proc_ppid,fds,s.proc_cwd,s.proc_exe,s.proc_cmdline,s.proc_env,s.proc_brk_lo,s.proc_brk,s.proc_brk_hi,
 s.proc_sigreturn_pc,List.map(fun t->t.tid)s.proc_threads,s.proc_status,s.proc_reaped,s.proc_vfork_waiter,s.proc_maps,s.proc_fmaps,
 s.proc_umask,s.proc_pgid,s.proc_fixed,s.proc_space,s.proc_gspace,s.proc_owned_space,s.proc_hvm)
let thread_snapshot t=t.tid,t.proc.process_state.P.proc_pid,t.ctx.id,Array.to_list t.ctx.registers,t.alive,t.clear_tid,t.sigmask,t.altstack,t.pending
let node id kind contents={R.Vfs.id;kind;contents}
let binary=node 1 R.Vfs.File "\127ELF fake"
let builtin=node 2(R.Vfs.Builtin "sh")"unused"
type config={path:string;env:string list;argv:string list;selected:R.Vfs.node;chain:R.Vfs.node list;delay:int;mode:int;head_failure:exn option;load_failure:exn option;alloc:int option;image:R.Elf.image;extra:(string*string*R.Vfs.node)list}
let base={path="prog";env=["PATH=/bin:/usr/bin";"X=Y"];argv=["prog";"a";"b"];selected=binary;chain=[];delay=0;mode=0;head_failure=None;load_failure=None;alloc=Some 0x9010;image= !(R.Elf.image);extra=[]}
let setup_entries c=
 R.Vfs.entries:=["/","/bin/prog",c.selected;"/cwd","a/prog",c.selected;"/cwd","/abs/prog",c.selected;
 "/","/prog",c.selected;"/","relative/prog",c.selected;"/","/lib/ld.so",binary];
 List.iteri(fun i n->R.Vfs.entries:= !(R.Vfs.entries)@["/cwd","/interp"^string_of_int(i+1),n])c.chain;R.Vfs.entries:=c.extra @ !(R.Vfs.entries)
let reset()=R.events:=[];R.event_index:=0;R.fault_at:=None;R.fault:=R.Fault;R.hook:=(fun _->());R.after:=(fun _->());R.pending:=[]
let capture ?failure ?(error=R.Fault)c original=
 reset();R.fault_at:=failure;R.fault:=error;R.delayed:=c.delay;R.head_error:=c.head_failure;R.load_error:=c.load_failure;R.Mem.allocated:=c.alloc;R.Elf.image:=c.image;
 let p=make_parent 7 and other=make_parent 9 in
 let t=make_thread p 10 and a=make_thread p 11 and b=make_thread p 12 and external_thread=make_thread other 13 in
 p.process_state<-P.with_threads p.process_state[t;a;t;b];other.process_state<-P.with_threads other.process_state[external_thread];
 let originals=Hashtbl.fold(fun _ fd acc->fd::acc)p.process_state.P.proc_fds[]in
 setup_entries c;
 if c.mode=16 then external_thread.tid<-t.tid;
 if c.mode=17 then t.alive<-false;
 R.after:=(fun event->match c.mode,event with
 |5,"brk.low"->p.process_state<-P.with_brk_lo p.process_state 0xabc0
 |6,"brk"->p.process_state<-P.with_brk_lo p.process_state 0xdef0
 |13,"exe"->p.process_state<-P.with_cmdline p.process_state["after-exe-args"]
 |14,"cmdline"->p.process_state<-P.with_env p.process_state["after-cmdline-env"]
 |18,"file.maps"->p.process_state<-P.with_maps p.process_state[0x800,0x400]
 |_->());
 let once=ref false in
 R.hook:=(fun event->match c.mode,event with
 |1,"lookup"->p.process_state<-P.with_cwd p.process_state "/changed-cwd"
 |2,"head"->p.process_state<-P.with_threads p.process_state[b;t;a;b]
 |3,"drop.space"->p.process_state<-P.with_threads p.process_state[b;t;b]
 |4,"sync"->p.process_state<-P.with_threads p.process_state[external_thread;t;a;external_thread]
 |5,"brk.low"->p.process_state<-P.with_brk_lo p.process_state 0xabc0
 |6,"brk"->p.process_state<-P.with_brk_lo p.process_state 0xdef0
 |7,"alive" when not !once->once:=true;p.process_state<-P.with_threads p.process_state[external_thread]
 |8,"run.builtin"->t.proc<-other;p.process_state<-P.with_env p.process_state["SIDE=EFFECT"]
 |9,"head"->t.proc<-other
 |10,"load"->p.process_state<-P.with_maps p.process_state[55,66]
 |11,"release.vfork"->p.process_state<-P.with_exe p.process_state"release-side-effect"
 |12,"stack"->p.process_state<-P.with_threads p.process_state[]
 |13,"exe"->p.process_state<-P.with_cmdline p.process_state["side-args"]
 |14,"cmdline"->p.process_state<-P.with_env p.process_state["side-env"]
 |15,"register"->t.tid<-t.tid+1
 |_->());
 let run()=if original then R.do_execve t c.path c.argv c.env else execute effects t c.path c.argv c.env in
 let answer=try Ok(Lwt.with_value R.scope(Some 700)run)with e->Error(err e)in
 let snap()=status answer,List.rev !(R.events),List.map process_snapshot[p;other],List.map thread_snapshot[t;a;b;external_thread],List.map(fun fd->fd.id,fd.closed)originals in
 let phases=ref[snap()]in
 let rec drain limit=if limit=0 then failwith"unexpected unbounded fake queue"else match !(R.pending)with
 |[]->()|(name,wake)::rest->R.pending:=rest;
  Lwt.with_value R.scope(Some 999)(fun()->
   R.events:=("wake",[],[name],Lwt.get R.scope)::!(R.events);wake());
  phases:=snap()::!phases;drain(limit-1)in
 drain 1000;List.rev !phases
let print_state=function `Sleep->"Sleep"|`Return n->"Return "^string_of_int n|`Fail e->"Fail "^e|`Throw e->"Throw "^e
let dump phases=List.iteri(fun i(status,events,_,_,_)->Printf.eprintf "phase %d %s\n"i(print_state status);
 List.iter(fun(name,ints,strings,scope)->Printf.eprintf " %s [%s] [%s] scope=%s\n"name(String.concat","(List.map string_of_int ints))(String.concat","(List.map String.escaped strings))(match scope with None->"none"|Some n->string_of_int n))events)phases
let check ?failure ?error c=
 let expected=capture ?failure ?error c true in let actual=capture ?failure ?error c false in
 let frozen=with_frozen(fun()->capture ?failure ?error c false)in
 incr count;if frozen<>actual then failwith "native exec differs from frozen adapter";
 incr count;if expected<>actual then begin
 Printf.eprintf "Exec mismatch #%d path=%S mode=%d delay=%d node=%d failure=%s error=%s\n" !count c.path c.mode c.delay c.selected.Vfs.id(match failure with None->"none"|Some n->string_of_int n)(match error with None->"fault"|Some e->err e);
 dump expected;dump actual;failwith"exec policy differs"end;expected
let last xs=List.hd(List.rev xs)
let assert_case label condition=incr count;if not condition then failwith("exec contract: "^label)
let has name events=List.exists(fun(n,_,_,_)->n=name)events
let oracle_contracts()=
 let initial=capture{base with delay=3}true in
 let(before,events,_,_,_)=List.hd initial in
 assert_case "head initially suspends in caller scope"(before=`Sleep&&has "head" events&&not(has "load" events));
 let(status,events,_,_,_)=last initial in
 assert_case "scoped load resumes and finishes"(status=`Return 0&&has "load" events&&has "release.vfork" events);
 assert_case "load/stack/register/release stay in None translation scope"(List.for_all(fun(name,_,_,scope)->not(List.mem name["load";"claim";"stack";"register";"release.vfork"])||scope=None)events);
 assert_case "resolvers run in another scope"(List.for_all(fun(name,_,_,scope)->name<>"wake"||scope=Some 999)events);
 let(status,events,_,_,_)=last(capture{base with selected=builtin}true)in
 assert_case "builtin does not load image or replace env"(status=`Return 0&&has "run.builtin" events&&not(has "head" events)&&not(has "env" events)&&not(has "maps.clear" events));
 let(status,events,_,_,_)=last(capture{base with path="missing"}true)in
 assert_case "missing path returns ENOENT without loader effects"(status=`Return(-2)&&not(has "head" events));
 let(status,events,_,_,_)=last(capture{base with head_failure=Some(R.Elf.Bad "bad") }true)in
 assert_case "loader Bad warns then returns ENOEXEC"(status=`Return(-8)&&has "warning" events);
 let(status,events,_,_,_)=last(capture{base with selected=node 3 R.Vfs.File "#!  \t\r\nignored"}true)in
 assert_case "empty hashbang returns ENOEXEC"(status=`Return(-8)&&not(has "load" events));
 let(status,_,_,_,_)=last(capture{base with selected=node 3 R.Vfs.File "#!/interp1";argv=[]}true)in
 assert_case "empty argv hashbang returns failed tl promise"(status=`Fail "Failure(\"tl\")");
 let phases=capture ~failure:1 {base with selected=builtin}true in
 let(status,_,_,_,_)=last phases in
 assert_case "builtin primitive failure remains synchronous"(status=`Throw "fault");
 let(status,events,_,_,_)=last(capture{base with alloc=None}true)in
 assert_case "trampoline allocation failure has no poke"(status=`Return(-8)&&has "warning" events&&not(has "poke" events))
let search_capture ?failure env path entries mode original=
 reset();R.fault_at:=failure;R.Vfs.entries:=entries;
 let p=make_parent 7 in
 R.hook:=(fun name->if mode=1&&name="lookup" then p.process_state<-P.with_cwd p.process_state"/changed");
 let result=try Ok(Lwt.with_value R.scope(Some 700)(fun()->
  let found=if original then R.find_exec p env path else find_exec search p env path in
  Option.map(fun(n,full)->n.Vfs.id,full)found))with e->Error(err e)in
 result,List.rev !(R.events),p.process_state.P.proc_cwd
let check_search ?failure env path entries mode=
 let expected=search_capture ?failure env path entries mode true in
 let actual=search_capture ?failure env path entries mode false in
 let frozen=with_frozen(fun()->search_capture ?failure env path entries mode false)in
 incr count;if frozen<>actual then failwith "native search differs from frozen adapter";
 incr count;if expected<>actual then begin
 Printf.eprintf"find_exec mismatch #%d path=%S mode=%d failure=%s\n" !count path mode(match failure with None->"none"|Some n->string_of_int n);
 failwith"find_exec policy differs"end;expected
let original_parts head=
 let line=match String.index_opt head '\n' with Some i->String.sub head 2(i-2)|None->String.sub head 2(String.length head-2)in
 List.filter((<>)"")(String.split_on_char ' '(String.trim line))
let script_config head=
 let extra=if String.length head>2 && String.sub head 0 2="#!" then match original_parts(String.sub head 0(min 256(String.length head)))with
 |interp::_->["/cwd",interp,builtin;"/","/bin/"^interp,builtin]|[]->[]else[]in
 {base with selected=node 3 R.Vfs.File head;path="/abs/prog";extra}
let ()=
 oracle_contracts();
 let envs=[[];["PATH="];["PATH=:a:"];["PATH=relative"];["PATH=/bin:/usr/bin"];["X=Y";"PATH=first";"PATH=second"];["PATH=";"PATH=/bin"];["PATH=/bin";"PATH=:"];["PATHX=/bin"];["PATH=\000:/bin"];["PATH=//"]]in
 let paths=["";"prog";"a/prog";"/abs/prog";"a//b";"../x";"\000";"PATH="]in
 let all_entries=["/cwd","a/prog",binary;"/cwd","/abs/prog",builtin;"/","/prog",binary;"/","/bin/prog",builtin;
  "/","/usr/bin/prog",binary;"/","relative/prog",builtin;"/cwd","a//b",binary;"/cwd","../x",builtin]in
 for subset=0 to 255 do
  let entries=List.filteri(fun i _->subset land(1 lsl i)<>0)all_entries in
  List.iter(fun env->List.iter(fun path->for mode=0 to 1 do
   ignore(check_search env path entries mode)
  done)paths)envs
 done;
 List.iter(fun env->List.iter(fun path->for mode=0 to 1 do
  let(_,events,_)=check_search env path all_entries mode in
  List.iteri(fun failure _->ignore(check_search ~failure env path all_entries mode))events
 done)paths)envs;
 let scripts=[binary;builtin;node 3 R.Vfs.File "#!  \t\r\n";node 3 R.Vfs.File "#!/interp1 -a b\nignored";
  node 3 R.Vfs.File "#!";node 3 R.Vfs.File "#!/interp1\t-a x"]in
 let images=[base.image;{R.Elf.entry=min_int;brk=max_int;maps=[];fixed=[]};
  {R.Elf.entry=max_int;brk=min_int;maps=[0,0;max_int,-1;min_int,4096];fixed=[min_int,max_int,true]}]in
 for mode=0 to 18 do for delay=0 to 3 do
  List.iter(fun selected->List.iter(fun argv->List.iter(fun alloc->List.iter(fun image->
   ignore(check{base with selected;argv;alloc;image;mode;delay;chain=[builtin]})
  )images)[None;Some 0x9010])[[];["prog"];base.argv])scripts
 done done;
 let errors=[R.Fault;R.Elf.Bad "bad\000image";R.Vfs.Err 13;R.Unknown 47]in
 for mode=0 to 18 do for delay=0 to 3 do
  List.iter(fun selected->let c={base with selected;mode;delay;chain=[builtin]}in
   let(_,events,_,_,_)=last(check c)in
   (* Wake records are test-driver events and cannot fault; event_index counts
      only actual primitive calls. Cover every primitive fault prefix. *)
   let primitives=List.filter(fun(name,_,_,_)->name<>"wake")events in
   List.iteri(fun failure _->List.iter(fun error->ignore(check ~failure ~error c))errors)primitives
  )scripts
 done done;
 for delay=0 to 3 do
  List.iter(fun head_failure->List.iter(fun load_failure->List.iter(fun selected->
   ignore(check{base with selected;delay;head_failure;load_failure;chain=[builtin]})
  )scripts)(None::List.map Option.some errors))(None::List.map Option.some errors)
 done;
 (* Cover faults in the catch handler itself, plus signed errno negation.
    These baselines reach warning, unlike a successful loader run. *)
 List.iter(fun c->for delay=0 to 3 do
  let c={c with delay}in
  let(_,events,_,_,_)=last(check c)in
  List.iteri(fun failure _->List.iter(fun error->ignore(check ~failure ~error c))errors)
   (List.filter(fun(name,_,_,_)->name<>"wake")events)
 done)[{base with head_failure=Some(R.Elf.Bad "head bad")};
       {base with load_failure=Some(R.Elf.Bad "load bad")};{base with alloc=None};
       {base with selected=node 3 R.Vfs.File "#!/interp1";chain=[builtin]}];
 List.iter(fun errno->for delay=0 to 3 do
  ignore(check{base with delay;head_failure=Some(R.Vfs.Err errno)});
  ignore(check{base with delay;load_failure=Some(R.Vfs.Err errno)})
 done)[0;-1;min_int;max_int];
 (* Every byte in both header positions, including NUL/high bytes, all trim
    bytes, embedded tabs, LF truncation and empty interpreter cases. The
    interpreter resolves to a builtin so the exact rewritten argv is visible. *)
 for first=0 to 255 do for second=0 to 255 do
  let head="#!"^String.init 2(fun i->Char.chr(if i=0 then first else second))in
  ignore(check(script_config head))
 done done;
 List.iter(fun head->for delay=0 to 3 do ignore(check{(script_config head)with delay})done)
 ["#!/interp1 -a -b\nignored";"#! /interp1\targ tail";"#!\011/interp1\011";"#!\012/interp1\012";
  "#! \t\r\n";"#!";"#";"";"#!"^String.make 400 'x';"#!/interp1 "^String.make 400 'a'];
 let chain=List.init 512(fun i->if i=511 then builtin else node(100+i)R.Vfs.File("#!/interp"^string_of_int(i+2)))in
 List.iter(fun delay->ignore(check{base with selected=node 3 R.Vfs.File "#!/interp1";chain;delay}))[0;1];
 let rng=Random.State.make[|0x45584543;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 for _=1 to 5000 do
  let brk=word()and entry=word()in
  ignore(check{base with mode=Random.State.int rng 19;delay=Random.State.int rng 4;
   image={R.Elf.entry;brk;maps=[word(),word();word(),word()];fixed=[word(),word(),Random.State.bool rng]};
   alloc=(if Random.State.int rng 5=0 then None else Some(word()));argv=(if Random.State.bool rng then[]else base.argv)})
 done;
 Printf.printf "PASS: %d exec/path differential and contract checks match original OCaml: PATH/hashbang bytes, recursive dispatch, builtin/ELF ordering, process/thread state, all primitive error prefixes, immediate/delayed failures and scoped Lwt continuations.\n" !count
