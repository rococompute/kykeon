open Lwt.Infix
module E=Shell_execution
module O=Ocaml_shell_execution_reference
exception Exit of int
exception Command_fault of int
exception Loop_break_exn of int
exception Loop_continue_exn of int
let context=Lwt.new_key ()
type command={id:int;status:int;text:string;mode:int;negated:bool;mutation:int}
type state={mutable status:int;mutable condition:int;mutable errexit:bool;mutable pipefail:bool;mutable piped:bool;mutable count:int;mutable registered:int;mutable functions:(string*command)list}
type runtime={state:state;events:string list ref;pending:(unit->unit)Queue.t;captures:(int*Buffer.t)list ref;output:Buffer.t;effects:(command,int*Buffer.t)E.effects}
let make_runtime ~initial ~fault ~kind =
 let status,condition,errexit,pipefail=initial in
 let state={status;condition;errexit;pipefail;piped=false;count=0;registered=0;functions=["same",{id=901;status=0;text="old";mode=0;negated=false;mutation=0};"keep",{id=902;status=0;text="kept";mode=0;negated=false;mutation=0};"same",{id=903;status=0;text="older";mode=0;negated=false;mutation=0}]} in
 let events=ref [] and left=ref fault and captures=ref [] and next_capture=ref 0 in
 let pending=Queue.create () and output=Buffer.create 32 in
 let log text=
  events:=(Printf.sprintf "%d:%s" (Option.value ~default:(-1)(Lwt.get context)) text)::!events;
  match !left with None->() |Some 0->if kind mod 2=0 then raise(Failure"primitive fault") else raise(Invalid_argument"primitive fault") |Some n->left:=Some(n-1)
 in
 let mutate command=
  state.count<-state.count+1;
  (match command.mutation with 0->() |1->state.condition<-7 |2->state.errexit<-not state.errexit
   |3->state.pipefail<-not state.pipefail|_->state.condition<-state.condition-2;state.errexit<-not state.errexit);
  state.status<-command.status;
  if kind>=2 then log("mutated:"^string_of_int command.id)
 in
 let invoke command input capture =
  log(Printf.sprintf "invoke:%d:piped=%b:input=%s" command.id state.piped (Option.value ~default:"<outer>" input));
  mutate command;
  (match capture with None->Buffer.add_string output command.text|Some(_,b)->Buffer.add_string b command.text);
  match command.mode with
  |0->Lwt.return command.status
  |1->let promise,waiter=Lwt.wait () in Queue.add(fun()->Lwt.wakeup waiter command.status)pending;promise
  |2->Lwt.fail(Command_fault command.id)
  |3->raise(Command_fault command.id)
  |_->let promise,waiter=Lwt.wait () in Queue.add(fun()->Lwt.wakeup_exn waiter(Command_fault command.id))pending;promise
 in
 let condition={E.get_condition=(fun()->log"get-condition";state.condition);
  put_condition=(fun n->log("put-condition:"^string_of_int n);state.condition<-n;if kind>=2 then log("condition-written:"^string_of_int n))} in
 let effects={E.condition;
  get_status=(fun()->log"get-status";state.status);
  put_status=(fun rc->log("put-status:"^string_of_int rc);state.status<-rc;if kind>=2 then log("status-written:"^string_of_int rc));
  get_errexit=(fun()->log"get-errexit";state.errexit);
  get_pipefail=(fun()->log"get-pipefail";state.pipefail);
  is_negated=(fun command->log("negated:"^string_of_int command.id);command.negated);
  run_command_effect=(fun command->log("direct:"^string_of_int command.id);invoke command None None);
  stage=(fun command input capture->
   log(Printf.sprintf "stage:%d:capture=%d" command.id (match capture with None->0|Some(id,_)->id));
   let saved_condition=state.condition and saved_errexit=state.errexit and saved_pipefail=state.pipefail and saved_piped=state.piped in
   Lwt.finalize(fun()->(match input with Some _->state.piped<-true|None->());invoke command input capture)
    (fun()->log("restore-stage:"^string_of_int command.id);state.condition<-saved_condition;state.errexit<-saved_errexit;state.pipefail<-saved_pipefail;state.piped<-saved_piped;Lwt.return_unit));
  capture=(fun()->log"capture";incr next_capture;let id= !next_capture and b=Buffer.create 32 in captures:=(id,b)::!captures;id,b);
  contents=(fun(id,b)->log("contents:"^string_of_int id);Buffer.contents b);
  exit=(fun rc->log("exit:"^string_of_int rc);Exit rc);
 } in {state;events;pending;captures;output;effects}
let state_snapshot runtime=
 let s=runtime.state in
 s.status,s.condition,s.errexit,s.pipefail,s.piped,s.count,s.registered,s.functions,Buffer.contents runtime.output,List.map(fun(id,b)->id,Buffer.contents b)!(runtime.captures)
let promise_status=function
 |`Thrown error->"Throw:"^Printexc.to_string error
 |`Promise promise->match Lwt.state promise with Lwt.Return rc->"Return:"^string_of_int rc|Lwt.Fail e->"Fail:"^Printexc.to_string e|Lwt.Sleep->"Sleep"
let observe runtime start=
 let result=try `Promise(Lwt.with_value context (Some 777) start) with exn->`Thrown exn in
 let snap ()=promise_status result,state_snapshot runtime,List.rev !(runtime.events),Queue.length runtime.pending in
 let states=ref[snap ()] in
 let steps=ref 0 in
 while not(Queue.is_empty runtime.pending)do
  incr steps;if !steps>100000 then failwith"test pending overflow";
  let resolve=Queue.take runtime.pending in
  let error=try Lwt.with_value context(Some 999)resolve;None with exn->Some(Printexc.to_string exn) in
  (match error with None->()|Some s->runtime.events:=("resolve-error:"^s)::!(runtime.events));
  states:=snap ()::!states
 done;
 List.rev !states
