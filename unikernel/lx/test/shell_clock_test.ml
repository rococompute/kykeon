module N=Shell_clock_native
module O=Ocaml_shell_clock_reference
module B=Shell_clock_bindings
module C=Shell_command
let checked=ref 0
let exception_text=Printexc.to_string
let run ?(clock_values=[0.;61.25]) engine category args mode mutation fault kind=
 N.reset();N.fault:=fault;N.failure:=(match kind mod 4 with 0->N.Injected 31|1->Failure"clock fault"|2->Invalid_argument"clock fault"|_->Exit);
 let pending=Queue.create()and output=Buffer.create 64 and errors=Buffer.create 64 in
 let resolve body=match mode with
 |0->body();Lwt.return_unit
 |2->Lwt.fail(N.Injected 8)
 |3->raise(N.Injected 9)
 |_->let p,w=Lwt.task()in Queue.add(fun()->if Lwt.is_sleeping p then try if mode=4 then Lwt.wakeup_exn w(N.Injected 8)else(body();Lwt.wakeup w())with error->Lwt.wakeup_exn w error)pending;p in
 let io={N.token=Bytes.make 64 'i'}in
 let out={N.o=(fun text->N.emit("stdout:"^String.escaped text);resolve(fun()->Buffer.add_string output text));e=(fun text->N.emit("stderr:"^String.escaped text);resolve(fun()->Buffer.add_string errors text))}in
 let stdin()=N.emit"stdin";Lwt.return"input"in
 let clocks=ref clock_values in
 N.Vfs.now:=(fun()->N.emit"clock";match !clocks with first::tail->clocks:=tail;first|[]->99.);
 N.command_impl:=(fun _ _~stdin:_ _->
  if mutation=1 then N.Vfs.now:=(fun()->N.emit"clock-replaced";123.5);
  match mode with 0->Lwt.return 17|2->Lwt.fail(N.Injected 8)|3->raise(N.Injected 9)
  |_->let p,w=Lwt.task()in Queue.add(fun()->if Lwt.is_sleeping p then(if mode=4 then Lwt.wakeup_exn w(N.Injected 8)else Lwt.wakeup w 17))pending;p);
 N.sleep_impl:=(fun _->resolve(fun()->()));
 let fired=ref false in
 N.hook:=(fun event->if not !fired then match mutation,event,args with
 |2,event,text::_ when String.starts_with~prefix:"parse:"event->fired:=true;if String.length text>0 then Bytes.set(Bytes.unsafe_of_string text)(String.length text-1)'m'
 |3,"clock",_->fired:=true;N.Vfs.now:=(fun()->N.emit"clock-new";(-0.))
 |_->());
 let state p=match Lwt.state p with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail e->"fail:"^exception_text e|Lwt.Sleep->"sleep"in
 let result,initial=try
  let p=Lwt.with_value N.context(Some 71)(fun()->engine io stdin out category args)in let initial=state p in
  if mode=5 then Lwt.cancel p;
  while Lwt.is_sleeping p && not(Queue.is_empty pending)do Lwt.with_value N.context(Some 93)(Queue.take pending)done;
  state p,initial
 with e->"sync:"^exception_text e,"sync"in
 N.hook:=(fun _->());N.command_impl:=(fun _ _~stdin:_ _->Lwt.return 7);N.sleep_impl:=(fun _->Lwt.return_unit);N.Vfs.now:=(fun()->0.);
 result,initial,List.rev !(N.events),Buffer.contents output,Buffer.contents errors
let check ?(mode=0)?(mutation=0)?fault?(kind=0)category args=
 incr checked;
 (* The mutable parser arguments must be independent between both engines. *)
 let copy args=List.map(fun text->Bytes.to_string(Bytes.of_string text))args in
 let old=run O.run category(copy args)mode mutation fault kind and fresh=run B.run category(copy args)mode mutation fault kind in
 if old<>fresh then failwith(Printf.sprintf"clock mismatch #%d mode=%d mutation=%d fault=%s kind=%d args=%s\nold=%s\nnew=%s"!checked mode mutation(match fault with None->"none"|Some n->string_of_int n)kind(String.concat","args)(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])))
