module N=Shell_lines_native
module O=Ocaml_shell_lines_reference
module B=Shell_lines_production_bindings
module C=Shell_command
module F=Shell_lines_complete_reference
let checked=ref 0
let run engine category args reply mode fault kind=
 N.reset();N.fault:=fault;N.failure:=(match kind mod 3 with 0->N.Injected 31|1->Failure"lines fault"|_->Invalid_argument"lines fault");
 let pending=Queue.create()and stdout=Buffer.create 32 and stderr=Buffer.create 32 in
 let defer value=match mode with 0->Lwt.return value|2->Lwt.fail(N.Injected 8)|3->raise(N.Injected 9)|_->let p,w=Lwt.task()in Queue.add(fun()->if Lwt.is_sleeping p then if mode=4 then Lwt.wakeup_exn w(N.Injected 8)else Lwt.wakeup w value)pending;p in
 let io={N.token=Bytes.make 8 'i'}in
 N.read_impl:=(fun _ _->defer reply);
 let stdin()=N.emit"stdin";defer(match reply with Ok text->text|Error _->"stdin")in
 let output target label text=N.emit(label^String.escaped text);match mode with
 |0->Buffer.add_string target text;Lwt.return_unit|2->Lwt.fail(N.Injected 8)|3->raise(N.Injected 9)
 |_->let p,w=Lwt.task()in Queue.add(fun()->if Lwt.is_sleeping p then if mode=4 then Lwt.wakeup_exn w(N.Injected 8)else(Buffer.add_string target text;Lwt.wakeup w()))pending;p in
 let out={N.o=output stdout"stdout:";e=output stderr"stderr:"}in
 let state p=match Lwt.state p with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"in
 let result,initial=try
  let p=Lwt.with_value N.context(Some 71)(fun()->engine io stdin out category args)in let initial=state p in
  if mode=5 then Lwt.cancel p;
  while Lwt.is_sleeping p&&not(Queue.is_empty pending)do Lwt.with_value N.context(Some 93)(Queue.take pending)done;
  state p,initial
 with error->"sync:"^Printexc.to_string error,"sync"in
 N.read_impl:=(fun _ _->Lwt.return(Ok""));N.hook:=(fun _->());
 result,initial,List.rev !(N.events),Buffer.contents stdout,Buffer.contents stderr
let check ?(mode=0)?fault?(kind=0)category args reply=
 incr checked;let old=run O.run category args reply mode fault kind and fresh=run B.run category args reply mode fault kind in
 if old<>fresh then failwith(Printf.sprintf"lines mismatch #%d mode=%d fault=%s args=%s old=%s new=%s"!checked mode(match fault with None->"none"|Some n->string_of_int n)(String.concat","args)(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])))
let ()=
 let inputs=[Ok"";Ok"one";Ok"one\n";Ok"\n";Ok"one\n\ntwo\r\nlast";Ok"\000\255\nbytes";Error"missing";Error""]in
 List.iter(fun args->List.iter(fun reply->
  for mode=0 to 5 do check~mode C.Builtin_nl args reply done;
  let _,_,events,_,_=run O.run C.Builtin_nl args reply 0 None 0 in
  for kind=0 to 2 do for fault=0 to List.length events do check~fault~kind C.Builtin_nl args reply done done
 )inputs)[[];[""];["-b"];["file"];["first";"second"];["-v";"4";"file"];["";"-x";"file";"ignored"];["-";"file"]];
 List.iter(fun args->
  for mode=0 to 5 do check~mode C.Builtin_yes args(Ok"")done;
  let _,_,events,_,_=run O.run C.Builtin_yes args(Ok"")0 None 0 in
  let count=List.length events in
  List.iter(fun fault->for kind=0 to 2 do check~fault~kind C.Builtin_yes args(Ok"")done)
   [0;1;2;3;17;499;500;998;999;1000;count-2;count-1;count]
 )[[];[""];["y"];["-n"];["one";"two"];["\000\255"];["a\nb"]];
 Printf.printf"shell lines: %d raw-arm/production ordered bytes/state/fault/async/cancel/context comparisons passed\n%!"!checked

type complete_engine={invoke:string list->stdin:(unit->string Lwt.t)->stdout:(string->unit Lwt.t)->stderr:(string->unit Lwt.t)->io_observer:(Obj.t->unit)->out_observer:(Obj.t->unit)->int Lwt.t;newline:unit->string}
let original={
 invoke=(fun argv~stdin~stdout~stderr~io_observer~out_observer->
  let io=F.make_io~read:(fun _ _->stdin())~write:(fun fd text->if fd=1 then stdout text else stderr text)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  let out={F.o=stdout;e=stderr}in io_observer(Obj.repr io);out_observer(Obj.repr out);F.command io argv~stdin out);
 newline=(fun()->(F.clock_texts()).Shell_clock.newline)}
let production={
 invoke=(fun argv~stdin~stdout~stderr~io_observer~out_observer->
  let io=Shell.make_io~read:(fun _ _->stdin())~write:(fun fd text->if fd=1 then stdout text else stderr text)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  let out={Shell.o=stdout;e=stderr}in io_observer(Obj.repr io);out_observer(Obj.repr out);Shell.command io argv~stdin out);
 newline=(fun()->(Shell.clock_texts()).Shell_clock.newline)}