let checked=ref 0
let check ?fault ?(kind=0) ?(initial=(5,0,false,false)) mode script=
 incr checked;
 let old=make_runtime ~initial ~fault ~kind and fresh=make_runtime ~initial ~fault ~kind in
 let oldrun ()=match mode with 0->O.run_list old.effects script|1->O.run_andor old.effects (List.hd script)|_->O.run_pipeline old.effects (fst(List.hd script)) in
 let newrun ()=match mode with 0->E.run_list fresh.effects script|1->E.andor fresh.effects (List.hd script)|_->E.pipeline fresh.effects (fst(List.hd script)) in
 let expected=observe old oldrun and actual=observe fresh newrun in
 if expected<>actual then failwith(Printf.sprintf "execution mismatch case=%d mode=%d fault=%s old=%s new=%s"
  !checked mode (match fault with None->"none"|Some n->string_of_int n)
  (Marshal.to_string expected [] |>String.escaped)(Marshal.to_string actual []|>String.escaped))
let command ?(mode=0) ?(negated=false) ?(mutation=0) id status = {id;status;text=string_of_int id^":";mode;negated;mutation}
let () =
 let commands=[command 1 0;command 2 1;command ~negated:true 3 7;command ~mode:1 4 0;command ~mode:1 5 1;command ~mode:2 6 4;command ~mode:3 7 5;command ~mode:4 8 3;
  command ~mutation:1 9 2;command ~mutation:2 10 1;command ~mutation:3 11 0;command ~mutation:4 12 7] in
 let basic=List.filter(fun c->c.id<=5)commands in
 let pipelines=ref[[]] in
 List.iter(fun a->pipelines:=[a]::!pipelines;List.iter(fun b->pipelines:=[a;b]::!pipelines;List.iter(fun c->pipelines:=[a;b;c]::!pipelines)basic)basic)basic;
 List.iter(fun errexit->List.iter(fun pipefail->List.iter(fun condition->
  let initial=(5,condition,errexit,pipefail)in
  check ~initial 0 [];
  List.iter(fun pipeline->check ~initial 2 [pipeline,[]];check ~initial 1 [pipeline,[]];check ~initial 0 [pipeline,[]])!pipelines
 )[0;1;7;-1])[false;true])[false;true];
 List.iter(fun first->List.iter(fun op->List.iter(fun second->
  List.iter(fun initial->check ~initial 1 [first,[op,second]];check ~initial 0 [first,[op,second]])[(5,0,false,false);(5,0,true,true);(5,2,true,true)]
 )!pipelines)["&&";"||";"unknown"]) [[];[List.nth commands 0];[List.nth commands 1]];
 let random=Random.State.make[|271828;42|]in
 let random_pipeline ()=List.init(Random.State.int random 5)(fun _->List.nth commands(Random.State.int random(List.length commands)))in
 for _=1 to 10000 do
  let script=List.init(Random.State.int random 5)(fun _->random_pipeline(),List.init(Random.State.int random 5)(fun _->List.nth["&&";"||";"unknown"](Random.State.int random 3),random_pipeline()))in
  check ~initial:(Random.State.int random 7,Random.State.int random 5-2,Random.State.bool random,Random.State.bool random) 0 script
 done;
 let scenarios=[[],[];[command 1 1],[];[command ~negated:true 1 1],[];
  [command 1 0;command 2 1],[];[command ~mode:1 1 1;command ~mode:1 2 0],[];
  [command ~mutation:1 1 1],["||",[command 2 1]];
  [command ~mutation:2 1 1],["&&",[command 2 0];"||",[command 3 1]];
  [command ~mode:3 1 1],["||",[command 2 1]];
  [command 1 1],["&&",[command ~negated:true 2 1]];
  [command ~mode:4 1 1;command 2 0],[]]in
 List.iter(fun first->List.iter(fun kind->for fault=0 to 60 do List.iter(fun mode->check ~kind ~fault ~initial:(5,0,true,true) mode[first])[0;1;2] done)[0;1;2;3])scenarios;
 List.iter(fun condition->check ~initial:(5,condition,true,true) 0 [[command ~mutation:1 1 1],["||",[command 2 0]]])[min_int;max_int];
 check 2 [List.init 5000(fun id->command id (id mod 7)),[]];
 check 1 [[command 1 1],List.init 20000(fun id->"&&",[command id 1])];
 check 0 (List.init 10000(fun id->[command id 0],[]));
 let promise,_=Lwt.wait ()in
 let runtime=make_runtime ~initial:(0,0,false,false) ~fault:None ~kind:0 in
 let effects={runtime.effects with E.run_command_effect=(fun _->promise)}in
 if E.pipeline effects [command 1 0] != promise || O.run_pipeline effects [command 1 0] != promise then failwith"single-command promise identity";
 Printf.printf "shell execution: %d results/states/ordered effects/async phases passed\n%!" !checked

