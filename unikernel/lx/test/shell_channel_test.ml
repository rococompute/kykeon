module O=Ocaml_shell_channel_reference
module Frozen=Frozen_shell_channel_native
module P=Shell_channel
module A=Shell_channel
exception Fault of string
let scope=Lwt.new_key()
let checked=ref 0
let message=function Fault s->"fault:"^s|e->Printexc.to_string e
let base_io ~read ~write=Shell.make_io~read~write~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return None)()
type operation=Channel|Read|Write
let run ?(frozen=false) ?fault ?(mutation=0) ?(mode=0) ?(fd=7) ?(length=23) original operation found=
 let events=ref[]and ordinal=ref 0 and io_cell=ref None and queue=Queue.create()and raw_read=ref None and raw_write=ref None in
 let events_scope name=events:=(name,Option.value(Lwt.get scope)~default:(-1))::!events in
 let event name=let n= !ordinal in incr ordinal;events_scope name;if fault=Some n then raise(Fault name)in
 let text=Bytes.to_string(Bytes.of_string"\000raw\255payload")in
 let promise name value=
  event name;
  match mode with
  |1->raise(Fault"invocation")|2->Lwt.fail(Fault"rejection")
  |3|4|5|6->let p,w=Lwt.task()in Lwt.on_cancel p(fun()->events_scope"cancel";if mode=6 then raise(Fault"cancel-hook"));
   if mode=3||mode=4 then Queue.add(fun()->if mode=3 then Lwt.wakeup w value else Lwt.wakeup_exn w(Fault"queued"))queue;p
  |_->Lwt.return value in
 let read name n=let p=promise(name^":"^string_of_int n)("value:"^name)in raw_read:=Some p;p in
 let write name s=let p=promise(name^":"^String.escaped s^":"^string_of_bool(s==text))()in raw_write:=Some p;p in
 let a={Shell.input=read"existing-a";output=write"existing-a"}and b={Shell.input=read"existing-b";output=write"existing-b"}in
 let alt_read fd=event("alt-reader:"^string_of_int fd);read"default-alt"in
 let reader fd=event("reader:"^string_of_int fd);
  let io=Option.get !io_cell in
  (match mutation with 2->io.Shell.channels<-[fd,b]|3->io.channels<-[]|5->Obj.set_field(Obj.repr b)0(Obj.repr(read"mutated-b"))|_->());read"default"in
 let writer fd=event("writer:"^string_of_int fd);
  let io=Option.get !io_cell in
  (match mutation with 1|5->io.Shell.channels<-[fd,b]|4->Obj.set_field(Obj.repr io)0(Obj.repr alt_read)|6->io.channels<-[fd,b;fd,a]|_->());write"default"in
 let io=base_io~read:reader~write:writer in io_cell:=Some io;
 io.Shell.channels<-(if found then[fd,a;fd,b]else[fd+1,a]);
 let previous= !Lwt.async_exception_hook and async=ref[]in Lwt.async_exception_hook:=(fun exn->async:=message exn::!async);
 let result=try Lwt.with_value scope(Some 7)(fun()->match operation with
  |Channel->let selected=(if original then O.channel else if frozen then Frozen.channel else Shell.channel)io fd in
   `Channel((if selected==a then"a"else if selected==b then"b"else"default"),selected.input==a.input,selected.output==a.output)
  |Read->`Read((if original then O.read_fd else if frozen then Frozen.read_fd else Shell.read_fd)io fd length)
  |Write->`Write((if original then O.write_fd else if frozen then Frozen.write_fd else Shell.write_fd)io fd text))with exn->`Throw(message exn)in
 let state()=match result with
  |`Throw s->"throw:"^s|`Channel(name,r,w)->Printf.sprintf"channel:%s:%b:%b"name r w
  |`Read p->(match Lwt.state p with Lwt.Return s->"return:"^s|Lwt.Fail e->"fail:"^message e|Lwt.Sleep->"sleep")
  |`Write p->(match Lwt.state p with Lwt.Return()->"return:unit"|Lwt.Fail e->"fail:"^message e|Lwt.Sleep->"sleep")in
 let raw_identity=match result with `Read p->Option.exists(fun raw->p==raw)!raw_read|`Write p->Option.exists(fun raw->p==raw)!raw_write|_->false in
 let states=ref[state()]in
 while not(Queue.is_empty queue)do let wake=Queue.take queue in(try Lwt.with_value scope(Some 9)wake with exn->events_scope("wake:"^message exn));states:=state()::!states done;
 (match result with `Read p when Lwt.is_sleeping p->Lwt.cancel p|`Write p when Lwt.is_sleeping p->Lwt.cancel p|_->());states:=state()::!states;
 let channels=List.map(fun(n,c)->n,if c==a then"a"else if c==b then"b"else"other")io.channels in
 let result=List.rev !states,List.rev !events,raw_identity,channels,List.rev !async in Lwt.async_exception_hook:=previous;result,!ordinal
let check ?fault ?mutation ?mode ?fd ?length operation found=
 let old,n=run ?fault ?mutation ?mode ?fd ?length true operation found and fresh,_=run ?fault ?mutation ?mode ?fd ?length false operation found in
 let raw,_=run ~frozen:true ?fault ?mutation ?mode ?fd ?length false operation found in
 incr checked;if old<>fresh || raw<>fresh then begin
  Printf.eprintf"channel mismatch #%d found=%b mutation=%d mode=%d fault=%d\n" !checked found(Option.value mutation~default:0)(Option.value mode~default:0)(Option.value fault~default:(-1));
  let show(s,e,r,_,_)=List.iter prerr_endline s;List.iter(fun(e,k)->Printf.eprintf"%d:%s\n"k e)e;Printf.eprintf"raw=%b\n"r in show old;prerr_endline"NEW";show fresh;failwith"channel helper differs"end;n
let ()=
 List.iter(fun operation->List.iter(fun found->for mutation=0 to 6 do for mode=0 to 6 do
  let amount=check~mutation~mode operation found in for fault=0 to amount do ignore(check~mutation~mode~fault operation found)done
 done done)[false;true])[Channel;Read;Write];
 List.iter(fun fd->List.iter(fun length->List.iter(fun operation->List.iter(fun found->ignore(check~fd~length operation found))[false;true])[Channel;Read;Write])[min_int;-1;0;1;max_int])[min_int;-1;0;1;max_int];
 Printf.printf"shell channel: %d raw/frozen/public provider-order/live-table/unsafe-field/fault/scoped-promise comparisons passed\n%!" !checked
let ()=
 let events=ref[]and calls=ref 0 in let record s=events:=s::!events in
 let e={A.writer=(fun () _->record"writer";());reader=(fun () _->record"reader";());default=(fun () ()->incr calls;record"construct";2);
  channels=(fun()->record"table";[7,1]);input=(fun c->record("input:"^string_of_int c);());output=(fun _->());call_read=(fun () _->record"invoke";13);call_write=(fun () _->0)}in
 if A.read e()7 9<>13|| !calls<>1||List.rev !events<>["writer";"reader";"construct";"table";"input:1";"invoke"]then failwith"Source eager default or lookup/field/invoke ordering changed";
 Printf.printf"shell channel: default record always constructed before live lookup, even for borrowed channel\n%!"
let ()=
 let reader _=Lwt.return"reader"and writer _=Lwt.return_unit in
 List.iter(fun original->
  let io=base_io~read:(fun _->reader)~write:(fun _->writer)in
  let select=if original then O.channel else Shell.channel in
  let a=select io 9 and b=select io 9 in
  if a==b || a.Shell.input!=reader || a.output!=writer || b.input!=reader || b.output!=writer then failwith"missing channel lost fresh native record/function aliases";
  io.channels<-[9,a;9,b];
  if select io 9!=a then failwith"first duplicate channel was not borrowed";
  io.channels<-[9,b];
  let replacement _=Lwt.return"replacement"in Obj.set_field(Obj.repr a)0(Obj.repr replacement);
  if Lwt_main.run(a.input 0)<>"replacement"||select io 9!=b then failwith"staged borrowed channel alias was reconstructed or rebound"
 )[true;false];
 let io=base_io~read:(fun _->reader)~write:(fun _->writer)in
 let selected={Shell.input=reader;output=writer}in
 io.channels<-List.init 200001(fun i->i,selected);
 List.iter(fun original->Gc.full_major();let before=Gc.allocated_bytes()in
  let channel=(if original then O.channel else Shell.channel)io 200000 in let allocated=Gc.allocated_bytes()-.before in
  if channel!=selected||allocated>65536. then failwith"channel lookup rebuilt or bounded the association list";
  Printf.printf"shell channel large association original=%b allocation=%.0f\n%!"original allocated
 )[true;false];
 Printf.printf"shell channel: fresh-default/borrowed/staged record/function aliases and200001 associations passed\n%!"
let[@inline never] weak_call original write=
 let wi=Weak.create 1 and wr=Weak.create 1 and ww=Weak.create 1 and wd=Weak.create 1 and wc=Weak.create 1 in
 let input_data=String.make(1024*1024)'t'and input_weak=Weak.create 1 in Weak.set input_weak 0(Some input_data);
 let observed=ref None and read_raw,read_waker=Lwt.task()and write_raw,write_waker=Lwt.task()in
 let observe()=Gc.full_major();Gc.full_major();observed:=Some(Weak.check wi 0,Weak.check wr 0,Weak.check ww 0,Weak.check wd 0,Weak.check wc 0)in
 let result=(fun()->
  let r_marker=Bytes.make(1024*1024)'r'and w_marker=Bytes.make(1024*1024)'w'in Weak.set wr 0(Some r_marker);Weak.set ww 0(Some w_marker);
  let default_reader _=ignore(Sys.opaque_identity r_marker);Lwt.return"default"and default_writer _=ignore(Sys.opaque_identity w_marker);Lwt.return_unit in
  let io=base_io~read:(fun _->default_reader)~write:(fun _->default_writer)in Weak.set wi 0(Some io);
  let c={Shell.input=(fun _->observe();read_raw);output=(fun text->if text!=input_data then failwith"channel write copied payload";observe();write_raw)}in
  Weak.set wc 0(Some c);Weak.set wd 0(Some default_reader);io.channels<-[7,c];
  if write then `Write((if original then O.write_fd else Shell.write_fd)io 7 input_data)else `Read((if original then O.read_fd else Shell.read_fd)io 7 13))()in
 Gc.full_major();Gc.full_major();let after=Weak.check wi 0,Weak.check wr 0,Weak.check ww 0,Weak.check wd 0,Weak.check wc 0 in
 let raw_identity=match result with `Read p->p==read_raw|`Write p->p==write_raw in
 (match result with `Read p->Lwt.cancel p|`Write p->Lwt.cancel p);
 ignore(Sys.opaque_identity read_waker);ignore(Sys.opaque_identity write_waker);ignore(Sys.opaque_identity input_weak);
 Option.get !observed,after,raw_identity
let ()=
 List.iter(fun write->let old=weak_call true write and fresh=weak_call false write in
  if old<>fresh then begin
   Printf.eprintf"weak channel mismatch write=%b old=%s new=%s\n"write(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[]));
   failwith"selected channel invocation retained discarded default/io/record resources"end;
  let _,after,raw=old in if after<>(false,false,false,false,false)||not raw then failwith"weak channel/promise identity guard lost release witness"
 )[false;true];
 Printf.printf"shell channel: selected-call/default/io/record Weak lifetimes and raw promise identities passed\n%!"

