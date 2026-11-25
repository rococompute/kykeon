open Lwt.Infix
module S=Shell
module C=Shell.Command
module A=Shell_utilities_adapter
module P=Shell_utilities
exception Probe_failure of int
exception Driver_failure of string
let check condition message=if not condition then failwith message
let count=ref 0
let gc()=Gc.full_major();Gc.full_major()
let io()=S.make_io ~read:(fun _ _->Lwt.return "") ~write:(fun _ _->Lwt.return_unit)
 ~cwd:"/" ~env:["INITIAL","kept"] ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()
let outcome=function
 |Lwt.Return status->`Return status|Lwt.Fail error->`Fail(Printexc.to_string error)|Lwt.Sleep->`Sleep
let original=Ocaml_shell_utilities_reference.run
let production=Shell_utilities_production.run
let frozen io (out : S.out) utility args =
 let stdout text = out.o text and stderr text = out.e text in
 match utility with
 | C.Builtin_echo -> A.echo A.native_strings Shell_utilities_probe.echo_escapes ~stdout args
 | C.Builtin_printf -> A.printf Shell_utilities_probe.printf_format ~assign:(S.set_var io) ~stdout ~stderr args
 | C.Builtin_basename -> A.basename A.native_strings ~stdout ~stderr args
 | C.Builtin_dirname -> A.dirname A.native_strings ~stdout ~stderr args
 | _ -> invalid_arg "utility frozen command"
let reset_hooks()=Shell_utilities_probe.format_hook:=S.printf_format;Shell_utilities_probe.escapes_hook:=S.echo_escapes
let observe engine utility args mode=
 let io=io()in let trace=ref[]and queue=Queue.create()and writes=ref 0 and promises=ref[]in
 let add k text=trace:=(k,text)::!trace in
 let callback stream text=
  incr writes;add stream text;
  let number= !writes in
  let pending fail=
   let promise,resolver=Lwt.task()in promises:=promise::!promises;
   Queue.add(fun()->if Lwt.is_sleeping promise then if fail then Lwt.wakeup_exn resolver(Probe_failure number)else Lwt.wakeup resolver())queue;promise in
  match mode with
  |1 when number=1->raise(Probe_failure number)
  |2 when number=1->let p=Lwt.fail(Probe_failure number)in promises:=p::!promises;p
  |3->pending false|4->pending true
  |5 when number=2->raise(Probe_failure number)
  |6 when number=1->pending false
  |6 when number=2->raise(Probe_failure number)
  |7 when number=1->pending false
  |7 when number=2->let p=Lwt.fail(Probe_failure number)in promises:=p::!promises;p
  |8->pending false
  |9->fst(Lwt.task())
  |_->Lwt.return_unit in
 let out={S.o=callback "stdout";e=callback "stderr"}in
 Shell_utilities_probe.format_hook:=(fun fmt args->add "format" fmt;
  if fmt="__throw"then raise(Probe_failure 41)
  else if fmt="__errors"then String.concat ":"args,args else S.printf_format fmt args);
 Shell_utilities_probe.escapes_hook:=(fun text->add "escape" text;
  if text="__throw"then raise(Probe_failure 42)else S.echo_escapes text);
 let result=try `Promise(engine io out utility args)with error->`Thrown(Printexc.to_string error)in
 let phases=ref[]in
 let final=match result with
 |`Thrown error->`Thrown error
 |`Promise promise->
  phases:=outcome(Lwt.state promise)::!phases;
  if mode=8 then Lwt.cancel promise;
  let steps=ref 0 in
  while Lwt.is_sleeping promise && not(Queue.is_empty queue)do
   incr steps;if !steps>1000000 then raise(Driver_failure"unbounded scripted queue");
   Queue.take queue();phases:=outcome(Lwt.state promise)::!phases
  done;
  if Lwt.is_sleeping promise then raise(Driver_failure"unscripted pending utility");
  let children=List.map(fun child->match Lwt.state child with Lwt.Sleep->"sleep"|Lwt.Return()->"return"|Lwt.Fail error->Printexc.to_string error)!promises in
  (* Completing a queued external event after cancellation must not restart
     output/error callbacks. Driver failures remain outside program observation. *)
  if mode=8 then while not(Queue.is_empty queue)do
   incr steps;if !steps>1000000 then raise(Driver_failure"late completion loop");Queue.take queue()
  done;
  `Promise(outcome(Lwt.state promise),List.exists(fun child->Obj.repr child==Obj.repr promise)!promises,children)in
 reset_hooks();final,List.rev !phases,List.rev !trace,io.S.state.S.State.state_env
let compare utility args mode=
 let before=observe original utility args mode in
 if before<>observe frozen utility args mode then failwith"frozen utility differs from independent original";
 let after=observe production utility args mode in
 incr count;
 if before<>after then failwith(Printf.sprintf "utility mismatch #%d mode%d args=%s" !count mode(String.concat"|"args))
let corpus()=
 let echo=[[];["a";"b"];["-n"];["-e";"a\\nb"];["-e";"a\\cb"];["-E";"x"];
 ["-neE";"a\\nb"];["-e";"-En";"a\\nb"];["--";"-n"];["-"];["-no"];["-e";"__throw"]]in
 let printf=[[];["--"];["-v"];["-v";"x"];["-v";"x";"--"];["-v";"x";"--";"%s";"value"];
 ["--";"--"];["%s:%d\\n";"x";"12"];["%q";"a b"];["%d";"bad"];["__errors";"first";"second";"third"];
 ["-v";"RESULT";"__errors";"first";"second"];["__throw"];["-v";"V";"__throw"]]in
 let base=[[];[""];["/"];["////"];["a/b///"];["a/b.txt";".txt"];["a";"a"];["-a";"one";"a/b/"];
 ["-s";".txt";"a/b.txt";"c.txt"];["--suffix=.txt";"a.txt"];["--";"-a"];["-z";"a"];["--zero";"a"];
 ["-s"];["-a";"-s"];["a";"b";"c"];["-s";"x";"--";"-z"];["--multiple";"/"];["--suffix=";"x"]]in
 let dir=[[];[""];["/"];["////"];["a/b///"];["a"];["-z";"a/b";"--zero";"--";"c/d"];["--"];["-s"];["a//b"]]in
 List.iter(fun(command,cases)->List.iter(fun args->for mode=0 to 8 do compare command args mode done)cases)
 [C.Builtin_echo,echo;C.Builtin_printf,printf;C.Builtin_basename,base;C.Builtin_dirname,dir];
 let state=Random.State.make[|9081;675|]in
 let atoms=[|"";"-";"--";"-n";"-e";"-E";"-neE";"-en";"-no";"-a";"--multiple";"-s";"-z";"--zero";"--suffix=";"--suffix=.x";"/";"///";"a//b///";"a.x";".x";"-v";"V";"%s";"%d";"%q";"%b";"x\\cy";"%30s";"__errors";"__throw"|]in
 for _=1 to 12000 do
  let args=List.init(Random.State.int state 8)(fun _->atoms.(Random.State.int state(Array.length atoms)))in
  List.iter(fun command->compare command args(Random.State.int state 9))[C.Builtin_echo;C.Builtin_printf;C.Builtin_basename;C.Builtin_dirname]
 done;
 (* Every byte crosses the native echo-for_all boundary and path byte cursor. *)
 for byte=0 to 255 do
  let c=String.make 1(Char.chr byte)in
  List.iter(fun args->compare C.Builtin_echo args 0)[["-"^c;"x"];["-e";"\\"^c]];
  List.iter(fun args->compare C.Builtin_basename args 0)[[c^"///"];["-s";c;"path/"^c]];
  compare C.Builtin_dirname[c^"//x///"]0
 done
let constant_diagnostics()=
 List.iter(fun command->
  let messages engine=
   let found=ref[]in let out={S.o=(fun _->assert false);e=(fun text->found:=text::!found;Lwt.return_unit)}in
   ignore(engine(io())out command[]);ignore(engine(io())out command[]);
   match !found with[b;a]->check(a==b)"static diagnostic was rebuilt";
    let bytes=Bytes.unsafe_of_string a in let first=Bytes.get bytes 0 in
    Fun.protect ~finally:(fun()->Bytes.set bytes 0 first)(fun()->Bytes.set bytes 0 'Q';ignore(engine(io())out command[]);
     match !found with c::_->check(c==a&&c.[0]='Q')"static diagnostic mutation not retained"|_->assert false)
   |_->failwith"static diagnostic count"in
  messages original;messages frozen;messages production)[C.Builtin_printf;C.Builtin_basename;C.Builtin_dirname]
let pure_order()=
 let events=ref[]in let add x=events:=x::!events in
 let native={A.native_strings with
  P.length=(fun text->add("length:"^text);String.length text);
  get=(fun text index->add(Printf.sprintf"get:%s:%d"text index);String.get text index);
  drop=(fun index text->add("drop:"^text);Cmd.drop index text);
  all=(fun predicate text->add("all:"^text);String.for_all predicate text);
  contains=(fun text c->add(Printf.sprintf"contains:%c"c);String.contains text c)}in
 ignore(P.echo native(fun s->s,false)["-nE";"word"]);
 check(List.rev !events=["length:-nE";"get:-nE:0";"drop:-nE";"all:nE";"contains:e";"contains:E";"contains:n";"length:word";"get:word:0"])"echo primitive evaluation order";
 let raw text=let k=ref(String.length text)in while !k>1&&text.[!k-1]='/'do decr k done;String.sub text 0 !k in
 for size=0 to 800 do
  List.iter(fun text->
   let expected=raw text and frozen=A.strip A.native_strings text and current=P.strip_factory P.native_strings text in
   check(expected=frozen&&expected=current)"chunk boundary strip";
   check((expected==text)=(frozen==text)&&(expected==text)=(current==text))"strip substring identity")
   [String.make size '/';"a"^String.make size '/';String.make size 'a']
 done
let strip_provider_stages()=
 let text=Bytes.to_string(Bytes.of_string("p/"^String.make 256 '/')) in
 let error=Probe_failure 43 in
 let observe strip fault=
  let calls=ref[]in
  let check_input input=check(input==text)"strip provider received a copied path"in
  let native={A.native_strings with
   P.get=(fun input->check_input input;calls:="get"::!calls;
    if fault=0 then raise error;
    fun index->calls:=string_of_int index::!calls;String.get input index);
   length=(fun input->check_input input;calls:="length"::!calls;
    if fault=1 then raise error;String.length input);
   slice=(fun input at count->check_input input;calls:="slice"::!calls;
    if fault=2 then raise error;String.sub input at count)}in
  let result=try `Return(strip native text)with got when got==error->`Fault in
  result,List.rev !calls in
 for fault=0 to 3 do
  let frozen=observe A.strip fault and current=observe P.strip_factory fault in
  check(frozen=current)"strip provider partial application, fault stage or argument alias changed"
 done
let large_cases()=
 let flags=List.init 200000(fun i->if i mod 2=0 then"-e"else"-n")in compare C.Builtin_echo(flags@["x"])0;
 let flags=List.init 200000(fun _->"-a")in compare C.Builtin_basename(flags@["a/b"])0;
 let names=List.init 200000(fun i->if i mod 2=0 then"a/b"else"-z")in compare C.Builtin_dirname names 0;
 let names=List.init 200000(fun _->"a/b")in compare C.Builtin_basename("-a"::names)0;
 let errors=List.init 200000(fun _->"error")in compare C.Builtin_printf("__errors"::errors)0
let lifetime engine variable=
 let[@inline never] prepare()=
  let io=io()in let io_weak=Weak.create 1 in Weak.set io_weak 0(Some io);
  let peer=ref 1 in let peer_weak=Weak.create 1 in Weak.set peer_weak 0(Some peer);
  let out={S.o=(fun _->ignore(Sys.opaque_identity peer);fst(Lwt.task()));e=(fun _->fst(Lwt.task()))}in
  let out_weak=Weak.create 1 in Weak.set out_weak 0(Some out);
  let args=if variable then["-v";"V";"__errors";"one";"two"]else["__errors";"one";"two"]in
  Shell_utilities_probe.format_hook:=(fun _ args->"result",args);
  let promise=engine io out C.Builtin_printf args in reset_hooks();io_weak,out_weak,peer_weak,promise in
 let iw,ow,pw,promise=prepare()in gc();let pending=Weak.check iw 0,Weak.check ow 0,Weak.check pw 0 in
 Lwt.cancel promise;gc();pending,(Weak.check iw 0,Weak.check ow 0,Weak.check pw 0)
let error_lifetime engine=
 let[@inline never] prepare()=
  let error=Bytes.to_string(Bytes.make(1024*1024)'e')in let weak=Weak.create 1 in Weak.set weak 0(Some error);
  let count=ref 0 in let out={S.o=(fun _->Lwt.return_unit);e=(fun _->incr count;if !count=1 then Lwt.return_unit else fst(Lwt.task()))}in
  Shell_utilities_probe.format_hook:=(fun _ _->"",[error;"pending"]);
  let promise=engine(io())out C.Builtin_printf["format"]in reset_hooks();weak,promise in
 let weak,promise=prepare()in gc();let pending=Weak.check weak 0 in Lwt.cancel promise;gc();pending,Weak.check weak 0
let lifetimes()=
 List.iter(fun variable->let old=lifetime original variable and current=lifetime production variable in
  check(old=lifetime frozen variable&&old=current)"printf io/output/peer retention mismatch";
  check(old=((false,true,true),(false,false,false)))"printf output-record lifetime fixture";
  Printf.printf"utility printf lifetime variable=%b: io released, output/peer pending, all released after cancel\n%!"variable)[false;true];
 let old=error_lifetime original and current=error_lifetime production in
 check(old=error_lifetime frozen&&old=current&&old=(true,false))"printf final error-list mapper lifetime";
 Printf.printf"utility printf errors: consumed head retained to final mapper, released after cancellation\n%!"
let allocation engine command args=
 reset_hooks();let out={S.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in let context=io()in
 gc();let before=Gc.allocated_bytes()and start=Sys.time()in
 let result=engine context out command args in
 let bytes=Gc.allocated_bytes()-.before and elapsed=Sys.time()-.start in
 check(Lwt.state result=Lwt.Return 0)"allocation benchmark status";bytes,elapsed
let resources()=
 List.iter(fun size->List.iter(fun fill->
  let path=String.make size fill in
  List.iter(fun command->let old,t0=allocation original command[path]and current,t1=allocation production command[path]in
   check(current<=old+.2048.)"utility path amplification";
   Printf.printf"utility path resource size=%d byte=%c: old=%.0fB/%.4fs Source=%.0fB/%.4fs\n%!"size fill old t0 current t1)
   [C.Builtin_basename;C.Builtin_dirname])['a';'/'];
  let flag="-"^String.make size 'n' in
  let old,t0=allocation original C.Builtin_echo[flag]and current,t1=allocation production C.Builtin_echo[flag]in
  check(current<=old+.2048.)"echo long flag allocation";
  Printf.printf"utility echo flag resource size=%d: old=%.0fB/%.4fs Source=%.0fB/%.4fs\n%!"size old t0 current t1
 )[16*1024*1024;64*1024*1024]
let consumed_path engine=
 let[@inline never] prepare()=
  let first="a"^String.make(1024*1024)'x'^"/one"in
  let weak=Weak.create 1 in Weak.set weak 0(Some first);
  let observed=ref None in
  Shell_utilities_probe.get_hook:=(fun text _->if String.length text>1000 && Stdlib.String.get text 0='z' then(gc();observed:=Some(Weak.check weak 0)));
  let names=first::List.init 8(fun i->(if i=7 then"z"else"b")^String.make(1024*1024)'x'^"/two")in
  let out={S.o=(fun _->Lwt.return_unit);e=(fun _->assert false)}in
  ignore(engine(io())out C.Builtin_basename("-a"::names));
  Shell_utilities_probe.get_hook:=(fun _ _->());!observed in
 prepare()
let consumed_paths()=
 let old=consumed_path Ocaml_shell_utilities_hooked_reference.run
 and current=consumed_path Shell_utilities_hooked_production.run in
 Printf.printf"utility consumed path during later map: old=%s Source=%s\n%!"
  (match old with None->"not observed"|Some b->string_of_bool b)(match current with None->"not observed"|Some b->string_of_bool b);
 check(old<>None&&current=old)"basename map retained consumed input paths";
 (match Sys.backend_type with Sys.Native->check(old=Some false)"native consumed path fixture retained caller input"|_->())
let pwd_routes()=
 let reference io (out : S.out) utility _=
  match utility with
  | C.Builtin_pwd -> out.o (io.S.state.S.State.state_cwd ^ "\n") >|= fun () -> 0
  | _ -> invalid_arg "pwd reference" in
 List.iter(fun mode->
  let expected=observe reference C.Builtin_pwd [] mode in
  let actual=observe production C.Builtin_pwd [] mode in
  check(expected=actual)"pwd output, fault, promise phase, or callback owner changed";
  incr count)[0;1;2;3;4;8];
 let owner=io() in
 owner.S.state <- S.State.with_cwd owner.S.state "/live";
 let seen=ref [] in
 let out={S.o=(fun text->seen:=text:: !seen;Lwt.return_unit);e=(fun _->assert false)} in
 check(Lwt.state(production owner out C.Builtin_pwd [])=Lwt.Return 0&& !seen=["/live\n"])
   "pwd lost the live owner directory"
let strict_driver()=
 List.iter(fun engine->let escaped=try ignore(observe engine C.Builtin_echo["x"]9);false with Driver_failure _->true in
 check escaped "harness pending guard was observed as a program failure")[original;frozen;production]
let ()=
 strict_driver();pwd_routes();consumed_paths();corpus();constant_diagnostics();pure_order();strip_provider_stages();large_cases();lifetimes();resources();
 Printf.printf"shell utilities: %d actual-production/native-original behavior, fault, map/bind/cancel comparisons passed\n%!" !count