module P=Shell_execution
let ast_checked=ref 0
let ast_runtime ~initial ~fault ~kind ~pause_mode ~report_mode ~plans ~expansions views engine =
 let runtime=make_runtime ~initial ~fault:None ~kind in
 let remaining=ref fault in
 let log text=
   runtime.events:=(Printf.sprintf "%d:%s" (Option.value ~default:(-1)(Lwt.get context)) text)::!(runtime.events);
   match !remaining with None->()|Some 0->if kind mod 2=0 then failwith"ast primitive fault"else invalid_arg"ast primitive fault"|Some n->remaining:=Some(n-1)
 in
 let unit_effect mode text=
   log text;
   match mode with
   |0->Lwt.return_unit
   |1->let promise,waiter=Lwt.wait()in Queue.add(fun()->Lwt.wakeup waiter())runtime.pending;promise
   |2->Lwt.fail(Failure"ast async fault")
   |3->raise(Failure"ast sync fault")
   |_->let promise,waiter=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn waiter(Failure"ast rejected fault"))runtime.pending;promise
 in
 let condition={E.get_condition=(fun()->log"ast-get-condition";runtime.state.condition);
   put_condition=(fun n->log("ast-put-condition:"^string_of_int n);runtime.state.condition<-n;if kind>=2 then log("ast-condition-written:"^string_of_int n))}in
 let dispatch=ref(fun _ _->assert false)in
 let plan_counts=Hashtbl.create 8 and registrations=ref [] and next_registration=ref 0 in
 let run_list body =
  match body with
  | [([command],[])] when List.mem_assoc command.id plans ->
    let previous=Option.value~default:0(Hashtbl.find_opt plan_counts command.id)in
    Hashtbl.replace plan_counts command.id(previous+1);
    let choices=List.assoc command.id plans in
    let selected=List.nth choices(min previous(List.length choices-1))in
    log(Printf.sprintf"plan:%d:%d"command.id previous);runtime.effects.run_command_effect selected
  | _ -> O.run_list runtime.effects body
 in
 let effects={E.command_condition=condition;
   pause=(fun()->unit_effect pause_mode "pause");
   view=(fun command->log("view:"^string_of_int command.id);Option.value ~default:(P.Command_simple_view command)(List.assoc_opt command.id views));
   simple=(fun command channel->log(Printf.sprintf "simple:%d:ctx=%d"command.id channel);runtime.effects.run_command_effect command);
   invoke_command=(fun command channel->log(Printf.sprintf"nested:%d:ctx=%d"command.id channel);!dispatch channel command);
   command_list=(fun body channel->log(Printf.sprintf"list:%s:ctx=%d"(String.concat","(List.map(fun(first,_)->String.concat"+"(List.map(fun c->string_of_int c.id)first))body))channel);run_list body);
   redirect=(fun rd channel body->
     log(Printf.sprintf"redirect:%d:ctx=%d"rd.id channel);
     if rd.mode=3 then raise(Command_fault rd.id)else if rd.mode=2 then Lwt.fail(Command_fault rd.id)
     else if rd.status<>0 then Lwt.return rd.status else
      Lwt.finalize(fun()->body(channel+1))(fun()->log("redirect-clean:"^string_of_int rd.id);Lwt.return_unit));
   subshell=(fun body->log"subshell";let condition=runtime.state.condition and errexit=runtime.state.errexit and pipefail=runtime.state.pipefail in
      Lwt.finalize body(fun()->log"subshell-clean";runtime.state.condition<-condition;runtime.state.errexit<-errexit;runtime.state.pipefail<-pipefail;Lwt.return_unit));
   consumable=(fun channel->
     log("consumable-enter:"^string_of_int channel);incr next_registration;
     let id= !next_registration and input=ref None in registrations:=(id,input)::!registrations;runtime.state.registered<-runtime.state.registered+1;
     if kind>=2 then log("consumable-registered:"^string_of_int id);
     (channel+100),(fun()->log(Printf.sprintf"consumable-clean:%d:registered=%b"id(List.mem_assoc id !registrations));registrations:=List.filter(fun(other,_)->other<>id)!registrations;runtime.state.registered<-runtime.state.registered-1;if kind>=2 then log("consumable-removed:"^string_of_int id);Lwt.return_unit));
   expand_values=(fun words channel->unit_effect words.mode(Printf.sprintf"expand-values:%d:ctx=%d"words.id channel) >|= fun()->if words.status=0 then [] else ["first";"second";"last"]);
   positions=(fun()->log"positions";["p1";"p2";"p3"]);
   set_variable=(fun name value->log("set-variable:"^name^":"^value);Buffer.add_string runtime.output("set["^name^"]="^value^";");if kind>=2 then log("variable-written:"^name));
   classify_loop=(fun error->log("classify-loop:"^Printexc.to_string error);match error with
    |Loop_break_exn depth->P.Failure_break depth|Loop_continue_exn depth->P.Failure_continue depth
    |Command_fault 10->P.Failure_break 1|Command_fault 11->P.Failure_break 2
    |Command_fault 12->P.Failure_continue 1|Command_fault 13->P.Failure_continue 2
    |Command_fault 14->P.Failure_break 0|Command_fault 15->P.Failure_continue 0
    |Command_fault 16->P.Failure_break(-1)|Command_fault 17->P.Failure_continue(-1)
    |_->P.Failure_loop_other error);
   break=(fun depth->log("break:"^string_of_int depth);Loop_break_exn depth);
   continue=(fun depth->log("continue:"^string_of_int depth);Loop_continue_exn depth);
   word=(fun token->log("word:"^string_of_int token.id);if token.negated then None else Some token.text);
   expand_subject=(fun word channel->let mode,values=Option.value~default:(0,[word])(List.assoc_opt word expansions)in unit_effect mode(Printf.sprintf"subject:%s:ctx=%d"word channel)>|=fun()->values);
   expand_pattern=(fun word channel->let mode,values=Option.value~default:(0,[word])(List.assoc_opt word expansions)in unit_effect mode(Printf.sprintf"pattern:%s:ctx=%d"word channel)>|=fun()->values);
   matches=(fun pattern subject->log("match:"^pattern^":"^subject);if pattern="raise-pattern"then raise(Command_fault 2)else Glob.matches pattern subject);
   get_functions=(fun()->log"get-functions";runtime.state.functions);
   put_functions=(fun functions->log"put-functions";
      let allowed=List.map snd runtime.state.functions@List.filter_map(fun(_,view)->match view with P.Command_function_view(_,body)->Some body|_->None)views in
      if not(List.for_all(fun(_,body)->List.exists((==)body)allowed)functions)then failwith"function-body identity changed";
      runtime.state.functions<-functions;if kind>=2 then log"functions-written");
   classify=(fun error->log("classify:"^Printexc.to_string error);match error with Command_fault id->(match id mod 4 with
       0->P.Failure_unbound"missing"|1->P.Failure_command(id mod 7)|2->P.Failure_filesystem 2|_->P.Failure_other error)
       |_->P.Failure_other error);
   simple_word=(fun command->log("name:"^string_of_int command.id);if command.negated then None else Some("\001qcmd\002"^string_of_int command.id));
   strerror=(fun code->log("strerror:"^string_of_int code);"errno "^string_of_int code);
   report=(fun text channel->Buffer.add_string runtime.output(Printf.sprintf"err[%d]=%s"channel text);unit_effect report_mode(Printf.sprintf"report:%d:%s"channel text));
   command_exit=(fun status->log("command-exit:"^string_of_int status);Exit status);
 }in
 dispatch:=(fun channel command->engine effects channel command);
 runtime,(fun command->engine effects 10 command)
