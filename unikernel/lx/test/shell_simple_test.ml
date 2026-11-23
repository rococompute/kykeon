open Lwt.Infix
module P=Shell_simple
module A=Shell_simple_adapter
module O=Ocaml_shell_simple_reference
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
 let expected=observe old(fun()->O.run oe items 0)and actual=observe fresh(fun()->A.run ne items 0)in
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
  if run O.run<>run A.run then failwith"pending cancellation cleanup/scope differed"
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
  in if run O.run<>run A.run then failwith"persistence/read-delimiter timing around trace changed"
 )["exec";"read"];
 Printf.printf"shell simple: live persistence decision after trace and earlier read delimiter snapshot matched\n%!"
