module N=Kernel_envelope_native
module O=Ocaml_kernel_envelope_reference
module B=Kernel_envelope_production
let checked=ref 0
let install_world fixture=
 let p=N.process 17 in let th=N.thread p in
 let socket={N.stype=(if fixture mod 2=0 then 1 else 2);serr=fixture-2;token=Bytes.make 32 's'}in
 let kind=match fixture mod 5 with 0->None|1->Some N.Other|2->Some(N.Sockpair{creator_pid=103;token=Bytes.make 32 'p'})|_->Some(N.Sock socket)in
 let fd=Option.map(fun kind->N.install p 7 kind "/workspace")kind in
 N.Real_table.replace N.strings 7 "plain/path";
 N.Real_table.replace N.memory 64 (match fixture mod 7 with 0->(-1)|1->0|2->1|3->4|4->7|5->12|_->32);
 p,th,socket,fd
let snapshot p th socket fd result=
 let kind=function N.Sock k->Printf.sprintf"sock:%d:%d"k.N.stype k.N.serr|N.Sockpair s->"pair:"^string_of_int s.creator_pid|N.Other->"other"in
 let entries p=N.Real_table.fold(fun n fd xs->(n,kind fd.N.obj.N.k,fd.N.obj.N.opath)::xs)p.N.process_state.N.Process.proc_fds[]|>List.sort compare in
 result,List.rev !(N.events),List.rev !(N.messages),Array.to_list th.N.arguments,p.N.process_state.N.Process.proc_pid,th.N.proc.N.process_state.N.Process.proc_pid,th.N.tid,socket.N.serr,
 Option.map(fun fd->kind fd.N.obj.N.k,fd.N.obj.N.opath)fd,entries p,
 (N.Real_table.fold(fun k v xs->(k,v)::xs)N.memory[]|>List.sort compare),
 (N.Real_table.fold(fun k () xs->k::xs)N.nsys[]|>List.sort compare)
let setup_hook mutation p th socket fd=
 let fired=ref false in
 N.hook:=(fun event->
  if not !fired then match mutation,event with
  |1,"arg:0"->fired:=true;th.N.proc<-N.process 999;p.N.process_state<-{p.N.process_state with N.Process.proc_pid=73}
  |2,"arg:4"->fired:=true;socket.N.serr<-98;(match fd with Some fd->fd.N.obj.N.k<-N.Sock{N.stype=9;serr=88;token=Bytes.empty}|_->())
  |3,"info"->fired:=true;p.N.process_state<-{p.N.process_state with N.Process.proc_pid=74};th.N.tid<-84;N.trace:=false;(match fd with Some fd->fd.N.obj.N.opath<-"/changed"|_->())
  |4,"warn"->fired:=true;p.N.process_state<-{p.N.process_state with N.Process.proc_pid=75};N.Real_table.remove N.nsys 123
  |5,"arg:4"->fired:=true;th.N.arguments.(3)<-0;th.N.arguments.(2)<-3;th.N.arguments.(1)<-1
  |6,"replace:123"->fired:=true;N.Real_table.replace N.nsys 456();p.N.process_state<-{p.N.process_state with N.Process.proc_pid=76}
  |7,"cstring:7"->fired:=true;N.trace:=not !(N.trace)
  |8,"arg:4"->fired:=true;(match fd with Some fd->(match fd.N.obj.N.k with
    |N.Sockpair _->Obj.set_field(Obj.repr fd.N.obj.N.k)0(Obj.repr 999)
    |N.Sock payload->Obj.set_field(Obj.repr payload)0(Obj.repr 9);payload.N.serr<-97
    |_->())|_->())
  |_->())
let run_socket engine fixture level option mutation defer filter fault kind=
 N.reset();let p,th,socket,fd=install_world fixture in
 th.N.arguments.(1)<-level;th.N.arguments.(2)<-option;
 N.defer_log:=defer;N.filter_log:=filter;setup_hook mutation p th socket fd;N.fault:=fault;N.fault_kind:=kind;
 let result=try let promise=Lwt.with_value N.context(Some 71)(fun()->engine th 123 N.Dispatch.Sys_getsockopt)in
  match Lwt.state promise with Lwt.Return value->"return:"^string_of_int value|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"
 with e->"sync:"^Printexc.to_string e in
 N.hook:=(fun _->());snapshot p th socket fd result
let compare_socket ?fault?(kind=0)fixture level option mutation=
 incr checked;
 let old=run_socket O.syscall fixture level option mutation false false fault kind and fresh=run_socket B.syscall fixture level option mutation false false fault kind in
 if old<>fresh then failwith(Printf.sprintf"socket envelope mismatch #%d fixture=%d level=%d opt=%d mutation=%d fault=%s old=%s new=%s"!checked fixture level option mutation(match fault with None->"none"|Some n->string_of_int n)(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])))