let cases=[
 C.Builtin_uname,[[];["-a"];["-s"];["-mpio"];["-x"];["-n";"-r"];["--";"-a"];["ignored"]];
 C.Builtin_whoami,[[];["-x"]];C.Builtin_hostname,[[];["ignored"]];C.Builtin_nproc,[[];["--all"]];
 C.Builtin_id,[[];["-u"];["-un"];["-gn"];["-G"];["-Gnu"];["-n"];["--";"-u"]];
 C.Builtin_sleep,[[];[""];["0"];["-0"];["-0s"];["1.25"];["1m"];["2h"];["0.25d"];["s"];["m"];["x"];["nan"];["-nan"];["inf"];["-inf"];["0x1p2"];["1e309"];["1e-999"];[" 1s"];["1s "];["1m";"-0";"bad";"3.5s"]];
 C.Builtin_timeout,[[];["1"];["1";"cmd"];["-s";"TERM";"1";"cmd";"arg"];["--signal";"KILL";"-k";"2";"3";"cmd"];["--";"1";"cmd"];["-5";"cmd"];["-.";"cmd"];["-5x";"2";"cmd"];["-s"];["--kill-after"];["-s";"1";"cmd"];["--preserve-status";"1";"cmd"]];
 C.Builtin_time,[[];["-p"];["cmd"];["-p";"cmd";"arg"];["-p";"-p";"cmd"];["-x";"cmd"]]
]
let ()=
 List.iter(fun(category,arguments)->List.iter(fun args->
  for mode=0 to 5 do check~mode category args done;
  List.iter(fun mutation->check~mode:1~mutation category args)[1;2;3];
  let _,_,events,_,_=run O.run category(List.map(fun s->Bytes.to_string(Bytes.of_string s))args)0 0 None 0 in
  for kind=0 to 3 do for fault=0 to List.length events do check~fault~kind category args done done
 )arguments)cases;
 Printf.printf"shell clock: %d exact-original/production bytes, float-box bits/identity, ordered faults, async/cancel/context comparisons passed\n%!"!checked

let ()=
 let clock_cases=[0.,(-0.);(-0.),0.;(-0.),(-0.);1.,infinity;1.,neg_infinity;nan,1.;1.,nan;1e308,(-1e308);Int64.float_of_bits 1L,0.;0.,Int64.float_of_bits 0x7ff8000000000011L]in
 List.iter(fun(start,finish)->
  let values()=[Int64.float_of_bits(Int64.bits_of_float start);Int64.float_of_bits(Int64.bits_of_float finish)]in
  let old=run~clock_values:(values())O.run C.Builtin_time["cmd"]0 0 None 0 in
  let fresh=run~clock_values:(values())B.run C.Builtin_time["cmd"]0 0 None 0 in
  if old<>fresh then failwith"time signed-zero/NaN/overflow clock behavior changed"
 )clock_cases;
 Printf.printf"shell clock: exact NaN/signed-zero/subnormal/overflow clock scalar and render order preserved\n%!"

let delegation_alias engine category args offset=
 N.reset();let io={N.token=Bytes.empty}and out={N.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
 let rec suffix n xs=if n=0 then xs else suffix(n-1)(List.tl xs)in let expected=suffix offset args in
 let gate,_=Lwt.task()in let seen=ref false in
 N.command_impl:=(fun _ cmd~stdin:_ _->seen:=true;if cmd!=expected then failwith"command list tail was copied";gate);
 let p=engine io(fun()->Lwt.return"")out category args in let direct=p==gate in
 Lwt.cancel p;N.reset();!seen,direct
let ()=List.iter(fun(category,args,offset)->
 let old=delegation_alias O.run category args offset and fresh=delegation_alias B.run category args offset in
 if old<>fresh || not(fst fresh)then failwith"delegation alias/promise identity changed";
 if category=C.Builtin_timeout && not(snd fresh)then failwith"timeout acquired a duration race"
 )[C.Builtin_timeout,["1";"cmd";"arg"],1;C.Builtin_timeout,["-s";"TERM";"-k";"2";"3";"cmd"],5;C.Builtin_time,["cmd";"arg"],0;C.Builtin_time,["-p";"cmd";"arg"],1];
 Printf.printf"shell clock: original command-list tails and timeout direct promise identity preserved\n%!"

let message_alias engine category args=
 N.reset();let messages=ref[]in let io={N.token=Bytes.empty}in
 let collect text=messages:=text::!messages;Lwt.return_unit in let out={N.o=collect;e=collect}in
 ignore(Lwt_main.run(engine io(fun()->Lwt.return"")out category args));let first=List.hd !messages in
 let initial=first.[0]in Bytes.set(Bytes.unsafe_of_string first)0 'Q';
 let result=try
  ignore(Lwt_main.run(engine io(fun()->Lwt.return"")out category args));let second=List.hd !messages in first==second,second.[0]
 with error->Bytes.set(Bytes.unsafe_of_string first)0 initial;raise error in
 Bytes.set(Bytes.unsafe_of_string first)0 initial;N.reset();result
let ()=List.iter(fun(category,args,static)->
 let old=message_alias O.run category args and fresh=message_alias B.run category args in
 if old<>fresh || fst fresh<>static || (static && snd fresh<>'Q')then failwith"raw static/dynamic output string sharing changed"
 )[C.Builtin_whoami,[],true;C.Builtin_hostname,[],true;C.Builtin_nproc,[],true;C.Builtin_timeout,[],true;C.Builtin_id,[],false;C.Builtin_id,["-un"],false;C.Builtin_uname,[],false;C.Builtin_uname,["-a"],false];
 Printf.printf"shell clock: raw literal pooling and dynamic message freshness/unsafe mutation preserved\n%!"

let callback_lifetime engine category output_phase=
 N.reset();let gate,_=Lwt.task()in let command_gate,_=Lwt.task()in
 let io_owner=Weak.create 1 and stdin_owner=Weak.create 1 and out_owner=Weak.create 1 and peer_owner=Weak.create 1 and arg_owner=Weak.create 1 and clock_owner=Weak.create 1 in
 let clock=(fun()->let start=Stdlib.float_of_string"17.5"in Weak.set clock_owner 0(Some start);let value=ref(Some start)in fun()->N.emit"clock";match !value with Some start->value:=None;start|None->61.5)()in
 N.Vfs.now:=clock;
 N.command_impl:=(fun _ _~stdin:_ _->if output_phase then Lwt.return 17 else command_gate);
 N.sleep_impl:=(fun _->gate);
 let p=(fun()->
  let io={N.token=Bytes.make(1024*1024)'i'}in Weak.set io_owner 0(Some io);
  let input=Bytes.make(1024*1024)'s'in Weak.set stdin_owner 0(Some input);let stdin()=ignore(Sys.opaque_identity input);Lwt.return"stdin"in
  let peer=Bytes.make(1024*1024)'o'in Weak.set peer_owner 0(Some peer);
  let out={N.o=(fun _->ignore(Sys.opaque_identity peer);gate);e=(fun _->gate)}in Weak.set out_owner 0(Some out);
  let large=String.make(1024*1024)'a'in Weak.set arg_owner 0(Some large);
  let args=match category with C.Builtin_time->["-p";"cmd";large]|C.Builtin_timeout->["1";"cmd";large]|C.Builtin_sleep->["0"]|_->[large]in
  engine io stdin out category args)()in
 N.float_boxes:=[];N.events:=[];N.last_timer:=None;N.hook:=(fun _->());
 if not(Lwt.is_sleeping p)then failwith"lifetime scenario did not reach pending native provider";
 Gc.full_major();Gc.full_major();
 let state()=Weak.check io_owner 0,Weak.check stdin_owner 0,Weak.check out_owner 0,Weak.check peer_owner 0,Weak.check arg_owner 0,Weak.check clock_owner 0 in
 let pending=state()in Lwt.cancel p;Gc.full_major();Gc.full_major();let cancelled=state()in
 ignore(Sys.opaque_identity p);N.reset();pending,cancelled
let ()=List.iter(fun(category,phase)->
 let old=callback_lifetime O.run category phase and fresh=callback_lifetime B.run category phase in
 if old<>fresh then failwith(Printf.sprintf"raw callback owner/argv/float lifetime mismatch phase=%b old=%s new=%s"phase(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])))
 )[C.Builtin_time,false;C.Builtin_time,true;C.Builtin_timeout,false;C.Builtin_sleep,true;C.Builtin_whoami,true;C.Builtin_hostname,true;C.Builtin_id,true];
 Printf.printf"shell clock: raw io/stdin/output-peer/argv/start-float Weak lifetimes match across native callback phases\n%!"