let check_ast ?(expansions=[]) ?(plans=[]) ?fault ?(kind=0) ?(pause_mode=0) ?(report_mode=0) ?(initial=(5,0,false,false)) views command=
 incr ast_checked;
 let old,startold=ast_runtime ~initial ~fault ~kind ~pause_mode ~report_mode ~plans ~expansions views O.run_command in
 let fresh,startnew=ast_runtime ~initial ~fault ~kind ~pause_mode ~report_mode ~plans ~expansions views E.run_command in
 let expected=observe old(fun()->startold command)and actual=observe fresh(fun()->startnew command)in
 if expected<>actual then failwith(Printf.sprintf"AST mismatch case=%d command=%d pause=%d report=%d fault=%s old=%s new=%s"!ast_checked command.id pause_mode report_mode
  (match fault with None->"none"|Some n->string_of_int n)(Marshal.to_string expected[]|>String.escaped)(Marshal.to_string actual[]|>String.escaped))
let ()=
 let yes=command 1 0 and no=command 2 1 and fail=command~mode:2 4 1 and delayed=command~mode:1 5 0 in
 let script c=[([c],[])]in
 let rd=command 100 0 in
 let fixtures=[
  [],yes;
  [10,P.Command_not_view yes],command 10 0;
  [10,P.Command_not_view no],command 10 0;
  [10,P.Command_not_view delayed],command 10 0;
  [10,P.Command_not_view(command~mutation:1 11 1)],command 10 0;
  [10,P.Command_group_view(script yes,rd)],command 10 0;
  [10,P.Command_subshell_view(script(command~mutation:2 11 1),rd)],command 10 0;
  [10,P.Command_if_view([],[],rd)],command 10 0;
  [10,P.Command_if_view([],script no,rd)],command 10 0;
  [10,P.Command_if_view([script yes,script no],script fail,rd)],command 10 0;
  [10,P.Command_if_view([script no,script fail;script delayed,script yes],script fail,rd)],command 10 0;
  [10,P.Command_simple_view fail],command 10 0;
  [10,P.Command_group_view(script yes,command~mode:3 102 0)],command 10 0;
  [10,P.Command_group_view(script yes,command 100 1)],command 10 0;
  [10,P.Command_not_view(command 11 0);11,P.Command_group_view(script no,rd)],command 10 0;
  [],command~mode:2 4 1;[],command~mode:2 5 1;[],command~mode:2 6 1;[],command~mode:2 7 1;
  [],command~mode:3 4 1;[],command~mode:3 5 1;[],command~mode:3 6 1;[],command~mode:3 7 1;
  [],command~mode:4 4 1;[],command~mode:4 6 1;[],command~negated:true~mode:2 6 1;
 ]in
 List.iter(fun(views,command)->List.iter(fun initial->List.iter(fun pause_mode->List.iter(fun report_mode->check_ast ~initial ~pause_mode ~report_mode views command)[0;1;2;3;4])[0;1;2;3;4])[(5,0,false,false);(5,0,true,true);(5,7,true,true)])fixtures;
 List.iter(fun(views,command)->List.iter(fun kind->for fault=0 to 30 do
  check_ast ~fault ~kind ~initial:(5,0,true,true) views command;
  check_ast ~fault ~kind ~pause_mode:1 ~report_mode:1 ~initial:(5,0,true,true) views command
 done)[0;1])fixtures;
 let random=Random.State.make[|12345;67|]in
 for _=1 to 10000 do
  let leaf id=command ~mode:(Random.State.int random 5) ~mutation:(Random.State.int random 5) id (Random.State.int random 3)in
  let body ()=List.init(Random.State.int random 4)(fun _->[leaf(Random.State.int random 50)],[])in
  let arms=List.init(Random.State.int random 5)(fun _->body(),body())in
  let view=P.Command_if_view(arms,body(),rd)in
  check_ast ~initial:(5,Random.State.int random 5-2,Random.State.bool random,Random.State.bool random)
   ~pause_mode:(Random.State.int random 2)~report_mode:(Random.State.int random 2)[10,view](command 10 0)
 done;
 let arms=List.init 10000(fun _->script no,script fail)in
 check_ast [10,P.Command_if_view(arms,script yes,rd)](command 10 0);
 let chain=List.init 25(fun n->1000+n,P.Command_not_view(command(1001+n)0))in
 check_ast ~pause_mode:1 chain (command 1000 0);
 Printf.printf"shell execution AST: %d results/states/effects/scopes/async phases passed\n%!"!ast_checked

