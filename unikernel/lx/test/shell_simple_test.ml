open Lwt.Infix
module P=Shell_simple
module A=Shell_simple
module Frozen=Shell_simple_adapter
let frozen(e:('t,'c,'q)A.effects)={
 Frozen.view=e.view;reset=e.reset;expand=e.expand;expand_assignment=e.expand_assignment;expand_test=e.expand_test;
 environment=e.environment;variable=e.variable;set=e.set;unset=e.unset;xtrace=e.xtrace;trace_output=e.trace_output;redirect=e.redirect;
 substitution_status=e.substitution_status;status=e.status;assign_builtin=e.assign_builtin;builtins=e.builtins;
 command=e.command;exit=e.exit;functions=e.functions;positions=e.positions;put_positions=e.put_positions;
 locals=e.locals;put_locals=e.put_locals;run_function=e.run_function;return_status=e.return_status;test=e.test;report=e.report}
module O=struct let run effects=Ocaml_shell_simple_reference.run(frozen effects)end
module F=struct let run effects=Frozen.run(frozen effects)end
module S=Shell.Syntax
exception Return of int
exception Exit of int
let context=Lwt.new_key()
type world={mutable env:(string*string)list;mutable funcs:(string*int ref)list;mutable pos:string list;
 mutable locals:(string*string option)list list;mutable subst:int;mutable status:int;mutable trace:bool;
 events:string list ref;pending:(unit->unit)Queue.t;mutable saved_pos:string list option;
 mutable last_frames:(string*string option)list list option;mutable entered:bool}
let make ~mode ~target ~fault ~kind ~mutation ~result ~trace ()=
 let remaining=ref fault and events=ref[]and pending=Queue.create()in
 let world={env=["A","old";"B","base";"A","shadow"];funcs=["f",ref 7;"f",ref 8;"g",ref 9];pos=["original";"positions"];
  locals=[["prior",Some"before"]];subst=19;status=23;trace;events;pending;saved_pos=None;last_frames=None;entered=false}in
 let fail()=if kind mod 3=0 then Failure"simple primitive fault"else if kind mod 3=1 then Invalid_argument"simple primitive fault"else Return 37 in
 let log event=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!events;
  match !remaining with None->()|Some 0->raise(fail())|Some n->remaining:=Some(n-1)in
 let async name event action=
  log(name^":"^event);
  match if name=target then mode else 0 with
  |0->Lwt.return(action())
  |1->let p,w=Lwt.wait()in Queue.add(fun()->try Lwt.wakeup w(action())with error->Lwt.wakeup_exn w error)pending;p
  |2->Lwt.fail(Failure"simple IO rejected")|3->raise(Failure"simple IO threw")
  |4->let p,w=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn w(Failure"simple IO rejected"))pending;p
  |_->let p=Lwt.fail Lwt.Canceled in p
 in
 let set name value=log("set:"^name^":"^value);world.env<-(name,value)::List.remove_assoc name world.env;if mutation=8 && world.entered then world.locals<-[["injected",None]];if kind>=3 then log"set-written"in
 let unset name=log("unset:"^name);world.env<-List.remove_assoc name world.env;if kind>=3 then log"unset-written"in
 let effects={A.view=(function S.W text->P.Token_word text|S.Redir _->P.Token_redirect|S.Heredoc _->P.Token_heredoc|_->P.Token_other);
  reset=(fun()->log"reset";world.subst<-0;if kind>=3 then log"reset-written");
  expand=(fun text->async"expand"text(fun()->world.subst<-11;if mutation=4 then world.trace<-true;
   if text="EMPTY"then[]else if text="MANY"then["read";"-d";""]else if text="ENV"then[Option.value~default:""(List.assoc_opt"A"world.env)]else[text]));
  expand_assignment=(fun text->async"assignment"text(fun()->world.subst<-13;if text="ENV"then[Option.value~default:""(List.assoc_opt"A"world.env)]else if text="WORDS"then["one";"two"]else[text]));
  expand_test=(fun text->async"test-expand"text(fun()->world.subst<-17;Shell.display text,Shell.to_pattern text));
  environment=(fun()->log"environment";if mutation=5 then world.env<-("A","live")::List.remove_assoc"A"world.env;world.env);
  variable=(fun name->log("variable:"^name);List.assoc_opt name world.env);set;unset;
  xtrace=(fun()->log"xtrace";world.trace);trace_output=(fun text->async"trace"("entry:"^text)(fun()->()));
  redirect=(fun ~persist ~delimiter items scope body->
   log(Printf.sprintf"redirect:%b:%s:%d:%d"persist(match delimiter with None->"none"|Some c->string_of_int(Char.code c))(List.length items)scope);
   Lwt.finalize(fun()->async"redirect""enter"(fun()->if mutation=6 then world.subst<-29)>>=fun()->body(scope+1))
    (fun()->log"redirect-clean";Lwt.return_unit));
  substitution_status=(fun()->log"substitution-status";world.subst);status=(fun()->log"status";world.status);
  assign_builtin=(fun name args->log("assign-builtin:"^name^":"^String.concat"|"args);world.status<-31);
  builtins=["printf";"read";"export";"rg"];
  command=(fun argv scope->async"command"(string_of_int scope^":"^String.concat"|"argv)(fun()->world.status<-41;
   if mutation=7 then world.env<-("A","command")::world.env;7));exit=(fun status->log("exit:"^string_of_int status);Exit status);
  functions=(fun()->log"functions";world.funcs);
  positions=(fun()->log"positions";world.saved_pos<-Some world.pos;world.pos);
  put_positions=(fun values->log("put-positions:"^String.concat"|"values^":"^string_of_bool(match world.saved_pos with Some saved->values==saved|None->false));
   world.pos<-values;
   if not world.entered then begin world.entered<-true;
    if mutation=1 then world.funcs<-List.remove_assoc"f"(List.remove_assoc"f"world.funcs);
    if mutation=2 then world.funcs<-["f",ref 99]
   end;if kind>=3 then log"positions-written");
  locals=(fun()->log"locals";world.last_frames<-Some world.locals;world.locals);
  put_locals=(fun values->
   let identity=match world.last_frames,values with Some frames,[]::rest when rest==frames->"push"|Some(_::rest),values when rest==values->"rest"|_->"other"in
   log("put-locals:"^identity);world.locals<-values;
   if mutation=3 then world.funcs<-[];
   if kind>=3 then log"locals-written");
  run_function=(fun body scope->async"function"(Printf.sprintf"%d:%d"scope !body)(fun()->
   world.env<-("A","function")::world.env;world.locals<-["A",Some"old";"gone",None]::world.locals;
   match result with 0-> !body|1->raise(Return 17)|2->failwith"function body failure"|3->raise Lwt.Canceled|_->raise(Exit 51)));
  return_status=(fun error->log("classify:"^Printexc.to_string error);match error with Return rc->Some rc|_->None);
  test=(fun values->log("test:"^String.concat"|"(List.map(fun(a,b)->a^":"^b)values));match result mod 3 with 0->Ok true|1->Ok false|_->Error"test error");
  report=(fun scope text->async"report"(string_of_int scope^":"^text)(fun()->()));
 }in world,effects