let run_path engine text traced deferred filtered mutation fault kind=
 N.reset();let p,th,socket,fd=install_world 3 in N.trace:=traced;N.defer_log:=deferred;N.filter_log:=filtered;
 let text=Bytes.to_string(Bytes.of_string text)in N.Real_table.replace N.strings 7 text;
 setup_hook mutation p th socket fd;N.fault:=fault;N.fault_kind:=kind;
 let result=try
  let value=Lwt.with_value N.context(Some 71)(fun()->engine th 123 0)in
  p.N.process_state<-{p.N.process_state with N.Process.proc_pid=91};th.N.tid<-92;
  if String.length text>0 then Bytes.set(Bytes.unsafe_of_string text)0 'X';
  List.iter(fun callback->Lwt.with_value N.context(Some 93)callback)!(N.deferred);
  "path:"^value^":"^string_of_bool(value==text)
 with e->"sync:"^Printexc.to_string e in
 N.hook:=(fun _->());snapshot p th socket fd result
let compare_path ?fault?(kind=0)text traced defer filter mutation=
 incr checked;let old=run_path O.path text traced defer filter mutation fault kind and fresh=run_path B.path text traced defer filter mutation fault kind in
 if old<>fresh then failwith(Printf.sprintf"path envelope mismatch #%d path=%s trace=%b defer=%b filter=%b mutation=%d fault=%s old=%s new=%s"!checked(String.escaped text)traced defer filter mutation(match fault with None->"none"|Some n->string_of_int n)(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])))
let run_unknown engine known defer filter mutation fault kind=
 N.reset();let p,th,socket,fd=install_world 3 in if known then N.Real_table.replace N.nsys 123();
 N.defer_log:=defer;N.filter_log:=filter;setup_hook mutation p th socket fd;N.fault:=fault;N.fault_kind:=kind;
 let result=try
  let values=List.init 2(fun _->let promise=Lwt.with_value N.context(Some 71)(fun()->engine th 123 N.Dispatch.Sys_unknown)in
   match Lwt.state promise with Lwt.Return n->n|Lwt.Fail e->raise e|Lwt.Sleep->failwith"unexpected unknown wait")in
  p.N.process_state<-{p.N.process_state with N.Process.proc_pid=95};
  List.iter(fun callback->Lwt.with_value N.context(Some 96)callback)!(N.deferred);
  String.concat","(List.map string_of_int values)
 with e->"sync:"^Printexc.to_string e in
 N.hook:=(fun _->());snapshot p th socket fd result
let compare_unknown ?fault?(kind=0)known defer filter mutation=
 incr checked;let old=run_unknown O.syscall known defer filter mutation fault kind and fresh=run_unknown B.syscall known defer filter mutation fault kind in
 if old<>fresh then failwith(Printf.sprintf"unknown envelope mismatch #%d known=%b defer=%b filter=%b mutation=%d fault=%s old=%s new=%s"!checked known defer filter mutation(match fault with None->"none"|Some n->string_of_int n)(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])))
let ()=
 for fixture=0 to 9 do List.iter(fun level->List.iter(fun option->
  List.iter(fun mutation->compare_socket fixture level option mutation)[0;1;2;5;8];
  let _,events,_,_,_,_,_,_,_,_,_,_=run_socket O.syscall fixture level option 0 false false None 0 in
  for kind=0 to 2 do for fault=0 to List.length events do compare_socket~fault~kind fixture level option 0 done done
 )[0;3;4;7;8;17;39;99])[(-1);0;1;6]done;
 List.iter(fun text->List.iter(fun traced->List.iter(fun defer->List.iter(fun filter->
  List.iter(fun mutation->compare_path text traced defer filter mutation)[0;1;3;7];
  let _,events,_,_,_,_,_,_,_,_,_,_=run_path O.path text traced defer filter 0 None 0 in
  for kind=0 to 2 do for fault=0 to List.length events do compare_path~fault~kind text traced defer filter 0 done done
 )[false;true])[false;true])[false;true])
 ["";"plain/path";"/proc/self/fd/7/rest";"/proc/0017/fd/+7/a/b";"/proc/self/fd/7";"/proc/self/fd/bad/rest";"/proc/self/fd/99/rest";"/proc/self/fd/7/";"\000\255/path"];
 List.iter(fun known->List.iter(fun defer->List.iter(fun filter->
  List.iter(fun mutation->compare_unknown known defer filter mutation)[0;1;4;6];
  let _,events,_,_,_,_,_,_,_,_,_,_=run_unknown O.syscall known defer filter 0 None 0 in
  for kind=0 to 2 do for fault=0 to List.length events do compare_unknown~fault~kind known defer filter 0 done done
 )[false;true])[false;true])[false;true];
 Printf.printf"kernel envelope: %d raw-original/actual-production ordered state, bytes, fault, context and unsafe-alias comparisons passed\n%!"!checked