let ()=
 let count=ref 0 in
 for a=0 to 255 do for b=0 to 255 do
  let candidate=String.init 3(function 0->'-'|1->Char.chr a|_->Char.chr b)in
  let old=run O.run C.Builtin_timeout[candidate;"cmd"]0 0 None 0 in
  let fresh=run B.run C.Builtin_timeout[candidate;"cmd"]0 0 None 0 in
  if old<>fresh then failwith"two-byte timeout suffix grammar differs";incr count
 done done;
 Printf.printf"shell clock: %d complete short-byte timeout grammar comparisons passed\n%!"!count

let ()=List.iter(fun args->
 let _,_,events,_,_=run O.run C.Builtin_time args 1 0 None 0 in
 for kind=0 to 3 do for fault=0 to List.length events do check~mode:1~fault~kind C.Builtin_time args done done
 )[[];["cmd"];["-p";"cmd";"arg"]];
 Printf.printf"shell clock: delayed command/output fault prefixes preserve saved Lwt context and failure scope\n%!"

let () =
 let module Frozen = Shell_clock_adapter in
 let module Checked = Shell_clock in
 let marker = N.Injected 155 in
 let run call =
  let context = Lwt.new_key () in
  let observed = ref [] in
  let input, resolve = Lwt.wait () in
  let command _ = observed := Lwt.get context :: !observed; input in
  let render _ = observed := Lwt.get context :: !observed; raise marker in
  let result = Lwt.with_value context (Some 40) (fun () -> call command render) in
  let pending = Lwt.is_sleeping result in
  Lwt.with_value context (Some 60) (fun () -> Lwt.wakeup resolve 21);
  let same = match Lwt.state result with Lwt.Fail error -> error == marker | _ -> false in
  pending,same,List.rev !observed
 in
 let frozen command render =
  Frozen.time (fun () -> 40) command
    {now=(fun () -> 60);subtract=(-);render;emit=(fun _ -> Lwt.return_unit)} ["cmd"] in
 let checked command render =
  Checked.time (fun () -> 40) command
    {now=(fun () -> 60);subtract=(-);render;emit=(fun _ -> Lwt.return_unit)} ["cmd"] in
 let old = run frozen and fresh = run checked in
 if fresh <> old || fresh <> (true,true,[Some 40;Some 40]) then
  failwith "frozen time changed pending stage, callback context or exception identity";
 print_endline "PASS: frozen time retains exact pending stage, context and exception identity."