let snapshot world result=
 let state=match result with`Thrown error->"Throw:"^Printexc.to_string error|`Promise p->match Lwt.state p with Lwt.Return rc->"Return:"^string_of_int rc|Lwt.Fail error->"Fail:"^Printexc.to_string error|Lwt.Sleep->"Sleep"in
 state,world.env,List.map(fun(name,body)->name,!body)world.funcs,world.pos,world.locals,world.subst,world.status,world.trace,List.rev !(world.events),Queue.length world.pending
let observe world start=
 let result=try`Promise(Lwt.with_value context(Some 777)start)with error->`Thrown error in
 let states=ref[snapshot world result]in
 while not(Queue.is_empty world.pending)do let resolve=Queue.take world.pending in
  (try Lwt.with_value context(Some 999)resolve with error->world.events:=("resolver:"^Printexc.to_string error)::!(world.events));states:=snapshot world result::!states done;
 List.rev !states
let checked=ref 0
let check ?(mode=0)?(target="expand")?fault?(kind=0)?(mutation=0)?(result=0)?(trace=false) items=
 incr checked;
 let old,oe=make~mode~target~fault~kind~mutation~result~trace()and fresh,ne=make~mode~target~fault~kind~mutation~result~trace()in
 let frozen_world,fe=make~mode~target~fault~kind~mutation~result~trace()in
 let expected=observe old(fun()->O.run oe items 0)and actual=observe fresh(fun()->A.run ne items 0)
 and adapter=observe frozen_world(fun()->F.run fe items 0)in
 if expected<>adapter then failwith"frozen full body/adapter references disagree";

 if expected<>actual then failwith(Printf.sprintf"simple mismatch #%d mode=%d target=%s fault=%s kind=%d mutation=%d result=%d old=%s new=%s"!checked mode target(match fault with None->"none"|Some n->string_of_int n)kind mutation result(Marshal.to_string expected[]|>String.escaped)(Marshal.to_string actual[]|>String.escaped))