let () =
  let module Original = Ocaml_shell_io_reference in
  let read _ _ = Lwt.return "read" in
  let write _ _ = Lwt.return_unit in
  let action ~cwd:_ _ ~stdin:_ = Lwt.return_none in
  let spawn ~cwd:_ ~env:_ _ ~stdin:_ ~out:_ ~err:_ = Lwt.return_none in
  let cwd = Bytes.to_string (Bytes.of_string "/borrowed") in
  let env = ["PATH", "/bin"; "HOME", cwd] in
  List.iter (fun spawn_option ->
    let expected = Original.make_io ?spawn:spawn_option ~read ~write ~cwd ~env ~action () in
    let actual = Shell.make_io ?spawn:spawn_option ~read ~write ~cwd ~env ~action () in
    assert (expected.read == read && actual.read == read);
    assert (expected.write == write && actual.write == write);
    assert (expected.action == action && actual.action == action);
    assert (expected.spawn == spawn_option && actual.spawn == spawn_option);
    assert (expected.state.state_cwd == cwd && actual.state.state_cwd == cwd);
    assert (expected.state.state_env == env && actual.state.state_env == env);
    assert (actual.state = expected.state && actual.channels = [] && not actual.piped);
    assert (Obj.size (Obj.repr actual) = Obj.size (Obj.repr expected));
    actual.piped <- true;
    assert (actual.piped && not expected.piped)
  ) [None; Some spawn];
  Printf.printf "PASS: Shell.make_io preserves borrowed callbacks, initial state and mutable storage.\n%!"