let socket_lifetime engine=
 N.reset();N.retain_clear:=true;
 let wp=Weak.create 1 and wt=Weak.create 1 and wd=Weak.create 1 and ws=Weak.create 1 in
 let result=(fun()->let p=N.process 17 in let th=N.thread p in let socket={N.stype=1;serr=8;token=Bytes.make(1024*1024)'s'}in let fd=N.install p 7(N.Sock socket)"/socket"in
  Weak.set wp 0(Some p);Weak.set wt 0(Some th);Weak.set wd 0(Some fd);Weak.set ws 0(Some socket);
  engine th 123 N.Dispatch.Sys_getsockopt)()in
 N.hook:=(fun _->());Gc.full_major();Gc.full_major();
 let retained=Weak.check wp 0,Weak.check wt 0,Weak.check wd 0,Weak.check ws 0 in
 let clear=Option.get !(N.retained_clear)in clear();N.retained_clear:=None;
 ignore(Sys.opaque_identity clear);ignore(Sys.opaque_identity result);retained
let log_lifetime engine path=
 N.reset();N.trace:=true;N.defer_log:=true;
 let wp=Weak.create 1 and wt=Weak.create 1 and wtext=Weak.create 1 in
 let result=(fun()->let p=N.process 17 in let th=N.thread p in let text=String.make(1024*1024)'t'in
  N.Real_table.replace N.strings 7 text;Weak.set wp 0(Some p);Weak.set wt 0(Some th);Weak.set wtext 0(Some text);
  if path then ignore(engine th true)else ignore(engine th false))()in
 N.Real_table.clear N.strings;N.hook:=(fun _->());Gc.full_major();Gc.full_major();
 let retained=Weak.check wp 0,Weak.check wt 0,Weak.check wtext 0 in
 N.deferred:=[];Gc.full_major();Gc.full_major();let released=Weak.check wp 0,Weak.check wt 0,Weak.check wtext 0 in
 ignore(Sys.opaque_identity result);retained,released
let ()=
 let old=socket_lifetime O.syscall and fresh=socket_lifetime B.syscall in
 if old<>fresh || fresh<>(false,false,false,true)then failwith"canonical socket clear closure retains unrelated process/thread/descriptor";
 List.iter(fun path->
  let wrap syscall path_call th path=if path then ignore(path_call th 123 0)else ignore(syscall th 123 N.Dispatch.Sys_unknown)in
  let old=log_lifetime(wrap O.syscall O.path)path and fresh=log_lifetime(wrap B.syscall B.path)path in
  if old<>fresh then failwith"raw lazy logging capture lifetime mismatch";
  let expected=if path then((true,true,true),(false,false,false))else((true,false,false),(false,false,false))in
  if fresh<>expected then failwith"lazy logger lifetime witness ineffective"
 )[false;true];
 N.reset();Printf.printf"kernel envelope: raw deferred logger and payload-only clear-closure Weak lifetimes match\n%!"

let failed_warning_is_memoized engine=
 N.reset();let p=N.process 17 in let th=N.thread p in
 N.hook:=(fun event->if event="warn"then raise(N.Injected 99));
 let first=try ignore(engine th 123 N.Dispatch.Sys_unknown);false with N.Injected 99->true in
 let stored=N.Real_table.mem N.nsys 123 in N.hook:=(fun _->());
 let status=Lwt_main.run(engine th 123 N.Dispatch.Sys_unknown)in
 let warnings=List.filter(fun(_,event)->event="warn")!(N.events)|>List.length in
 first,stored,status,warnings
let ()=
 let old=failed_warning_is_memoized O.syscall and fresh=failed_warning_is_memoized B.syscall in
 if old<>fresh || fresh<>(true,true,(-38),1)then failwith"failed warning lost once-only memoization";
 N.reset();Printf.printf"kernel envelope: warning fault preserves memoized syscall membership\n%!"

let socket_mid_argument_lifetime engine=
 N.reset();let p=N.process 17 in let th=N.thread p in
 let descriptor=Weak.create 1 and payload=Weak.create 1 and observed=ref None in
 (fun()->let socket={N.stype=1;serr=8;token=Bytes.make(1024*1024)'s'}in
  let fd=N.install p 7(N.Sock socket)"/socket"in Weak.set descriptor 0(Some fd);Weak.set payload 0(Some socket))();
 N.hook:=(fun event->if event="arg:4"then begin
  N.Real_table.clear p.N.process_state.N.Process.proc_fds;Gc.full_major();Gc.full_major();
  observed:=Some(Weak.check descriptor 0,Weak.check payload 0)
 end);
 ignore(engine th 123 N.Dispatch.Sys_getsockopt);N.hook:=(fun _->());Option.get !observed