let words=List.map(fun text->S.W text)
let ()=
 let fixtures=List.map words[[];["printf";"hello"];["A=one"];["A+=two";"B=WORDS"];["A=first";"A+=second";"ENV"];
  ["A=ENV";"B=WORDS";"printf";"ENV"];["A=one";"export";"A"];["A=one";"readonly";"A"];["export";"A"];
  ["A=one";"exec"];["A=one";"exec";"-a";"rg";"external";"arg"];["exec";"-a";"unknown";"external"];["exec";"-cl";"-lc";"-a";"bfs";"--";"external"];
  ["exec";"--"];["exec";"-a"];["exec";"-a";"ugrep";"external"];["A+=one";"f";"arg"];["f"];["g";"arg"];["missing"];
  ["read";"-d";""];["read";"x";"-d";"abc"];["read";"-d"];["MANY"];["EMPTY"];["A=one";"EMPTY"];
  ["[[";"]]"];["A=ignored";"[[";"one";"==";"*";"]]"];
  ["[[";"one";"==";"*"];
  ["\003[\003[";"x";"-n";"\003]\003]"]]
  @[ [S.Redir">";S.W"file";S.W"printf"];[S.Heredoc(ref"input");S.W"\001H\002";S.W"f"];
     [S.Redir">";S.Op";";S.W"f"];[S.Heredoc(ref"input");S.W"other"];[S.Redir">"] ]in
 List.iter(fun items->List.iter(fun trace->List.iter(fun mutation->List.iter(fun result->check~trace~mutation~result items)[0;1;2;3;4])[0;1;2;3;4;5;6;7;8])[false;true])fixtures;
 List.iter(fun items->List.iter(fun target->List.iter(fun mode->List.iter(fun trace->check~mode~target~trace~result:2 items)[false;true])[0;1;2;3;4;5])["expand";"assignment";"test-expand";"trace";"redirect";"command";"function";"report"])fixtures;
 List.iter(fun items->List.iter(fun kind->for fault=0 to 55 do List.iter(fun mode->check~mode~target:"function"~trace:true~fault~kind~result:1 items)[0;1]done)[0;1;2;3;4;5])fixtures;
 let random=Random.State.make[|1837;93|]in
 let atoms=["";"A=one";"A+=ENV";"B=WORDS";"printf";"f";"g";"exec";"-a";"--";"read";"-d";"rg";"EMPTY";"MANY";"[[";"]]";"ENV"]in
 for _=1 to 5000 do
  let items=List.init(Random.State.int random 12)(fun _->match Random.State.int random 12 with
   |0->S.Redir">"|1->S.Heredoc(ref"input")|2->S.Op";"|_->S.W(List.nth atoms(Random.State.int random(List.length atoms))))in
  check~mode:(Random.State.int random 2)~target:(List.nth["expand";"assignment";"function";"trace";"redirect"](Random.State.int random 5))~trace:(Random.State.bool random)~mutation:(Random.State.int random 8)~result:(Random.State.int random 5)items
 done;
 for byte=0 to 255 do let value=String.make 1(Char.chr byte)in check(words["A="^value;"read";"-d";value]);check(words["[[";value;"]]"])done;
 check(words("printf"::List.init 10000(fun _->"arg")));
 check(words(List.init 10000(fun _->"A+=x")@["f"]));
 Printf.printf"shell simple: %d values/full states/effects/async phases/cleanup comparisons passed\n%!"!checked

