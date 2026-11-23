open Lwt.Infix
module O=Ocaml_boot_run_reference
module P=Boot_run
module A=Boot_run_adapter
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let phase ~cancel f=match try `Promise(f())with e->`Throw(Printexc.to_string e)with
 |`Throw e->"throw",Error e
 |`Promise p->let initial=O.promise_view p in(if cancel then Lwt.cancel p);initial,observe(fun()->Lwt_main.run p)
let legacy_code st=if st land 0x7f=0 then(st lsr 8)land 0xff else 128+(st land 0x7f)
let run ?fault ?(kind=0) ?(status=0) ?(timeouts=[0]) ?(consoles=[P.Console_raw])
 ?(init_mode=0) ?(timer_mode=1) ?(driver_mode=1) ?(checkpoint_mode=0) ?(read_mode=0)
 ?(workspace=None) ?(logs=true) ?(cancel=false) ?(mutate=false) ?(paths=[]) ?(wide=0) ?(deep=0) ?(payload=0) original=
 O.reset ?after:fault ~kind();O.logging:=logs;
 let tasks=ref[] and argv_seen=ref None and now_count=ref 0 and timeout_values=ref timeouts and console_values=ref consoles in
 let env=["A=1";"B=2"]in
 let track name promise=tasks:=(name,(fun()->O.promise_view promise),(fun()->Lwt.cancel promise))::!tasks;promise in
 let rec delayed count finish=if count=0 then Lwt.return(finish())else Lwt.pause() >>=fun()->delayed(count-1)finish in
 let perform name mode compute=
  O.emit(name^".start");
  let finish()=O.emit(name^".finish");compute()in
  let promise=match mode with
   |0->Lwt.return(finish())|1->delayed 1 finish|2->delayed 2 finish
   |3->let promise,_=Lwt.task()in promise
   |4->Lwt.fail(Failure(name^" failed"))|5->failwith(name^" threw")
   |_->Lwt.pause() >>=fun()->O.emit(name^".finish");Lwt.fail(Failure(name^" rejected"))in
  track name promise in
 let node id text:O.node={id;kind=O.File();text=Bytes.to_string(Bytes.of_string text)}in
 let a=node 2 "alpha"and b=node 3 "beta"and other:O.node={id=4;kind=O.Other;text=""}in
 let table=Hashtbl.create 4 in Hashtbl.add table "a"a;Hashtbl.add table "b"b;Hashtbl.add table "other"other;
 let root:O.node={id=1;kind=O.Dir table;text=""}in
 let nodes=["/tree",root;"/tree/a",a;"/tree/b",b;"/tree/other",other;"/file",a]in
 let index=Hashtbl.create(10+wide+deep)in List.iter(fun(path,node)->Hashtbl.add index path node)nodes;
 for i=1 to wide do let name=Printf.sprintf "w%05d"i in let node=node(100+i)"w"in
  Hashtbl.add table name node;Hashtbl.add index("/tree/"^name)node done;
 let parent=ref table and path=ref "/tree"in
 for i=1 to deep do let next=Hashtbl.create 1 in let child:O.node={id=30000+i;kind=O.Dir next;text=""}in
  Hashtbl.add !parent "deep"child;path:= !path^"/deep";Hashtbl.add index !path child;parent:=next done;
 if payload>0 then a.text<-String.make payload 'x';
 let last_read=ref None in
 let dump_writes=ref 0 in
 let output text=O.emit("write:"^text);if mutate&&String.ends_with ~suffix:"\n" text then begin incr dump_writes;if !dump_writes=1 then b.text<-Bytes.to_string(Bytes.of_string "changed after alpha")end in
 O.after_output:=output;
 if mutate then O.after_log:=(fun()->match !last_read with None->()|Some text->if String.length text>0 then Bytes.set(Bytes.unsafe_of_string text)0 'Z');
 let pop fallback values=match !values with []->fallback|[last]->last|first::rest->values:=rest;first in
 let ops:O.operations={
  A.image_end=(fun()->O.emit"image-end";123456);summary=O.summary;
  cols=(fun()->O.emit"cols";80);rows=(fun()->O.emit"rows";24);
  terminal=(fun rows cols->O.emit(Printf.sprintf"terminal:%d:%d"rows cols);
   let t:O.tty={id=11;rows;cols;on_change=O.noop_notify;on_output=O.quiet_output}in O.terminals:=[t];t);
  notify=(fun tty->tty.O.on_change<-O.notify);console=(fun()->O.emit"console";pop P.Console_raw console_values);
  raw_output=(fun tty->tty.O.on_output<-O.console_write);
  command=(fun()->O.emit"command";"/bin/sh -c 'hello'");
  words=(fun text->O.emit("words:"^text);let argv=["argv";text]in argv_seen:=Some argv;argv);
  log_exec=O.log_exec;
  now=(fun()->O.emit"now";incr now_count;1000000000 * !now_count);
  async=(fun body->Lwt.async(fun()->track "detached"(body())));
  sleep_ms=(fun ms->perform("sleep-ms:"^string_of_int ms)driver_mode(fun()->()));
  keys=(fun()->O.emit"keys";"type hello");
  drive=(fun tty script->O.emit("drive:"^script);tty.O.on_change();tty.on_output"driver output";Lwt.return_unit);
  stdin_null=(fun()->O.emit"stdin-null";true);cwd=(fun()->O.emit"cwd";"/work");
  init=(fun tty argv actual_env cwd stdin_null->
   O.emit(Printf.sprintf"init-args:%b:%b:%s:%b"(match !argv_seen with Some old->old==argv|None->false)(actual_env==env)cwd stdin_null);
   perform "init"init_mode(fun()->tty.O.on_change();tty.on_output"init output";O.syscalls:= !O.syscalls+7;status));
  timeout=(fun()->O.emit"timeout";pop 0 timeout_values);
  sleep_seconds=(fun seconds->perform("sleep-seconds:"^string_of_int seconds)timer_mode(fun()->()));
  pick=O.pick;elapsed=(fun start now->O.float_of_int(now-start)/.1e9);
  show_final=(fun tty->O.show_screen tty "final");log_exit=O.log_exit;log_timeout=O.log_timeout;
  checkpoint=(fun workspace->perform("checkpoint:"^string_of_int workspace)checkpoint_mode(fun()->()));
  checkpoint_error=O.checkpoint_error;
  dump_paths=(fun()->O.emit"dump-paths";paths);
  lookup=(fun path->O.emit("lookup:"^path);Hashtbl.find_opt index path);
  kind=(fun node->match node.O.kind with O.File _->P.Node_file|O.Dir table->P.Node_directory table|O.Other->P.Node_other);
  read=(fun node->perform("read:"^string_of_int node.O.id)read_mode(fun()->last_read:=Some node.text;node.text));
  entries=(fun table->O.Hashtbl.fold(fun k _ acc->k::acc)table[]);sort=O.List.sort compare;
  dump_file=O.dump_file;console_write=O.console_write;dump_missing=O.dump_missing;exit=O.exit;
 }in
 O.effects:=Some ops;
 let current={ops with A.sleep_ms=(fun ms->ignore(O.Duration.of_ms ms);ops.sleep_ms ms);
  sleep_seconds=(fun seconds->ignore(O.Duration.of_sec seconds);ops.sleep_seconds seconds)}in
 let hook= !Lwt.async_exception_hook in
 Lwt.async_exception_hook:=(fun error->O.emit("async-error:"^Printexc.to_string error));
 let outcome=Lwt.with_value O.context(Some 42)(fun()->phase ~cancel(fun()->if original then O.run 12345678 31 env workspace else A.run current 12345678 31 env workspace))in
 let observed=outcome,List.rev !(O.events),O.state(),!timeout_values,!console_values,
   List.rev_map(fun(name,view,_)->name,view())!tasks,List.rev_map(fun view->view())!(O.picks),a.text,b.text in
 O.fault_after:=None;List.iter(fun(_,_,cancel)->cancel())!tasks;Lwt.async_exception_hook:=hook;
 observed
