module F=Kernel_execution_bootstrap_frozen
module S=Kernel_execution_bootstrap_production
let require label value=if not value then failwith label
let initialize before failure=
 let events,fail,connections=if before then F.stages,F.failure,F.connections else S.stages,S.failure,S.connections in
 events:=[];connections:=[];fail:=failure;
 let ok=try(if before then let module V=F.Build()in ignore V.start_init else let module V=S.Build()in ignore V.start_init);true
 with error->if error!=(if before then F.fault else S.fault)then raise error;false in
 fail:=None;ok,List.rev !events,List.rev !connections
let ()=
 let expected=["search";"spawn-slot";"exec-slot";"dump";"prepare";"connect";"initialize"]in
 let old=initialize true None and current=initialize false None in
 require "construction phases"(old=current);
 require "original construction and link-before-initialize sensitivity"(old=(true,expected,["prepare",false,false;"connect",false,false;"initialize",true,true]));
 List.iter(fun stage->require "exact construction fault and prefix"(initialize true(Some stage)=initialize false(Some stage)))expected
module O=F.Build()
module N=S.Build()
let collect()=Gc.full_major();Gc.full_major()
let search_graph before=
 let search=Weak.create 1 and lookup=Weak.create 1 and spawn=Weak.create 1 and execute=Weak.create 1 in
 let[@inline never] prepare()=
  if before then let module V=F.Build()in
   Weak.set search 0(Some V.exec_search_effects);Weak.set lookup 0(Some(Option.get !V.lookup_seen));Weak.set spawn 0(Some V.spawn_thread_ref);Weak.set execute 0(Some V.do_execve_ref);V.find_exec
  else let module V=S.Build()in
   Weak.set search 0(Some V.exec_search_effects);Weak.set lookup 0(Some(Option.get !V.lookup_seen));Weak.set spawn 0(Some V.spawn_thread_ref);Weak.set execute 0(Some V.do_execve_ref);V.find_exec in
 let[@inline never] hold()=let find=prepare()in collect();
  require "search callback owns original dictionary and lookup"(Weak.check search 0&&Weak.check lookup 0);
  require "search callback releases unrelated runtime slots"(not(Weak.check spawn 0)&&not(Weak.check execute 0));
  let proc={Kernel_proc_layout.Layout.process_state=Kernel_process.initial 71 None(Hashtbl.create 4)(Hashtbl.create 4)}in
  ignore(Sys.opaque_identity(find proc [] "/missing"))in
 hold();collect();require "dropped search releases dictionary and lookup"(not(Weak.check search 0)&&not(Weak.check lookup 0))
let startup_graph before=
 let spawn=Weak.create 1 and execute=Weak.create 1 in
 let[@inline never] prepare()=
  if before then let module V=F.Build()in Weak.set spawn 0(Some V.spawn_thread_ref);Weak.set execute 0(Some V.do_execve_ref);V.start_init
  else let module V=S.Build()in Weak.set spawn 0(Some V.spawn_thread_ref);Weak.set execute 0(Some V.do_execve_ref);V.start_init in
 let[@inline never] hold()=let init=prepare()in collect();
  require "initializer retains effects factory spawn owner"(Weak.check spawn 0);
  require "initializer releases connected exec slot"(not(Weak.check execute 0));ignore(Sys.opaque_identity init)in
 hold();collect();require "dropped initializer releases spawn owner"(not(Weak.check spawn 0))
let ()=
 require "live exec search and original lookup defaults"(O.search_probe()=N.search_probe());
 O.default_probe();N.default_probe();search_graph true;search_graph false;startup_graph true;startup_graph false;
 require "lazy fault dump formatting and register order"(O.dump_probe()=N.dump_probe());
 require "real initial process startup"(O.startup_probe()=N.startup_probe());
 let module O2=F.Build()in let module N2=S.Build()in
 require "slot references are fresh"(O.spawn_thread_ref!=O2.spawn_thread_ref&&N.spawn_thread_ref!=N2.spawn_thread_ref&&O.do_execve_ref!=O2.do_execve_ref&&N.do_execve_ref!=N2.do_execve_ref);
 require "lookup native/bytecode closed sharing"((Option.get !O.lookup_seen==Option.get !O2.lookup_seen)=(Option.get !N.lookup_seen==Option.get !N2.lookup_seen));
 require "find function sharing"((O.find_exec==O2.find_exec)=(N.find_exec==N2.find_exec));
 List.iter(fun value->F.unsupported:=value;S.unsupported:=value;let module A=F.Build()in let module B=S.Build()in A.default_probe();B.default_probe())[min_int;-1;0;38;max_int];
 F.unsupported:=38;S.unsupported:=38;
 let old=O.allocations()and current=N.allocations()in require "exact steady-state search/dump allocation"(old=current);
 let a,b=old in Printf.printf "PASS: complete Kernel execution/bootstrap preserves phases/faults, linked slots, lookup closures/live state, borrowed native providers, negative defaults, lazy logging, init labels/resource order/promise and exact call allocation %.0f/%.0f B.\n%!"a b
