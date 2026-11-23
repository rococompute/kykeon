open Lwt.Infix
module E=Shell_execution_adapter
module O=Ocaml_shell_execution_reference
exception Exit of int
exception Command_fault of int
let context=Lwt.new_key ()
type command={id:int;status:int;text:string;mode:int;negated:bool;mutation:int}
type state={mutable status:int;mutable condition:int;mutable errexit:bool;mutable pipefail:bool;mutable piped:bool;mutable count:int}
type runtime={state:state;events:string list ref;pending:(unit->unit)Queue.t;captures:(int*Buffer.t)list ref;output:Buffer.t;effects:(command,int*Buffer.t)E.effects}
let make_runtime ~initial ~fault ~kind =
 let status,condition,errexit,pipefail=initial in
 let state={status;condition;errexit;pipefail;piped=false;count=0} in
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
  run_command=(fun command->log("direct:"^string_of_int command.id);invoke command None None);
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
 s.status,s.condition,s.errexit,s.pipefail,s.piped,s.count,Buffer.contents runtime.output,List.map(fun(id,b)->id,Buffer.contents b)!(runtime.captures)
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
 let effects={runtime.effects with E.run_command=(fun _->promise)}in
 if E.pipeline effects [command 1 0] != promise || O.run_pipeline effects [command 1 0] != promise then failwith"single-command promise identity";
 Printf.printf "shell execution: %d results/states/ordered effects/async phases passed\n%!" !checked