let check ?fault ?kind ?status ?timeouts ?consoles ?init_mode ?timer_mode ?driver_mode ?checkpoint_mode ?read_mode ?workspace ?logs ?cancel ?mutate ?paths ()=
 let old=run ?fault ?kind ?status ?timeouts ?consoles ?init_mode ?timer_mode ?driver_mode ?checkpoint_mode ?read_mode ?workspace ?logs ?cancel ?mutate ?paths true in
 let fresh=run ?fault ?kind ?status ?timeouts ?consoles ?init_mode ?timer_mode ?driver_mode ?checkpoint_mode ?read_mode ?workspace ?logs ?cancel ?mutate ?paths false in
 incr checked;if old<>fresh then begin
  Printf.eprintf"Boot run mismatch #%d fault=%s\nold=%s\nnew=%s\n" !checked(match fault with None->"none"|Some n->string_of_int n)
    (let outcome,_,_,_,_,_,_,_,_=old in String.escaped(Marshal.to_string outcome[]))(let outcome,_,_,_,_,_,_,_,_=fresh in String.escaped(Marshal.to_string outcome[]));
  let _,oe,_,_,_,ot,op,_,_=old and _,ne,_,_,_,nt,np,_,_=fresh in
  let rec first i left right=match left,right with a::aa,b::bb when a=b->first(i+1)aa bb|a::_,b::_->Printf.eprintf"event %d old=%s new=%s\n"i a b|_->Printf.eprintf"event count old=%d new=%d\n"(List.length oe)(List.length ne)in first 0 oe ne;
  Printf.eprintf"tasks old=%s new=%s picks old=%s new=%s\n"(String.escaped(Marshal.to_string ot[]))(String.escaped(Marshal.to_string nt[]))(String.escaped(Marshal.to_string op[]))(String.escaped(Marshal.to_string np[]));
  failwith"boot run differs"end