let ()=
 let old=socket_mid_argument_lifetime O.syscall and fresh=socket_mid_argument_lifetime B.syscall in
 if old<>fresh || fresh<>(false,true)then failwith"socket snapshot retains descriptor or loses selected payload before arg4";
 N.reset();Printf.printf"kernel envelope: at arg4 detached descriptor freed, captured socket payload retained\n%!"

(* Replacing the thread's process during arg0 drops the original process owner.
   After lookup/snapshot, only the selected Internet payload may remain live. *)
let swapped_process_lifetime engine internet=
 N.reset();let original=Weak.create 1 and descriptor=Weak.create 1 and payload=Weak.create 1 and observed=ref None in
 let th=(fun()->let p=N.process 17 in
  let kind=if internet then(let socket={N.stype=1;serr=8;token=Bytes.make(1024*1024)'s'}in Weak.set payload 0(Some socket);N.Sock socket)else N.Other in
  let fd=N.install p 7 kind "/socket"in Weak.set original 0(Some p);Weak.set descriptor 0(Some fd);N.thread p)()in
 N.hook:=(fun event->if event="arg:0"then th.N.proc<-N.process 999
  else if event="arg:4"then begin Gc.full_major();Gc.full_major();observed:=Some(Weak.check original 0,Weak.check descriptor 0,Weak.check payload 0)end);
 ignore(engine th 123 N.Dispatch.Sys_getsockopt);N.hook:=(fun _->());Option.get !observed
let ()=List.iter(fun internet->
 let old=swapped_process_lifetime O.syscall internet and fresh=swapped_process_lifetime B.syscall internet in
 let expected = match Sys.backend_type with
  | Native -> (false,false,internet)
  | Bytecode -> (true,true,internet)
  | Other _ -> failwith "unsupported backend for the socket scope witness"
 in
 if old<>fresh || fresh<>expected then failwith(Printf.sprintf"socket argument scope mismatch internet=%b old=%s new=%s"internet(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])));
 Printf.printf"kernel envelope: replaced process, fd and socket payload match raw lifetime before arg4; internet=%b\n%!"internet
 )[false;true]

let noop_identity_matrix engine=
 let callback fixture=
  N.reset();N.retain_clear:=true;let _,th,_,_=install_world fixture in
  ignore(engine th 123 N.Dispatch.Sys_getsockopt);Option.get !(N.retained_clear)in
 let callbacks=List.map callback[0;1;2;0;1;2]in
 List.map(fun a->List.map(fun b->a==b)callbacks)callbacks
let ()=
 let old=noop_identity_matrix O.syscall and fresh=noop_identity_matrix B.syscall in
 if old<>fresh then failwith"canonical no-op clear callback role sharing differs from raw original";
 let witness = match Sys.backend_type with
  | Native -> fun i j -> i mod 3 = j mod 3
  | Bytecode -> Int.equal
  | Other _ -> failwith "unsupported backend for the no-op identity witness"
 in
 List.iteri (fun i row -> List.iteri (fun j shared ->
  if shared <> witness i j then failwith (Printf.sprintf "no-op callback identity differs at %d,%d (%b)" i j shared)
 ) row) fresh;
 N.reset();Printf.printf"kernel envelope: missing/other/pair callback identity matches the original backend\n%!"

let () =
 let module Frozen = Kernel_envelope_adapter in
 let module Checked = Kernel_envelope in
 let fault = N.Injected 128 in
 let text = Bytes.to_string (Bytes.make 4096 'p') in
 let run call fail =
  let phases = ref [] in
  let record event =
   phases := (event,Lwt.get N.context) :: !phases;
   if fail && event = "info" then raise fault
  in
  let arg i = record "arg"; i + 1 in
  let cstring address = record "cstring"; assert (address = 4); text in
  let trace () = record "trace"; true in
  let info value = record "info"; assert (value == text) in
  let expand value = record "expand"; value in
  let result = Lwt.with_value N.context (Some 99) (fun () ->
   try call arg cstring trace info expand == text with error -> error == fault
  ) in
  result,List.rev !phases
 in
 let frozen arg cstring trace info expand =
  Frozen.path_arg {arg;cstring;trace;info;expand} 3 in
 let checked path_arg_read cstring trace info expand =
  Checked.path_arg {path_arg_read;cstring;trace;info;expand} 3 in
 List.iter (fun fail ->
  let old = run frozen fail and fresh = run checked fail in
  if old <> fresh || not (fst fresh) then failwith "frozen path scope or identity changed"
 ) [false;true];
 print_endline "PASS: exact frozen path payload and exception identities and saved context."