let () =
 let before= !ast_checked in
 let script c=[([c],[])]in
 let cond=command 301 0 and body=command 302 0 and rd=command 300 0 and root=command 303 0 in
 let controls=[command 10 8;command~mode:2 10 8;command~mode:2 11 8;command~mode:2 12 8;command~mode:2 13 8;
   command~mode:2 14 8;command~mode:2 15 8;command~mode:2 16 8;command~mode:2 17 8;command~mode:2 18 8;
   command~mode:3 10 8;command~mode:4 12 8;command~mode:1 20 7;command~mutation:1 21 2]in
 let fixtures=ref[]in
 List.iter(fun until->List.iter(fun outcome->
  let continuing=if until then 1 else 0 and stopping=if until then 0 else 1 in
  let plans=[301,[command 31 continuing;command~mode:1 32 continuing;command 33 stopping];302,[outcome;command 34 7]]in
  fixtures:=(plans,[303,P.Command_while_view(until,script cond,script body,rd)])::!fixtures
 )controls)[false;true];
 List.iter(fun words->List.iter(fun outcome->fixtures:=([302,[outcome;command 34 7]],[303,P.Command_for_view("value",words,script body,rd)])::!fixtures)controls)
  [None;Some(command 50 0);Some(command 51 1);Some(command~mode:1 52 1);Some(command~mode:2 53 1);Some(command~mode:3 54 1)];
 List.iter(fun(plans,views)->List.iter(fun pause_mode->List.iter(fun initial->
  check_ast ~plans ~pause_mode ~initial views root
 )[(5,0,false,false);(5,2,true,true)])[0;1])!fixtures;
 List.iteri(fun index(plans,views)->if index mod 4=0 then List.iter(fun kind->for fault=0 to 60 do
  check_ast ~plans ~fault ~kind views root;
  check_ast ~plans ~fault ~kind ~pause_mode:1 views root
 done)[0;1;2;3])!fixtures;
 let random=Random.State.make[|314159;26|]in
 for _=1 to 5000 do
  let until=Random.State.bool random in
  let continuing=if until then 1 else 0 and stopping=if until then 0 else 1 in
  let plan=List.init(Random.State.int random 6)(fun id->command~mode:(Random.State.int random 2)(100+id)continuing)@[command 200 stopping]in
  let outcome=List.nth controls(Random.State.int random(List.length controls))in
  let view=if Random.State.bool random then P.Command_while_view(until,script cond,script body,rd)
    else P.Command_for_view("random",(if Random.State.bool random then None else Some(command~mode:(Random.State.int random 2)51 1)),script body,rd)in
  check_ast ~plans:[301,plan;302,[outcome;command 34 7]] ~pause_mode:(Random.State.int random 2)
   ~initial:(5,Random.State.int random 5-2,Random.State.bool random,Random.State.bool random)[303,view]root
 done;
 Printf.printf"shell execution loops: %d results/states/effects/scopes/async phases passed\n%!"(!ast_checked-before)

let loop_bound engine =
 let condition=ref 0 and condition_calls=ref 0 and body_calls=ref 0 and pause_calls=ref 0 and cleanups=ref 0 in
 let effects={E.command_condition={get_condition=(fun()-> !condition);put_condition=(fun count->condition:=count)};
  pause=(fun()->incr pause_calls;Lwt.return_unit);
  view=(fun _->P.Command_while_view(false,[([1],[])],[([2],[])],0));
  simple=(fun _ _->assert false);invoke_command=(fun _ _->assert false);
  command_list=(fun script _->(if script=[([1],[])]then incr condition_calls else incr body_calls);Lwt.return 0);
  redirect=(fun _ context body->body context);subshell=(fun body->body());
  consumable=(fun context->context,(fun()->incr cleanups;Lwt.return_unit));
  expand_values=(fun _ _->assert false);positions=(fun()->[]);set_variable=(fun _ _->assert false);
  classify_loop=(fun error->P.Failure_loop_other error);break=(fun depth->Loop_break_exn depth);continue=(fun depth->Loop_continue_exn depth);
  word=(fun _->None);expand_subject=(fun _ _->assert false);expand_pattern=(fun _ _->assert false);matches=(fun _ _->assert false);
  get_functions=(fun()->[]);put_functions=(fun _->assert false);classify=(fun error->P.Failure_other error);simple_word=(fun _->None);
  strerror=string_of_int;report=(fun _ _->Lwt.return_unit);command_exit=(fun status->Exit status)}in
 let promise=engine effects () 0 in
 let status=match Lwt.state promise with Lwt.Return status->status|Lwt.Fail error->raise error|Lwt.Sleep->failwith"lean bound unexpectedly slept"in
 status,!condition,!condition_calls,!body_calls,!pause_calls,!cleanups
let ()=
 let expected=loop_bound O.run_command and actual=loop_bound E.run_command in
 if expected<>actual || actual<>(0,0,100001,100001,100002,1)then failwith"historical while iteration bound changed";
 Printf.printf"shell execution loops: historical 100001-iteration guard and cleanup matched\n%!"