let ()=
 let run script trace=
  Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 8);
  let output=Buffer.create 32 and errors=Buffer.create 32 in
  let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun fd text->Buffer.add_string(if fd=2 then errors else output)text;Lwt.return_unit)
   ~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  io.Shell.state<-Shell.State.with_xtrace io.Shell.state trace;
  let rc=Lwt_main.run(Shell.run io["sh";"-c";(if trace then "set -x; "^script else script)])in
  rc,Buffer.contents output,Buffer.contents errors,io in
 let rc,text,errors,_=run "A=outer; A=inner printf '%s' \"$A\"; A=one B=\"$A\"; printf ':%s:%s' \"$A\" \"$B\""false in
 if rc<>0 || text<>"outer:one:outer" || errors<>""then failwith"production expansion/assignment order changed";
 let rc,text,errors,_=run "A=outer; f() { local A=inner; printf '%s:%s' \"$A\" \"$1\"; return 7; }; A=temp f arg; printf ':%s:%s' \"$A\" \"$1\""false in
 if rc<>0 || text<>"inner:arg:outer:" || errors<>""then failwith"production function/temporary environment/local/position cleanup changed";
 let rc,text,errors,_=run "A=outer; A=temp exec printf '%s' \"$A\"; printf bad"false in
 if rc<>0 || text<>"outer" || errors<>""then failwith"production exec exit changed";
 let rc,_,errors,_=run "[[ one == one ]] 2>/diagnostic"true in
 let diagnostic=Lwt_main.run(Vfs.read_string(fst(Vfs.resolve~cwd:"/""/diagnostic")))in
 if rc<>0 || errors<>"+ '[[' one == one ']]'\n" || diagnostic<>""then failwith"production [[ trace did not retain entry stderr";
 let rc,_,errors,_=run "[[ one == ]] 2>/diagnostic"true in
 let diagnostic=Lwt_main.run(Vfs.read_string(fst(Vfs.resolve~cwd:"/""/diagnostic")))in
 if rc<>2 || errors<>"+ '[[' one == ']]'\n" || diagnostic=""then failwith"production [[ diagnostics did not use redirected stderr";
 Printf.printf"shell simple: production expansion, scoped assignment/function/exec and [[ stderr behavior passed\n%!"

let ()=
 List.iter(fun target->
  let run engine=
   let world,effects=make~mode:0~target:"none"~fault:None~kind:0~mutation:0~result:0~trace:true()in
   let pending,_=Lwt.task()in
   let effects=match target with
   |"trace"->{effects with A.trace_output=(fun _->pending)}
   |"command"->{effects with A.command=(fun _ _->pending>|=fun()->0)}
   |"function"->{effects with A.run_function=(fun _ _->pending>|=fun()->0)}
   |_->assert false in
   let result=engine effects(words["A=temp";(if target="function"then"f"else"printf")])0 in
   let before=snapshot world(`Promise result)in Lwt.cancel result;
   before,snapshot world(`Promise result)
  in
  if run O.run<>run A.run || run F.run<>run A.run then failwith"pending cancellation cleanup/scope differed"
 )["trace";"command";"function"];
 Printf.printf"shell simple: pending trace/command/function cancellation scope and cleanup matched\n%!"

let ()=
 List.iter(fun items->List.iter(fun target->List.iter(fun mode->List.iter(fun kind->for fault=0 to 55 do
  check~mode~target~kind~fault~trace:true~result:2~mutation:8 items
 done)[0;1;2;3])[1;4])["expand";"assignment";"test-expand";"trace";"redirect";"command";"function";"report"])
 (List.map words[["A=one";"A+=two";"f";"arg"];["A=one"];["A=one";"printf";"arg"];["[[";"one";"==";"*"]]);
 Printf.printf"shell simple total: %d comparisons including delayed continuation faults and captured cleanup frames passed\n%!"!checked

let ()=
 List.iter(fun name->
  let run engine=
   let bytes=Bytes.of_string name in let name=Bytes.unsafe_to_string bytes in
   let world,effects=make~mode:0~target:"none"~fault:None~kind:0~mutation:0~result:0~trace:true()in
   let effects={effects with A.trace_output=(fun _->Bytes.fill bytes 0(Bytes.length bytes)'x';Lwt.return_unit)}in
   observe world(fun()->engine effects(words["A=temp";name])0)
  in if run O.run<>run A.run || run F.run<>run A.run then failwith"persistence/read-delimiter timing around trace changed"
 )["exec";"read"];
 Printf.printf"shell simple: live persistence decision after trace and earlier read delimiter snapshot matched\n%!"