let complete_fixture()=
 Vfs.now:=(fun()->0.);Vfs.next_ino:=Vfs.root.Vfs.ino;Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 8);
 Vfs.install"/file"(Vfs.new_file"first\n\nsecond\r\nlast");Vfs.install"/other"(Vfs.new_file"ignored")
let complete_run engine argv input=
 complete_fixture();let stdout=Buffer.create 32 and stderr=Buffer.create 32 in
 let status=Lwt_main.run(engine.invoke argv~stdin:(fun()->Lwt.return input)~stdout:(fun text->Buffer.add_string stdout text;Lwt.return_unit)~stderr:(fun text->Buffer.add_string stderr text;Lwt.return_unit)~io_observer:(fun _->())~out_observer:(fun _->()))in
 status,Buffer.contents stdout,Buffer.contents stderr
let complete_literal_probe engine=
 let newline=engine.newline()in let byte=newline.[0]in
 Bytes.set(Bytes.unsafe_of_string newline)0 'Q';
 let result=try
  complete_run engine["yes"]"",complete_run engine["nl";"missing"]"",complete_run engine["nl"]"one\ntwo\n"
 with error->Bytes.set(Bytes.unsafe_of_string newline)0 byte;raise error in
 Bytes.set(Bytes.unsafe_of_string newline)0 byte;result
let ()=
 List.iter(fun(argv,text)->let old=complete_run original argv text and fresh=complete_run production argv text in if old<>fresh then failwith"complete Shell nl/yes behavior differs")
 [(["nl"],"");(["nl"],"one\n\nlast");(["nl";"file";"missing"],"unused");(["nl";"-v";"4";"file"],"unused");(["nl";"";"-x"],"stdin\n");(["yes"],"");(["yes";""],"");(["yes";"one";"two"],"")];
 let old=complete_literal_probe original and fresh=complete_literal_probe production in
 if old<>fresh then failwith"complete Shell newline literal pooling/unsafe alias differs across clock/nl/yes";
 let (yes_status,yes_text,_),_,_=fresh in
 if yes_status<>0||String.length yes_text<>2000 then failwith"whole-Shell newline alias witness ineffective";
 let separator=yes_text.[1]in
 if yes_text<>String.concat""(List.init 1000(fun _->"y"^String.make 1 separator))then failwith"whole-Shell newline rows differ";
 Printf.printf"shell lines: complete-Shell clock newline relation to yes literal shared=%b\n%!"(separator='Q');
 Printf.printf"shell lines: complete original/current Shell bytes and cross-helper literal pooling/unsafe aliases match\n%!"

let complete_lifetime engine yes output_phase=
 complete_fixture();let input_gate,input_wake=Lwt.task()and output_gate,_=Lwt.task()in
 let io=Weak.create 1 and out=Weak.create 1 and peer=Weak.create 1 and stdin_owner=Weak.create 1 and arg=Weak.create 1 in
 let p=(fun()->
  let input=Bytes.make(1024*1024)'s'in Weak.set stdin_owner 0(Some input);
  let stdin()=ignore(Sys.opaque_identity input);if output_phase then Lwt.return"one\ntwo"else input_gate in
  let marker=Bytes.make(1024*1024)'o'in Weak.set peer 0(Some marker);
  let stdout _=ignore(Sys.opaque_identity marker);output_gate in let stderr _=output_gate in
  let word=Bytes.to_string(Bytes.of_string(if yes then"word"else"-ignored"))in Weak.set arg 0(Some word);
  engine.invoke[(if yes then"yes"else"nl");word]~stdin~stdout~stderr~io_observer:(fun value->Weak.set io 0(Some value))~out_observer:(fun value->Weak.set out 0(Some value)))()in
 if not(Lwt.is_sleeping p)then failwith"whole-Shell lifetime scenario did not wait";
 let state()=Weak.check io 0,Weak.check out 0,Weak.check peer 0,Weak.check stdin_owner 0,Weak.check arg 0 in
 Gc.full_major();Gc.full_major();let pending=state()in Lwt.cancel p;Gc.full_major();Gc.full_major();let cancelled=state()in
 ignore(Sys.opaque_identity p);ignore(Sys.opaque_identity input_wake);pending,cancelled
let ()=List.iter(fun(yes,phase)->let old=complete_lifetime original yes phase and fresh=complete_lifetime production yes phase in
 if old<>fresh then failwith(Printf.sprintf"complete Shell IO/out/peer/stdin/argv lifetime differs yes=%b phase=%b old=%s new=%s"yes phase(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[]))))
 [false,false;false,true;true,true];
 Printf.printf"shell lines: complete Shell IO/output-peer/stdin/argv Weak phases and cancellation match\n%!"