let ()=
 for status=0 to 65535 do incr checked;if legacy_code status<>P.exit_code status then failwith"exit code"done;
 List.iter(fun status->incr checked;if legacy_code status<>P.exit_code status then failwith"signed exit code")
  [min_int;min_int+1;max_int;max_int-1;-1;-128;-256];
 check();check ~paths:["/tree";"/missing";"/file"]();
 List.iter(fun consoles->List.iter(fun workspace->List.iter(fun logs->
  List.iter(fun(init_mode,timer_mode,timeouts)->
   check ~consoles ~workspace ~logs ~init_mode ~timer_mode ~timeouts ~paths:["/tree";"/missing"]()
  )[0,1,[0];0,1,[1];1,0,[1];2,1,[1];1,2,[1];3,0,[1];4,0,[1];5,0,[1];6,0,[1];0,0,[1;-1];0,5,[1]])[false;true])
  [None;Some 8])[[P.Console_raw];[P.Console_quiet];[P.Console_screen;P.Console_quiet];[P.Console_quiet;P.Console_raw]];
 let fixtures=[
  (fun original fault kind->run ?fault ~kind ~paths:["/tree";"/missing"] original);
  (fun original fault kind->run ?fault ~kind ~driver_mode:0 ~init_mode:1 ~timer_mode:2 ~timeouts:[1] ~paths:["/file"] original);
  (fun original fault kind->run ?fault ~kind ~driver_mode:1 ~init_mode:2 ~timer_mode:1 ~timeouts:[1] ~workspace:(Some 2)~paths:["/tree"] original);
  (fun original fault kind->run ?fault ~kind ~driver_mode:3 ~init_mode:1 ~timer_mode:0 ~timeouts:[1]~workspace:(Some 2)~checkpoint_mode:4~read_mode:1~paths:["/tree"] original);
  (fun original fault kind->run ?fault ~kind ~driver_mode:5 ~init_mode:1 ~workspace:(Some 2)~checkpoint_mode:5~paths:["/missing";"/file"] original);
  (fun original fault kind->run ?fault ~kind ~driver_mode:6 ~init_mode:2 ~workspace:(Some 2)~checkpoint_mode:6~status:512~paths:["/tree"] original);
  (fun original fault kind->run ?fault ~kind ~driver_mode:1 ~init_mode:1 ~workspace:(Some 2)~checkpoint_mode:1~read_mode:1~paths:["/tree"]~mutate:true original);
  (fun original fault kind->run ?fault ~kind ~driver_mode:0 ~init_mode:1 ~workspace:(Some 2)~checkpoint_mode:0~read_mode:4~paths:["/file"] original);
  (fun original fault kind->run ?fault ~kind ~driver_mode:0 ~init_mode:1 ~workspace:(Some 2)~checkpoint_mode:0~read_mode:5~paths:["/file"] original);
  (fun original fault kind->run ?fault ~kind ~driver_mode:0 ~init_mode:1 ~workspace:(Some 2)~checkpoint_mode:0~read_mode:6~paths:["/file"] original);
  (fun original fault kind->run ?fault ~kind ~init_mode:3~timer_mode:3~driver_mode:3~timeouts:[1]~cancel:true original);
  (fun original fault kind->run ?fault ~kind ~init_mode:0~driver_mode:3~workspace:(Some 2)~checkpoint_mode:3~cancel:true original);
  (fun original fault kind->run ?fault ~kind ~init_mode:0~driver_mode:3~workspace:(Some 2)~read_mode:3~paths:["/file"]~cancel:true original);
  (fun original fault kind->run ?fault ~kind ~logs:false~init_mode:1~timer_mode:2~timeouts:[1]~workspace:(Some 9)~checkpoint_mode:1~paths:["/tree"] original);
 ]in
 List.iteri(fun index fixture->
  let old=fixture true None 0 and fresh=fixture false None 0 in incr checked;if old<>fresh then failwith("run fixture "^string_of_int index);
  let _,events,_,_,_,_,_,_,_=old in
  for kind=0 to 2 do for fault=0 to List.length events do
   let old=fixture true(Some fault)kind and fresh=fixture false(Some fault)kind in
   incr checked;if old<>fresh then begin Printf.eprintf"fixture=%d fault=%d kind=%d\n"index fault kind;failwith"run fault differs"end
  done done
 )fixtures;
 let random=Random.State.make[|1729;0x52554e|]in
 for _=1 to 3000 do
  let init_mode=Random.State.int random 7 and checkpoint_mode=Random.State.int random 7 and read_mode=Random.State.int random 7 in
  let init_mode,checkpoint_mode,read_mode,cancel=
   if init_mode=3 then 3,0,0,true else if checkpoint_mode=3 then 0,3,0,true else if read_mode=3 then 0,0,3,true
   else init_mode,checkpoint_mode,read_mode,false in
  check ~init_mode ~checkpoint_mode ~read_mode ~cancel
   ~driver_mode:(Random.State.int random 7)~timer_mode:(Random.State.int random 7)
   ~status:(List.nth[min_int;-1;0;1;255;256;512;max_int](Random.State.int random 8))
   ~timeouts:(List.nth[[0];[-1];[1];[1;-1];[1;0];[max_int]](Random.State.int random 6))
   ~consoles:(List.nth[[P.Console_raw];[P.Console_quiet;P.Console_screen];[P.Console_screen;P.Console_raw]](Random.State.int random 3))
   ~workspace:(if Random.State.bool random then None else Some 7)~logs:(Random.State.bool random)
   ~paths:(if Random.State.bool random then["/tree";"/missing"]else["/file"])()
 done;
 let large_fixture options=let old=options true and fresh=options false in incr checked;if old<>fresh then failwith "large dump differs"in
 large_fixture(fun original->run ~logs:false~driver_mode:3~paths:["/tree"]~wide:10000 original);
 large_fixture(fun original->run ~logs:false~driver_mode:3~paths:["/tree"]~deep:300 original);
 large_fixture(fun original->run ~driver_mode:3~paths:["/file"]~payload:(1024*1024)original);
 Printf.printf"PASS: %d boot run/timeout/checkpoint/dump output/state/effect/fault, cancellation and promise-phase cases matched\n" !checked