let ()=
 let world,ops=make~mode:0~target:"none"~fault:None~kind:0~mutation:0~result:0~trace:false()in
 let promise,_=Lwt.task()in
 let ops={ops with A.command=(fun _ _->promise);run_function=(fun _ _->promise)}in
 List.iter(fun action->
  let original=Frozen.execute(frozen ops)0 action and current=A.execute ops 0 action in
  if original!=promise || current!=promise then failwith"direct native promise identity changed"
 )[P.Simple_command(["direct"],false);P.Simple_run_function(ref 17)];
 let reason=Failure"return filter fault"in
 let ops={ops with A.run_function=(fun _ _->Lwt.fail(Return 17));return_status=(fun _->raise reason)}in
 let action=P.Simple_catch_return(P.Simple_run_function(ref 17))in
 let observe engine=try match Lwt.state(engine ops 0 action)with
  |Lwt.Fail e->"reject",e==reason|Lwt.Return _->"return",false|Lwt.Sleep->"sleep",false
  with e->"throw",e==reason in
 let expected=observe(fun e c a->Frozen.execute(frozen e)c a)and actual=observe A.execute in
 if expected<>actual || not(snd expected)then failwith("throwing return filter changed catch phase/identity: old="^fst expected^" new="^fst actual);
 ignore world;
 print_endline"shell simple: direct provider promises and throwing exception-filter identity matched"

let ()=
 let run execute cleanup=
  let world,ops=make~mode:0~target:"none"~fault:None~kind:0~mutation:0~result:0~trace:false()in
  let visits=ref 0 in
  let ops={ops with A.set=(fun _ _->incr visits);put_positions=(fun _->incr visits)}in
  let action=List.fold_left(fun next _->P.Simple_set("x","v",next))(P.Simple_done 79)(List.init 120000 Fun.id)in
  let result=execute ops 0 action in
  if Lwt.state result<>Lwt.Return 79 || !visits<>120000 then failwith"unbounded synchronous execution changed";
  let restore=P.Clean_restore(List.init 120000(fun _->"x",Some"v"),P.Clean_done)in
  let result=cleanup ops restore in
  if Lwt.state result<>Lwt.Return() || !visits<>240000 then failwith"unbounded cleanup changed";
  ignore world
 in
 run A.execute A.cleanup;
 run(fun e c a->Frozen.execute(frozen e)c a)(fun e a->Frozen.cleanup(frozen e)a);
 print_endline"shell simple: 120000 execution and cleanup transitions matched without a budget"

let weak value=let w=Weak.create 1 in Weak.set w 0(Some value);w
let[@inline never] retained_action execute()=
 let world,ops=make~mode:0~target:"none"~fault:None~kind:0~mutation:0~result:0~trace:false()in
 let seen=ref[]and held=ref None in
 let ops={ops with A.command=(fun _ _->
   Gc.full_major();Gc.full_major();
   seen:=(match !held with Some w->Weak.check w 0|None->false)::!seen;Lwt.return 71)}in
 let[@inline never] begin_action()=
  let argv=[Bytes.to_string(Bytes.make 1031 'w')]in
  let action=P.Simple_command(argv,false)in held:=Some(weak action);
  execute ops 0 action in
 let result=begin_action()in Gc.full_major();Gc.full_major();
 let after=match !held with Some w->Weak.check w 0|None->false in
 ignore(Sys.opaque_identity result);ignore world;!seen,after
let ()=
 if retained_action A.execute()<>retained_action(fun e c a->Frozen.execute(frozen e)c a)()then failwith"consumed action Weak lifetime changed";
 print_endline"shell simple: consumed direct-command action Weak lifetime matched"