let row_aliases engine args=
 N.reset();N.row_capture:=true;let out={N.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}and io={N.token=Bytes.empty}in
 let status=Lwt_main.run(engine io(fun()->Lwt.return"")out C.Builtin_yes args)in
 let registry=ref[]in
 let id value=let rec find index=function []->registry:= !registry@[value];index|other::tail->if value==other then index else find(index+1)tail in find 0 !registry in
 let rows=List.rev !(N.appended)|>List.map(fun(left,right,result)->let a=id left in let b=id right in let c=id result in left,right,result,a,b,c)in
 N.reset();status,rows
let ()=List.iter(fun args->let old=row_aliases O.run args and fresh=row_aliases B.run args in
 if old<>fresh||List.length(snd fresh)<>1000 then failwith"yes per-row append allocation/alias graph changed")
 [[];[""];["one";"two"]];
 Printf.printf"shell lines: all 1000 yes appends preserve literal/word/result allocation and alias relations\n%!"

module Complete_production=Shell_lines_complete_production
let complete_production_probe={
 invoke=(fun argv~stdin~stdout~stderr~io_observer~out_observer->
  let io=Complete_production.make_io~read:(fun _ _->stdin())~write:(fun fd text->if fd=1 then stdout text else stderr text)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  let out={Complete_production.o=stdout;e=stderr}in io_observer(Obj.repr io);out_observer(Obj.repr out);Complete_production.command io argv~stdin out);
 newline=Complete_production.__test_standalone_newline}
let ()=
 let old=complete_literal_probe{original with newline=F.__test_standalone_newline}in
 let fresh=complete_literal_probe complete_production_probe in
 if old<>fresh then failwith"complete-Shell standalone newline sites changed literal pooling";
 Printf.printf"shell lines: complete-Shell standalone literal-site relations match original\n%!"

let separator_relations engine=
 let probe=Shell_lines_literal_probe.enabled and values=Shell_lines_literal_probe.separators in
 let call argv=
  values:=[];probe:=true;ignore(complete_run engine argv "line");probe:=false;
  match List.filter(fun text->text="")!values with [separator]->separator|_->failwith"expected one whole-Shell output join"in
 let separators=[call["nl"];call["nl"];call["yes"];call["yes"]]in
 values:=[];List.map(fun a->List.map(fun b->a==b)separators)separators
let ()=
 let old=separator_relations original and fresh=separator_relations complete_production_probe in
 if old<>fresh then failwith"complete-Shell nl/yes join literal occurrence sharing changed";
 Printf.printf"shell lines: complete-Shell nl/yes join literal occurrence sharing matches\n%!"

let frame_run start mode delay=
 let module P=Shell_lines_frame_probe in
 P.reset();complete_fixture();
 let input,iw=Lwt.task()and output,ow=Lwt.task()and read,rw=Lwt.task()in
 P.stdin_impl:=(fun()->if delay=1 then input else Lwt.return"one\ntwo");
 P.output_impl:=(fun()->if delay=2 then output else Lwt.return_unit);
 P.read_gate:=(if delay=1 then Some read else None);
 let promise=start mode()in
 let at_return= !(P.states)in
 P.observe"pending";
 if delay=1 then(if Lwt.is_sleeping input then Lwt.wakeup iw"one\ntwo";if Lwt.is_sleeping read then Lwt.wakeup rw());
 if delay=2 then Lwt.cancel promise;
 if Lwt.is_sleeping output then Lwt.wakeup ow();
 let result=try string_of_int(Lwt_main.run promise)with error->Printexc.to_string error in
 P.observe"finished";let value=result,at_return,!(P.states)in P.reset();value
let ()=
 List.iter(fun ordinary->List.iter(fun mode->List.iter(fun delay->
  let old_start=if ordinary then F.__frame_ordinary else F.__frame_tail in
  let new_start=if ordinary then Complete_production.__frame_ordinary else Complete_production.__frame_tail in
  let old=frame_run old_start mode delay and fresh=frame_run new_start mode delay in
  if old<>fresh then begin
    let show (result,at_return,finished) =
      let phases rows = String.concat " " (List.map (fun (name,bits) ->
        name^"="^String.concat "" (List.map (fun live -> if live then "1" else "0") bits)) rows) in
      Printf.sprintf "%s [%s] [%s]" result (phases at_return) (phases finished) in
    failwith(Printf.sprintf "complete-Shell public call-frame lifetime mismatch ordinary=%b mode=%d delay=%d old=%s Source=%s"
      ordinary mode delay (show old) (show fresh))
  end
 )[0;1;2])[0;1;2;3;4])[false;true];
 Printf.printf"shell lines: genuine tail/ordinary callers preserve complete formatting/append/join/output/pending/cancel frames\n%!"

let plain_alarm start=
 let module P=Shell_lines_frame_probe in
 P.reset();ignore(Lwt_main.run(start()));Option.iter Gc.delete_alarm !(P.alarm);P.alarm:=None;
 let result= !(P.sampled)in P.reset();result
let ()=
 let old=plain_alarm Shell_lines_plain_reference.__frame_plain and fresh=plain_alarm Shell_lines_plain_production.__frame_plain in
 if old<>fresh||old=[]then failwith(Printf.sprintf"unmodified-namespace natural GC alarm frame witness differs old=%s new=%s"(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])));
 Printf.printf"shell lines: plain complete-source natural GC alarm witness matches without namespace replacements\n%!"