let () =
 let old_consumable= !(Shell.consumable)in
 let sentinel_state=ref None in
 let sentinel ()=Lwt.return"sentinel"in
 let install ()=Shell.consumable:=[sentinel,sentinel_state]in
 let check_cleanup ()=match !(Shell.consumable)with
  |[(source,state)]when source==sentinel && state==sentinel_state->()
  |_->failwith"production consumable source/ref identity leaked or changed"
 in
 let run script expected_output expected_status=
  install();let calls=ref 0 and output=Buffer.create 32 in
  let io=Shell.make_io ~read:(fun _ _->Lwt.return"")~write:(fun _ text->Buffer.add_string output text;Lwt.return_unit)
    ~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  let stdin ()=incr calls;Lwt.return"a\nb\n"in
  let out={Shell.o=(fun text->Buffer.add_string output text;Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
  let status=Lwt_main.run(Shell.script_exit(fun()->Shell.run_script io script~stdin out))in
  if status<>expected_status || Buffer.contents output<>expected_output || !calls<>1 then failwith"production while/for input/status regression";
  check_cleanup()
 in
 run "while IFS= read -r line; do printf '[%s]' \"$line\"; done" "[a][b]"0;
 run "while read line; do for item in 1 2; do if test \"$line\" = b; then break 2; fi; printf '%s%s' \"$line\" \"$item\"; done; done" "a1a2"0;
 run "while read line; do for item in 1 2; do printf '%s%s' \"$line\" \"$item\"; continue 2; done; done" "a1b1"0;
 run "f() { while read line; do return 7; done; }; f" ""7;
 run "set -u; while read line; do printf '%s' \"$undefined\"; done" ""1;
 install();
 let input,_=Lwt.task()in
 let io=Shell.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let out={Shell.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
 let input_calls=ref 0 in
 let waiting=Shell.run_script io "while read line; do :; done" ~stdin:(fun()->incr input_calls;input)out in
 for _=1 to 4 do Lwt_main.run(Lwt.pause())done;
 if !input_calls<>1 then failwith"production pending input was not requested exactly once";
 if List.length !(Shell.consumable)<>2 || Lwt.state waiting<>Lwt.Sleep then failwith"production pending consumable was not registered";
 Lwt.cancel waiting;
 check_cleanup();
 Shell.consumable:=old_consumable;
 Printf.printf"shell execution loops: production consumable closure/ref identity, input caching, break/continue/return/error/cancel cleanup passed\n%!"

let () =
 let before= !ast_checked in
 let token ?(nonword=false) id text=let base=command id 0 in {base with text;negated=nonword}in
 let subject=token 501 "subject"and first=token 502 "first"and second=token 503 "second"and third=token 504 "third"in
 let script c=[([c],[])]in
 let yes=command 510 7 and no=command 511 3 and rd=command 512 0 and root=command 513 0 in
 let expansions=["subject",(0,["alpha";"beta"]);"first",(0,["never";"alpha*"]);"second",(1,["nope"]);"third",(0,["raise-pattern"]);"bad",(2,["*"])]in
 let fixtures=[
  expansions,[513,P.Command_case_view(subject,[],rd)];
  expansions,[513,P.Command_case_view(subject,[[],script no],rd)];
  expansions,[513,P.Command_case_view(subject,[[first;second],script yes;[third],script no],rd)];
  expansions,[513,P.Command_case_view(subject,[[second],script yes;[first],script no],rd)];
  expansions,[513,P.Command_case_view(subject,[[token~nonword:true 520 "first";second],script no;[first],script yes],rd)];
  expansions,[513,P.Command_case_view(token~nonword:true 521 "ignored",[[token 522 "*"],script yes],rd)];
  expansions,[513,P.Command_case_view(subject,[[first;token 523 "bad"],script yes],rd)];
  expansions,[513,P.Command_case_view(subject,[[third],script yes],rd)];
  expansions,[513,P.Command_case_view(subject,[[first],script yes],command~mode:3 514 0)];
  expansions,[513,P.Command_case_view(subject,[[first],script yes],command 514 1)];
  [],[513,P.Command_function_view("same",yes)];
  [],[513,P.Command_function_view("fresh",no)];
  [],[513,P.Command_function_view("",yes)];
 ]in
 List.iter(fun(expansions,views)->List.iter(fun initial->List.iter(fun pause_mode->List.iter(fun report_mode->check_ast~expansions~initial~pause_mode~report_mode views root)[0;1;2;3;4])[0;1;2;3;4])[(5,0,false,false);(5,0,true,true);(5,2,true,true)])fixtures;
 List.iter(fun(expansions,views)->List.iter(fun kind->for fault=0 to 40 do
  check_ast~expansions~fault~kind views root;
  check_ast~expansions~fault~kind~pause_mode:1~report_mode:1 views root
 done)[0;1;2;3])fixtures;
 let random=Random.State.make[|271828;1828|]in
 let words=["first";"second";"third";"bad";"*";"alpha*";"nomatch"]in
 for _=1 to 5000 do
  let arms=List.init(Random.State.int random 7)(fun _->
   List.init(Random.State.int random 5)(fun id->token~nonword:(Random.State.int random 5=0)(600+id)(List.nth words(Random.State.int random(List.length words)))),script(command~mode:(Random.State.int random 5)(Random.State.int random 20)(Random.State.int random 8)))in
  let expansions=List.map(fun word->word,(Random.State.int random 3,List.init(Random.State.int random 3)(fun _->List.nth words(Random.State.int random(List.length words)))))words in
  check_ast~expansions~initial:(5,Random.State.int random 5-2,Random.State.bool random,Random.State.bool random)~pause_mode:(Random.State.int random 2)[513,P.Command_case_view(subject,arms,rd)]root
 done;
 check_ast~expansions [513,P.Command_case_view(subject,[(List.init 50000(fun id->token(1000+id)"nomatch")),script no;[first],script yes],rd)]root;
 let body=command 9999 0 in
 let table=List.init 250000(fun id->string_of_int id,body)in
 let expected=("fresh",body)::List.remove_assoc"fresh"table and actual=P.set_function"fresh"body table in
 if expected<>actual then failwith"large function table differed";
 let suffix=["same",command 9998 1;"other",body]in
 let actual=P.set_function"same"body(("same",command 9997 1)::suffix)in
 if List.tl actual != suffix || snd(List.hd actual)!=body then failwith"function replacement lost suffix or body identity";
 Printf.printf"shell execution case/function: %d outcomes/states/effects/scopes/async phases passed; large pattern and function tables matched\n%!"(!ast_checked-before)

let () =
 let output=Buffer.create 32 and calls=ref[]in
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ text->Buffer.add_string output text;Lwt.return_unit)
  ~cwd:"/"~env:[]~action:(fun~cwd:_ argv~stdin:_->
    calls:= !calls@[List.hd argv];Lwt.return(Some(0,(if List.hd argv="probe-first"then"x"else"never"),"")))()in
 let out={Shell.o=(fun text->Buffer.add_string output text;Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
 let status=Lwt_main.run(Shell.run_script io "case x in $(probe-first)|$(probe-second)) printf selected ;; $(probe-unvisited)) printf bad ;; esac" ~stdin:Cmd.no_input out)in
 if status<>0 || Buffer.contents output<>"selected" || !calls<>["probe-first";"probe-second"]then failwith"production case expansion order/laziness changed";
 Buffer.clear output;
 let old=Shell.Syntax.Simple[Shell.Syntax.W"false"]and kept=Shell.Syntax.Simple[Shell.Syntax.W"true"]and older=Shell.Syntax.Simple[Shell.Syntax.W":"]in
 let suffix=["keep",kept;"f",older]in
 io.Shell.state<-Shell.State.with_funcs io.state (("f",old)::suffix);
 let status=Lwt_main.run(Shell.run_script io "f() { printf new; }; f" ~stdin:Cmd.no_input out)in
 if status<>0 || Buffer.contents output<>"new" || List.tl io.state.Shell.State.state_funcs!=suffix || snd(List.nth io.state.Shell.State.state_funcs 2)!=older then
  failwith"production function registration lost first-binding/suffix/body semantics";
 Printf.printf"shell execution case/function: production expansion order/laziness and function-table identity passed\n%!"

(* Exact pre-migration adapter. These test-only type projections do not invoke
   the replacement executor, and keep the two native implementations separate. *)
module F=Ocaml_shell_execution_adapter_reference
let frozen_condition effects={F.get_condition=effects.E.get_condition;put_condition=effects.E.put_condition}
let frozen_execution effects={F.condition=frozen_condition effects.E.condition;
 get_status=effects.E.get_status;put_status=effects.E.put_status;
 get_errexit=effects.E.get_errexit;get_pipefail=effects.E.get_pipefail;
 is_negated=effects.E.is_negated;run_command=effects.E.run_command_effect;
 stage=effects.E.stage;capture=effects.E.capture;contents=effects.E.contents;exit=effects.E.exit}
let frozen_command effects={F.command_condition=frozen_condition effects.E.command_condition;
 pause=effects.E.pause;view=effects.E.view;simple=effects.E.simple;command=effects.E.invoke_command;
 list=effects.E.command_list;redirect=effects.E.redirect;subshell=effects.E.subshell;consumable=effects.E.consumable;
 expand_values=effects.E.expand_values;positions=effects.E.positions;set_variable=effects.E.set_variable;
 classify_loop=effects.E.classify_loop;break=effects.E.break;continue=effects.E.continue;
 word=effects.E.word;expand_subject=effects.E.expand_subject;expand_pattern=effects.E.expand_pattern;
 matches=effects.E.matches;get_functions=effects.E.get_functions;put_functions=effects.E.put_functions;
 classify=effects.E.classify;simple_word=effects.E.simple_word;strerror=effects.E.strerror;
 report=effects.E.report;command_exit=effects.E.command_exit}
let weak_handles=ref(fun()->[||])
let weak_seen=ref[]
let weak value=let cell=Weak.create 1 in Weak.set cell 0(Some value);fun()->Weak.check cell 0
let sample_weak ()=Gc.full_major();Gc.full_major();(!weak_handles)()
let record_weak ()=weak_seen:=sample_weak()::!weak_seen
let[@inline never] weak_direct marker promise command=
 record_weak();ignore(Sys.opaque_identity(marker,command));promise
let[@inline never] weak_primitive marker value ()=ignore(Sys.opaque_identity marker);value
let[@inline never] weak_construct original mode=
 let provider=ref"provider"and unused=ref"unused"and command=ref"command"in
 let promise,_=Lwt.task()in
 let roots=[weak provider;weak unused;weak command]in
 weak_handles:=(fun()->Array.of_list(List.map(fun check->check())roots));
 let effects={E.condition={get_condition=(fun()->0);put_condition=ignore};
  get_status=weak_primitive unused 0;put_status=ignore;get_errexit=(fun()->false);get_pipefail=(fun()->false);
  is_negated=(fun _->false);run_command_effect=weak_direct provider promise;
  stage=(fun _ _ _->assert false);capture=(fun()->());contents=(fun _->"");exit=(fun status->Exit status)}in
 if original then match mode with
  |0->F.pipeline(frozen_execution effects)[command]
  |1->F.andor(frozen_execution effects)([command],[])
  |_->F.run_list(frozen_execution effects)[[command],[]]
 else match mode with
  |0->E.pipeline effects [command]
  |1->E.andor effects ([command],[])
  |_->E.run_list effects [[command],[]]
let weak_observe original mode=
 weak_seen:=[];let promise=weak_construct original mode in
 let pending=sample_weak()in
 Lwt.cancel promise;
 let terminal=sample_weak()in
 ignore(Sys.opaque_identity promise);List.rev !weak_seen,pending,terminal
let ()=
 List.iter(fun mode->
  let old=weak_observe true mode and fresh=weak_observe false mode in
  if old<>fresh then begin
   let flags a=String.concat"/"(Array.to_list(Array.map string_of_bool a))in
   let show(rows,pending,terminal)=String.concat","(List.map flags rows)^" pending="^flags pending^" terminal="^flags terminal in
   Printf.eprintf"execution Weak mode=%d old=%s Source=%s\n%!"mode(show old)(show fresh);
   failwith"execution provider/command/caller-frame lifetime changed"
  end;
  let rows,_,terminal=old in
  if List.length rows<>1||not(List.hd rows).(0)||not(List.hd rows).(2)||Array.exists Fun.id terminal then
   failwith"execution Weak oracle lost provider/command/terminal sensitivity"
 )[0;1;2];
 Printf.printf"shell execution: direct/and-or/list provider and command Weak callback/pending/cancel phases match each backend\n%!"
let[@inline never] weak_simple marker promise command context=
 record_weak();ignore(Sys.opaque_identity(marker,command,context));promise
let[@inline never] weak_body marker promise body context=
 record_weak();ignore(Sys.opaque_identity(marker,body,context));promise
let[@inline never] weak_report marker promise text context=
 record_weak();ignore(Sys.opaque_identity(marker,text,context));Lwt.map ignore promise
let[@inline never] weak_command_view branch command=match branch with
 |0->P.Command_simple_view command
 |1->P.Command_group_view([([command],[])],command)
 |2->P.Command_subshell_view([([command],[])],command)
 |3->P.Command_not_view command
 |_->raise(Command_fault 2)
let[@inline never] weak_command_construct original branch=
 let provider=ref"command provider"and unused=ref"unused command provider"and command=ref"command"and context=ref"context"in
 let promise,_=Lwt.task()in
 let roots=[weak provider;weak unused;weak command;weak context]in
 weak_handles:=(fun()->Array.of_list(List.map(fun check->check())roots));
 let effects={E.command_condition={get_condition=(fun()->0);put_condition=ignore};
  pause=(fun()->Lwt.return_unit);view=weak_command_view branch;
  simple=weak_simple provider promise;invoke_command=weak_simple provider promise;
  command_list=weak_body provider promise;
  redirect=(fun _ context body->body context);subshell=(fun body->body());
  consumable=(fun context->context,(fun()->Lwt.return_unit));
  expand_values=(fun _ _->Lwt.return_nil);positions=(fun()->[]);set_variable=(fun _ _->());
  classify_loop=(fun error->P.Failure_loop_other error);break=(fun depth->Loop_break_exn depth);continue=(fun depth->Loop_continue_exn depth);
  word=(fun _->None);expand_subject=(fun _ _->Lwt.return_nil);expand_pattern=(fun _ _->Lwt.return_nil);matches=(fun _ _->false);
  get_functions=weak_primitive unused [];put_functions=ignore;classify=(fun error->if branch=4 then P.Failure_filesystem 2 else if branch=5 then P.Failure_unbound"missing"else P.Failure_other error);simple_word=(fun _->None);
  strerror=string_of_int;report=weak_report provider promise;command_exit=(fun status->Exit status)}in
 if original then F.run_command(frozen_command effects)context command else E.run_command effects context command
let weak_command_observe original branch=
 weak_seen:=[];let promise=weak_command_construct original branch in
 let pending=sample_weak()in Lwt.cancel promise;let terminal=sample_weak()in
 ignore(Sys.opaque_identity promise);List.rev !weak_seen,pending,terminal
let ()=
 List.iter(fun branch->
  let old=weak_command_observe true branch and fresh=weak_command_observe false branch in
  if old<>fresh then begin
   let flags a=String.concat"/"(Array.to_list(Array.map string_of_bool a))in
   let show(rows,pending,terminal)=String.concat","(List.map flags rows)^" pending="^flags pending^" terminal="^flags terminal in
   Printf.eprintf"command Weak branch=%d old=%s Source=%s\n%!"branch(show old)(show fresh);
   failwith"command provider/context/catch-frame lifetime changed"
  end;
  let rows,_,terminal=old in
  if List.length rows<>1||not(List.hd rows).(0)||(branch<4 && not(List.hd rows).(2))||not(List.hd rows).(3)||Array.exists Fun.id terminal then
   failwith"command Weak oracle lost provider/command/context/terminal sensitivity"
 )[0;1;2;3;4;5];
 Printf.printf"shell execution: simple/group/subshell/negation/error-report provider/context Weak callback/pending/cancel phases match each backend\n%!"
let ()=
 let runtime=make_runtime ~initial:(0,0,false,false) ~fault:None ~kind:0 in
 let error=Failure"same execution exception object"in
 let inspect start expected_phase=
  let observed=try match Lwt.state(start())with Lwt.Fail actual when actual==error->`Failed|_->failwith"exception object changed"with actual when actual==error->`Thrown in
  if observed<>expected_phase then failwith"exception handler phase changed"
 in
 let identities=List.map(fun original->
  let execute effects action=if original then F.execute(frozen_execution effects)action else E.execute effects action in
  let failed=Lwt.fail error in
  let effects={runtime.effects with E.stage=(fun _ _ _->failed)}in
  let action=P.Execution_final_stage(command 1 0,None,(fun _->raise error))in
  let identical=execute effects action == failed in
  inspect(fun()->execute effects action)`Failed;
  inspect(fun()->execute {effects with E.stage=(fun _ _ _->raise error)}action)`Thrown;
  inspect(fun()->execute {effects with E.stage=(fun _ _ _->Lwt.return 0)}action)`Failed;
  let pending,wake=Lwt.task()in
  let promise=execute {effects with E.stage=(fun _ _ _->pending)}action in
  Lwt.wakeup wake 0;
  (match Lwt.state promise with Lwt.Fail actual when actual==error->()|_->failwith"pending final-stage continuation exception identity changed");
  identical
 )[true;false]in
 if List.hd identities<>List.nth identities 1 then failwith"failed final-stage promise aliasing changed";
 Printf.printf"shell execution: exact final-stage promise/error identities and invocation/continuation exception phases match\n%!"