let ()=
 let run engine=
  let _,base=make~mode:0~target:"none"~fault:None~kind:0~mutation:0~result:0~trace:false()in
  let context=ref 17 and body=ref 19 and items=words["alias"]and delimiter=Some '|'in
  let pending,_=Lwt.task()in
  let seen=ref[]in
  let ops={base with
   A.command=(fun _ given->if given!=context then failwith"command context copied";pending);
   run_function=(fun actual given->seen:=(!actual,!given)::!seen;
    if actual!=body || given!=context then failwith"function body/context copied";pending);
   report=(fun given _->if given!=context then failwith"report context copied";Lwt.return_unit);
   redirect=(fun ~persist ~delimiter:actual tokens given callback->
    if not persist || actual!=delimiter || tokens!=items || given!=context then failwith"redirect borrowed arguments copied";
    body:=37;context:=41;callback given)}in
  let result=engine ops context(P.Simple_redirect(true,delimiter,items,P.Simple_run_function body))in
  if result!=pending || !seen<>[37,41]then failwith"redirect/function callback or provider promise changed"
 in
 run A.execute;run(fun e c a->Frozen.execute(frozen e)c a);
 print_endline"shell simple: labelled redirect token/delimiter/body/context aliases and provider promise matched"

let ()=
 let reason=Failure"simple continuation fault"in
 let actions=[
  P.Simple_expand_commands(["word"],(fun _->raise reason));
  P.Simple_expand_assignments(["A=value"],(fun _->raise reason));
  P.Simple_expand_tests(["word"],(fun _->raise reason))]in
 List.iter(fun mode->List.iter(fun action->
  let run engine=
   let world,ops=make~mode~target:"none"~fault:None~kind:0~mutation:0~result:0~trace:false()in
   let defer invoke word=
    if mode=0 then invoke word else
    let p,w=Lwt.wait()in Queue.add(fun()->try Lwt.wakeup w(Lwt_main.run(invoke word))with e->Lwt.wakeup_exn w e)world.pending;p in
   let ops={ops with A.expand=defer ops.expand;expand_assignment=defer ops.expand_assignment;expand_test=defer ops.expand_test}in
   let result=try Ok(engine ops 0 action)with e->Error e in
   while not(Queue.is_empty world.pending)do Queue.take world.pending()done;
   match result with
   |Error e->"throw",e==reason
   |Ok p->match Lwt.state p with Lwt.Fail e->"reject",e==reason|Lwt.Return _->"return",false|Lwt.Sleep->"sleep",false
  in
  let expected=run(fun e c a->Frozen.execute(frozen e)c a)and actual=run A.execute in
  if expected<>actual || not(snd expected)then failwith"map/bind continuation throw phase or exception identity changed"
 )actions)[0;1];
 print_endline"shell simple: immediate/delayed command/assignment/test continuation throw phases and identities matched"

(* Each run creates its action/continuations in a tail-called frame and keeps
   only Weak slots outside it. Traces compare the frozen executor on the same
   backend, including the Lwt context at each collection point. *)
