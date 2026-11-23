module P=Find_command
module E=Find_expression
module R=Ocaml_find_command_reference
let checked=ref 0
let check label condition=incr checked;if not condition then failwith label
let context=Lwt.new_key()
type state={follow:bool;mutable action:bool;mutable traversals:int;mutable finishes:int}
let rec tree=function E.Prim value->value|E.Not value->"not("^tree value^")"|E.And(a,b)->"and("^tree a^","^tree b^")"
 |E.Or(a,b)->"or("^tree a^","^tree b^")"|E.Comma(a,b)->"comma("^tree a^","^tree b^")"
let error=function R.Bad message->"Bad:"^message|Vfs.Err n->"Vfs.Err:"^string_of_int n|error->Printexc.to_string error
let scenario ?fault ?(kind=0) ?(cancel=false) ?cancel_after ?(future=false) seed mode trigger args=
 let run engine=
  let events=ref[]and pending=Queue.create()and remaining=ref fault and io=ref 0 in
  let created=ref None and stored=ref None and selected_tokens=ref[]and retained=ref None in
  let log message=
   events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))message):: !events;
   match !remaining with
   |Some 0->remaining:=None;if kind=0 then raise(R.Bad"injected setup Bad")else if kind=1 then failwith"injected command primitive"else raise(Vfs.Err 7)
   |Some n->remaining:=Some(n-1)|None->()in
  let state_handle state=match !created with Some original->check "state handle identity"(state==original)|_->failwith"state used before create"in
  let stream_handle stream=match !stored with Some original->check "stream handle identity"(stream==original)|_->failwith"stream used before create"in
  let pop stream=stream_handle stream;log("pop:"^String.concat"|" !stream);match !stream with []->None|value::rest->stream:=rest;Some value in
  let argument stream=match pop stream with Some value->value|None->raise(R.Bad"missing model argument")in
  let respond name value=
   incr io;log("io:"^name^":"^string_of_int !io);
   if trigger<>0&&trigger<> !io then Lwt.return value else match mode with
   |0->Lwt.return value|1->raise(R.Bad"I/O threw Bad")|2->Lwt.fail(R.Bad"I/O rejected Bad")
   |3->failwith"I/O threw"|4->Lwt.fail(Failure"I/O rejected")
   |kind->let promise,wake=Lwt.task()in Queue.add(fun()->if kind=6 then Lwt.wakeup_exn wake(R.Bad"delayed Bad")
     else if kind=7 then Lwt.wakeup_exn wake(Failure"delayed failure")else if kind=8 then Lwt.wakeup_exn wake Lwt.Canceled else Lwt.wakeup wake value)pending;promise in
  let native={
   P.checked_selection=(fun args->log("selection:"^String.concat"|"args);let result=E.initial args in let _,tokens=result in selected_tokens:=tokens;result);
   native_create=(fun follow->log("create:"^string_of_bool follow);let state={follow;action=false;traversals=0;finishes=0}in created:=Some state;state);
   native_now=(fun()->log"clock";if seed land 1<>0 then Int64.float_of_bits 0xfff8000000000042L else 1234567890.);
   native_stream=(fun tokens->log"stream";check "borrowed token list identity"(tokens== !selected_tokens);let value=ref tokens in stored:=Some value;value);
   native_pop=pop;
   checked_predicate=(fun state now stream token->state_handle state;stream_handle stream;log("predicate:"^token^":"^Int64.to_string(Int64.bits_of_float now));
    if token="-pred"then P.Inl(Some"predicate")else if token="-parg"then P.Inl(Some("predicate:"^argument stream))
    else if token="-pbad"then P.Inr"predicate rejected"else P.Inl None);
   checked_action=(fun state stream token->state_handle state;stream_handle stream;log("action:"^token);
    if token="-act"then(state.action<-true;P.Inl"action")else if token="-arg"then(state.action<-true;P.Inl("action:"^argument stream))
    else if token="-noop"then P.Inl"noop"else P.Inr("unknown model action:"^token));
   checked_evaluate=(fun state op->state_handle state;log("evaluate:"^op);if seed land 2<>0 then state.action<-not state.action;"run:"^op);
   checked_constant=(fun state value->state_handle state;log("constant:"^string_of_bool value);"constant:"^string_of_bool value);
   checked_print=(fun state suffix->state_handle state;log("print:"^suffix);if seed land 4<>0 then state.action<-not state.action;"print:"^suffix);
   native_primitive=(fun value->log("primitive:"^value);E.Prim value);
   checked_parse=(fun stream primary->stream_handle stream;log"parse";retained:=Some primary;
    match Find_expression_adapter.parse_with primary stream with Ok tree->P.Inl tree|Error message->P.Inr message);
   native_bad=(fun message->log("raise-bad:"^message);raise(R.Bad message));
   native_catch_bad=(fun body->try P.Inl(body())with R.Bad message->P.Inr message);
   native_has_action=(fun state->state_handle state;log("has-action:"^string_of_bool state.action);state.action);
   checked_default=(fun action expression print->log("default:"^string_of_bool action);E.default_action action expression print);
   checked_traverse=(fun state paths expression->state_handle state;log("traverse:"^String.concat"|"paths^":"^tree expression);state.traversals<-state.traversals+1;respond "traverse"());
   checked_finish=(fun state->state_handle state;log"finish";state.finishes<-state.finishes+1;respond "finish"7);
   native_bind=(fun promise next->log"bind";Lwt.bind promise next);
   native_report=(fun message->log("report:"^message);respond "report"());
   native_map_status=(fun promise status->log("map-status:"^string_of_int status);Lwt.map(fun()->status)promise)
  }in
  let made=try Some(Lwt.with_value context(Some 777)(fun()->engine native args)),None with error->None,Some(error)in
  let phase()=match made with Some promise,_->(match Lwt.state promise with Lwt.Return status->`Return status|Lwt.Fail e->`Failed(error e)|Lwt.Sleep->`Pending)
   |_,Some e->`Thrown(error e)|_->assert false in
  let state()=(Option.map(fun s->s.follow,s.action,s.traversals,s.finishes)!created),Option.map(fun stream-> !stream)!stored in
  let snapshots=ref[("initial",phase(),state(),List.rev !events)]in
  let cancel_now()=let scope=try(match made with Some promise,_->Lwt.cancel promise|_->());"cancel returned"with e->"cancel threw:"^error e in
   snapshots:=(scope,phase(),state(),List.rev !events):: !snapshots in
  if cancel then cancel_now();let wakes=ref 0 in
  while not(Queue.is_empty pending)do let wake=Queue.take pending in
   let scope=try Lwt.with_value context(Some 999)wake;"wake returned"with e->"wake threw:"^error e in
   snapshots:=(scope,phase(),state(),List.rev !events):: !snapshots;incr wakes;if cancel_after=Some !wakes then cancel_now()done;
  if future then(match !retained,!stored with Some primary,Some stream->
   List.iter(fun tokens->stream:=tokens;let outcome=try Lwt.with_value context(Some 888)(fun()->"tree:"^tree(primary()))with e->"threw:"^error e in
    snapshots:=(outcome,phase(),state(),List.rev !events):: !snapshots)[["-arg";"later"];["-pbad"];[]]
   |_->());
  List.rev !snapshots,List.length !events in
 let expected,count=run R.run and actual,_=run P.run in
 if expected<>actual then begin
  let dump label snapshots=List.iter(fun(scope,phase,_,events)->Printf.eprintf"%s %s %s\n%s\n%!"label scope(match phase with`Return n->"return:"^string_of_int n|`Failed e->"failed:"^e|`Thrown e->"throw:"^e|`Pending->"pending")(String.concat"\n"events))snapshots in
  dump"old"expected;dump"new"actual
 end;
 check("find command scope/state "^String.concat" "args)(expected=actual);count
let ()=
 let cases=[[];["path"];["-pred"];["-act"];["-noop"];["-parg";"value"];["-arg";"value"];["-arg"];["-pbad"];["-unknown"];
 ["-pred";"-a";"-act"];["!";"-pred";"-o";"-arg";"x"];["(";"-pred";")"];["(";"-pred"];["-pred";")"];["-L";"path";"-noop"]]in
 List.iter(fun args->for seed=0 to 7 do for mode=0 to 8 do List.iter(fun trigger->
  ignore(scenario ~future:true seed mode trigger args);
  if mode>=5 then(ignore(scenario ~cancel:true seed mode trigger args);ignore(scenario ~cancel_after:1 seed mode trigger args))) [0;1;2]done done)cases;
 List.iter(fun args->List.iter(fun mode->let count=scenario 0 mode 0 args in
  for fault=0 to count-1 do for kind=0 to 2 do ignore(scenario ~fault ~kind 0 mode 0 args)done done)[0;5])cases;
 let out=Buffer.create 32 and err=Buffer.create 32 in
 let write buffer text=Buffer.add_string buffer text;Lwt.return_unit in
 let ctx={Cmd.cwd="/";env=[];out=write out;err=write err;stdin=Cmd.no_input;piped=false;run=(fun _~stdin:_~out:_->failwith"unexpected process run")}in
 let run args=match Lwt.state(Findx.find ctx args)with Lwt.Return status->status|Lwt.Fail e->raise e|Lwt.Sleep->failwith"unexpected pending production find"in
 check "production empty expression/default print"(run[]=0&&Buffer.contents out=".\n"&&Buffer.contents err="");
 Buffer.clear out;Buffer.clear err;
 check "production Bad-only setup report"(run["-unknown"]=1&&Buffer.contents out=""&&Buffer.contents err="find: unknown predicate `-unknown'\n");
 Printf.printf"Find command: %d handle/stream/primary/default/setup-catch/context/async/cancellation comparisons passed\n"!checked