let retention_trace engine branch prefix mode target=
 let _,base=make~mode:0~target:"none"~fault:None~kind:0~mutation:0~result:0~trace:false()in
 let watches=ref[]and traces=ref[]and pending=Queue.create()and calls=ref 0 in
 let watch name value=
  let slot=weak value in watches:= !watches@[name,(fun()->Weak.check slot 0)] in
 let observe stage=
  Gc.full_major();Gc.full_major();
  traces:=(stage,Lwt.get context,List.map(fun(name,alive)->name,alive())!watches)::!traces in
 let reason=Failure"retention provider failure"in
 let selected stage=target="all" || target=stage in
 let provider stage invoke argument=
  observe(stage^":provider");
  let behavior=if selected stage then mode else 0 in
  match behavior with
  |2->Lwt.fail reason
  |3->raise reason
  |1|4|5->
   let result=if behavior=1 then Some(invoke argument)else None in
   let promise,resolver=Lwt.task()in
   Queue.add(fun()->
    observe(stage^":wake");
    if behavior=1 then match result with
     |Some result->Lwt.on_any result(Lwt.wakeup resolver)(Lwt.wakeup_exn resolver)
     |None->assert false
    else Lwt.wakeup_exn resolver reason)pending;
   promise
  |_->invoke argument in
 let mapper invoke value=
  incr calls;provider("mapper-"^string_of_int !calls)invoke value in
 let ops={base with
  A.view=(fun token->observe"inspect-provider";base.view token);
  expand=mapper base.expand;expand_assignment=mapper base.expand_assignment;
  expand_test=mapper base.expand_test;
  command=(fun argv scope->provider"command"(fun()->base.command argv scope)())}in
 let[@inline never] start()=
  let owner=Bytes.create 1031 in
  let rec next values=
   watch"next-argument"values;observe"next";
   ignore(Sys.opaque_identity(next,owner,values));
   let final=P.Simple_command([Bytes.to_string(Bytes.make 1033 'f')],false)in
   watch"final-action"final;final in
  watch"next"next;watch"next-owner"owner;
  let inputs=List.init 2(fun index->Bytes.to_string(Bytes.make(1009+index)(if branch="assignments"then 'a'else 'w')))in
  let action=match branch with
  |"commands"->P.Simple_expand_commands(inputs,next)
  |"assignments"->P.Simple_expand_assignments(List.map(fun value->"A="^value)inputs,next)
  |"tests"->P.Simple_expand_tests(inputs,next)
  |_->assert false in
  watch"action"action;
  let initial=if prefix then
   let owner=Bytes.create 1039 in
   let rec proceed view=
    observe"inspect-next";ignore(Sys.opaque_identity(proceed,owner,view));action in
   let token=S.W(Bytes.to_string(Bytes.make 1049 'p'))in
   let initial=P.Simple_inspect(token,proceed)in
   watch"prefix"initial;watch"prefix-next"proceed;watch"prefix-owner"owner;
   initial
  else action in
  engine ops 0 initial in
 let result=try Ok(Lwt.with_value context(Some 777)start)with error->Error error in
 let state()=match result with
  |Error error->"throw:"^Printexc.to_string error
  |Ok promise->match Lwt.state promise with
   |Lwt.Return value->"return:"^string_of_int value
   |Lwt.Fail error->"reject:"^Printexc.to_string error
   |Lwt.Sleep->"pending" in
 observe("entry-return:"^state());
 if mode=5 then begin
  (match result with Ok promise->Lwt.cancel promise|Error _->());
  observe("after-cancel:"^state());
  Queue.clear pending;observe("after-cancel-clear:"^state())
 end else begin
  let[@inline never] resolve_one()=
   let resolve=Queue.take pending in
   Lwt.with_value context(Some 999)resolve in
  while not(Queue.is_empty pending)do
   observe("before-wake:"^state());resolve_one();observe("after-wake:"^state())
  done
 end;
 observe("finished:"^state());ignore(Sys.opaque_identity result);List.rev !traces

let render_retention trace=String.concat"\n"(List.map(fun(stage,key,slots)->
 stage^"@"^(match key with None->"none"|Some key->string_of_int key)^":"^
 String.concat","(List.map(fun(name,alive)->name^"="^string_of_bool alive)slots))trace)

let ()=
 let scenarios=("ready",0,"none")::("pending-all",1,"all")::
  List.concat_map(fun(name,mode)->List.map(fun target->name^":"^target,mode,target)
   ["mapper-1";"mapper-2";"command"])
  ["reject",2;"throw",3;"delayed-reject",4;"cancel",5]in
 let checked=ref 0 and failures=ref[]in
 List.iter(fun branch->List.iter(fun prefix->List.iter(fun(name,mode,target)->
  let expected=retention_trace(fun e c a->Frozen.execute(frozen e)c a)branch prefix mode target
  and actual=retention_trace A.execute branch prefix mode target in
  incr checked;
  if expected<>actual then failures:=(branch,prefix,name,expected,actual)::!failures
 )scenarios)[false;true])["assignments";"commands";"tests"];
 List.iter(fun(branch,prefix,name,expected,actual)->
  Printf.eprintf"retention mismatch branch=%s prefix=%b scenario=%s\nFROZEN:\n%s\nSOURCE:\n%s\n%!"
   branch prefix name(render_retention expected)(render_retention actual)) (List.rev !failures);
 if !failures<>[]then failwith(Printf.sprintf"%d/%d frozen/Source Weak scope traces mismatched"(List.length !failures)!checked);
 Printf.printf"shell simple: %d frozen/Source Weak scope traces for fresh expansion actions/next closures and consumed inspect prefixes passed\n%!"!checked
