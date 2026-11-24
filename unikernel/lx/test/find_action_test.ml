module P=Find_action
module A=Find_action_adapter
module R=Ocaml_find_action_reference
let checks=ref 0
let check label a b=incr checks;if a<>b then failwith label
let error=function R.Bad s|Findx.Bad s->"Bad:"^s|R.Quit->"Quit"|e->Printexc.to_string e
let scenario ?fault ?(fault_errno=false) ?(cancel=false) ?cancel_after seed mode specs statuses=
 let run implementation=
  let old=implementation=`Original and frozen=implementation=`Frozen in
  R.calls:=[];R.fault_after:=(if fault_errno then None else fault);
  let errno_fault=ref(if fault_errno then fault else None)in
  let queue=Queue.create()and io=ref 0 and remaining=ref statuses in
  let has_action=ref false and depth_first=ref false and status=ref 0 and batches=ref[]and out=Buffer.create 1024 in
  Buffer.add_string out "prefix\n";
  let parent={Vfs.ino=70;kind=Vfs.Dir(Hashtbl.create 5);mode=0o755;mtime=0.;nlink=1}in
  let node={Vfs.ino=71;kind=Vfs.File{data=Vfs.Disk{off=0;size=max_int}};mode=0o6751;mtime=1234567890.;nlink=3}in
  let lnode=if seed land 1<>0 then {node with Vfs.ino=72;kind=Vfs.Symlink"target"}else if seed land 2<>0 then {node with Vfs.ino=72;kind=Vfs.Dir(Hashtbl.create 3)}else node in
  if seed land 4<>0 then(match lnode.kind with Vfs.Dir h->Hashtbl.add h "child"node|_->());
  Hashtbl.add(Vfs.entries parent)"name"node;
  let entry={Findx.display=(if seed land 8<>0 then"."else"dir/name");rel="name";node;lnode;depth=4;start="dir";pruned=false}in
  let old_entry={R.display=entry.display;rel=entry.rel;node;lnode;depth=entry.depth;start=entry.start;pruned=false}in
  R.parent_reader:=(fun ~cwd:_ path->if seed land 16<>0 then raise(Vfs.Err Vfs.enoent)else(parent,"name"));
  let respond name value=
   incr io;R.call "io"(name^":"^string_of_int !io);
   if !io mod 3<>1 then Lwt.return value else match mode with
   |0->Lwt.return value|1->raise(Failure"synchronous find callback")|2->Lwt.fail(Failure"rejected find callback")
   |kind->let promise,wake=Lwt.task()in Queue.add(fun()->if kind=4 then Lwt.wakeup_exn wake(Failure"delayed find callback")else if kind=5 then Lwt.wakeup_exn wake Lwt.Canceled else Lwt.wakeup wake value)queue;promise in
  let output text=
   R.call "output"text;
   if seed land 32<>0&& !io=0 then batches:=(["late"],ref["late-arg"]):: !batches;
   respond "out"()in
  let err text=R.call "error"text;respond "err"()in
  let run argv ~stdin ~out:child_out=
   R.call "command"(String.concat"|"argv);
   check "find child stdin identity"true(stdin==Cmd.no_input);check "find child output identity"true(child_out==output);
   if seed land 64<>0 then(match List.rev !batches with(_,last)::_->last:=["changed-live"]|_->());
   if seed land 128<>0 then batches:=(["not-in-snapshot"],ref["later"]):: !batches;
   let rc=match !remaining with []->0|rc::rest->remaining:=rest;rc in respond "run"rc in
  let ctx={Cmd.cwd="/";env=[];out=output;err;stdin=Cmd.no_input;piped=true;run}in
  let st={R.ctx;has_action;depth_first;status;batches;out}in
  let native_state={A.ctx;follow=ref false;maxdepth=ref None;mindepth=ref 0;depth_first;regex_bre=ref true;has_action;status;batches;output=out;quit=R.Quit}in
  R.hook:=(fun name->
   (match !errno_fault with Some 0->raise(Vfs.Err Vfs.enoent)|Some n->errno_fault:=Some(n-1)|None->());
   if seed land 256<>0&&name="basename"then(match !batches with(_,acc)::_->acc:=["basename-hook"]|_->());
   if seed land 512<>0&&name="size"then(node.mode<-0o642;node.mtime<-0.;node.nlink<-99);
   if seed land 1024<>0&&name="size"then(lnode.kind<-Vfs.Dir(Hashtbl.create 1);node.mtime<-nan));
  let original_view e={R.display=e.Findx.display;rel=e.rel;node=e.node;lnode=e.lnode;depth=e.depth;start=e.start;pruned=e.pruned}in
  let native={(A.intrinsics native_state) with
   P.native_basename=R.Filename.basename;native_dirname=R.Filename.dirname;
   checked_replace=Find_xargs_adapter.replace_with{Find_xargs_adapter.bytes with Find_xargs.byte_cut=R.Stubs.cut};
   checked_printf=(fun e fmt->R.printf_directive(original_view e)fmt);
   checked_link_permissions=(fun e->R.perm_string e.Findx.lnode);
   checked_ls_time=(fun e->R.ls_time e.Findx.node.mtime);
   native_size=(fun e->R.Vfs.size e.Findx.node);
   native_render_ls=R.Printf.sprintf "%9d %6d %s %3d agent agent %8d %s %s%s\n";
   native_parent=(fun path->try Some(R.Vfs.parent ~cwd:"/"path)with Vfs.Err _->None);
   native_link_directory_size=(fun e->match e.Findx.lnode.kind with Vfs.Dir h->R.Hashtbl.length h|_->0)}in
  let flush()=R.flush st in
  let evaluate_with ~append ~prune ~quit ~set_failed ~report ~remove ~set_batch ~flush ~run =
   if frozen then A.evaluate_with native ~append ~prune ~quit ~set_failed ~report ~remove ~set_batch ~flush ~run
   else P.evaluate_with native append prune quit set_failed report remove set_batch flush run in
  let compile_with ~set_action ~set_depth ~argument ~next ~add_batch =
   if frozen then A.compile_with ~set_action ~set_depth ~argument ~next ~add_batch
   else P.compile_with set_action set_depth argument next add_batch in
  let finish_with ~flush ~batches ~run ~set_failed ~status =
   if frozen then A.finish_with native ~flush ~batches ~run ~set_failed ~status
   else P.finish_with native flush batches run set_failed status in
  let evaluate op=evaluate_with ~append:(R.Buffer.add_string out) ~prune:(fun e->e.Findx.pruned<-true)
   ~quit:R.Quit ~set_failed:(fun()->status:=1) ~report:err ~remove:(fun parent name->R.Hashtbl.remove(R.Vfs.entries parent)name)
   ~set_batch:(fun handle values->handle:=values) ~flush ~run:(fun argv->run argv ~stdin:Cmd.no_input ~out:output)op entry in
  let compile(token,args)=
   let stream=ref args in
   let next()=R.call "next""";match !stream with []->None|token::rest->stream:=rest;Some token in
   let arg name=R.call "argument"name;match next()with Some value->value|None->raise(R.Bad("missing argument to `"^name^"'"))in
   let result=try if old then Ok(R.compile st ~next ~arg token)else
    match compile_with ~set_action:(fun()->has_action:=true) ~set_depth:(fun()->depth_first:=true) ~argument:arg ~next
     ~add_batch:(fun base->let handle=ref[]in batches:=(base,handle):: !batches;handle)token with
    |Ok op->Ok(fun _->evaluate op)|Error message->Error("Bad:"^message)
    with e->Error(error e)in result,!stream in
  let compiled=ref[]and compile_states=ref[]in
  List.iter(fun spec->let result,stream=compile spec in
   compile_states:=((match result with Ok _->`Compiled|Error e->`Error e),stream,!has_action,!depth_first,List.map(fun(base,acc)->base,!acc)!batches):: !compile_states;
   match result with Ok fn->compiled:=fn:: !compiled|_->())specs;
  let rec eval_all=function[]->Lwt.return_unit|fn::rest->Lwt.bind(fn old_entry)(fun value->R.call "result"(string_of_bool value);eval_all rest)in
  let made=try Some(Lwt.bind(eval_all(List.rev !compiled))(fun()->if old then R.finish st else
   finish_with ~flush ~batches:(fun()-> !batches) ~run:(fun argv->run argv ~stdin:Cmd.no_input ~out:output)
    ~set_failed:(fun()->status:=1) ~status:(fun()-> !status))),None with e->None,Some(error e)in
  let phase()=match made with Some p,_->(match Lwt.state p with Lwt.Return n->`Return n|Lwt.Fail e->`Failed(error e)|Lwt.Sleep->`Pending)|_,Some e->`Thrown e|_->assert false in
  let state()= !has_action,!depth_first,!status,Buffer.contents out,(if old then old_entry.R.pruned else entry.Findx.pruned),
   List.map(fun(base,acc)->base,!acc)!batches,node.mode,Int64.bits_of_float node.mtime,node.nlink,Hashtbl.mem(Vfs.entries parent)"name"in
  let snapshots=ref[("initial",phase(),state(),List.rev !R.calls)]in
  let cancel_now()=let scope=try(match made with Some p,_->Lwt.cancel p|_->());"cancel returned"with e->"cancel threw:"^error e in snapshots:=(scope,phase(),state(),List.rev !R.calls):: !snapshots in
  if cancel then cancel_now();let wakes=ref 0 in
  while not(Queue.is_empty queue)do let wake=Queue.take queue in let scope=try wake();"wake returned"with e->"wake threw:"^error e in
   snapshots:=(scope,phase(),state(),List.rev !R.calls):: !snapshots;incr wakes;if cancel_after=Some !wakes then cancel_now()done;
  R.hook:=(fun _->());R.fault_after:=None;
  List.rev !compile_states,List.rev !snapshots,List.length !R.calls in
 let old,old_states,count=run `Original and frozen,frozen_states,_=run `Frozen
 and current,current_states,_=run `Generated in
 check "find frozen action oracle" (old,old_states) (frozen,frozen_states);
 if(old,old_states)<>(current,current_states)then begin
  let dump label states=List.iter(fun(scope,phase,_,trace)->Printf.eprintf"%s %s %s\n%s\n%!"label scope(match phase with`Return n->string_of_int n|`Failed e|`Thrown e->e|`Pending->"pending")(String.concat"\n"(List.map(fun(a,b)->a^":"^b)trace)))states in dump"old"old_states;dump"new"current_states
 end;
 check(Printf.sprintf"find actions seed=%d mode=%d"seed mode)(old,old_states)(current,current_states);count
let ()=
 let cases=[["-print",[]];["-print0",[]];["-printf",["%p %s %m\\n"]];["-printf",[]];["-fprint",["file"]];["-fprint0",[]];["-fls",["file"]];["-ls",[]];
 ["-delete",[]];["-prune",[]];["-quit",[]];["-exec",["echo";"{}";"x{}y";";"]];["-execdir",["echo";"{}";";"]];
 ["-ok",["echo";"{}";";"]];["-okdir",["echo";"{}";"+"]];["-exec",[]];["-exec",[";"]];["-exec",["echo";"+"]];
 ["-exec",["one";"{}";"+";"ignored"]];["-execdir",["two";"{}";"+"]];
 ["-exec",["one";"{}";"+"];"-print",[];"-execdir",["two";"{}";"+"]];
 ["-exec",["one";"{}";"+"];"-exec",["two";"{}";"+"];"-execdir",["three";"{}";";"]];
 ["-exec",["";";"]];["-exec",["{}";"+"]];["-unknown",[]];["path",[]]]in
 List.iter(fun specs->List.iter(fun seed->for mode=0 to 5 do
  ignore(scenario seed mode specs[0;1;127]);if mode>=3 then(ignore(scenario ~cancel:true seed mode specs[0;255]);ignore(scenario ~cancel_after:1 seed mode specs[1;0]))done)
  [0;1;2;6;8;14;16;32;64;128;160;256;512;513;1025])cases;
 List.iter(fun specs->List.iter(fun seed->let count=scenario seed 0 specs[1;0]in
  for fault=0 to count-1 do ignore(scenario ~fault seed 0 specs[1;0]);ignore(scenario ~fault ~fault_errno:true seed 0 specs[1;0])done)[0;2;6;256;512])cases;
 List.iter(fun specs->List.iter(fun mode->let count=scenario 160 mode specs[1;0;255]in
  for fault=0 to count-1 do ignore(scenario ~fault 160 mode specs[1;0;255]);ignore(scenario ~fault ~fault_errno:true 160 mode specs[1;0;255])done)[3;4])
  [["-execdir",["echo";"{}";";"]];["-exec",["one";"{}";"+"];"-execdir",["two";"{}";"+"]]];
 Printf.printf"Find actions: %d compilation/storage/append/delete/exec/batch/status/async/cancellation/fault comparisons passed\n"!checks

let production_trace create flush compile evaluate finish lookup =
 let observe promise=match Lwt.state promise with
  |Lwt.Return result->`Return result|Lwt.Sleep->`Pending|Lwt.Fail error->`Fail error in
 let thrown=Failure(String.make 19 'c') and quit=Failure(String.make 13 'q') in
 let weak=Weak.create 1 and phases=ref [] and key=Lwt.new_key () in
 let retained label =
  Gc.full_major();
  phases:=(label,Weak.check weak 0,Lwt.get key):: !phases in
 let output,wake_output=Lwt.task () and child,wake_child=Lwt.task () in
 let messages=ref [] and arguments=ref [] and output_raises=ref false in
 let out text=
  retained "output";
  messages:=text:: !messages;
  if !output_raises then raise thrown else output in
 let run argv ~stdin ~out:child_out =
  retained "command";
  check "generated command stdin identity" true (stdin==Cmd.no_input);
  check "generated command output identity" true (child_out==out);
  arguments:=argv:: !arguments;
  child in
 let ctx={Cmd.cwd="/";env=[];out;err=(fun _->Lwt.return_unit);stdin=Cmd.no_input;piped=true;run} in
 let state=create ctx false quit in
 let compile token words=
  let words=ref words in
  let next()=match !words with []->None|word::rest->words:=rest;Some word in
  let argument name=match next() with Some word->word|None->raise(R.Bad name) in
  match compile state argument next token with Ok op->op|Error message->failwith message in
 let make_entry node display={Findx.display;rel=display;node;lnode=node;depth=0;start=".";pruned=false} in
 let standalone ()=make_entry Vfs.root (String.make 16 'x') in
 let pruned=standalone () in
 check "production prune returns true" (`Return true) (observe(evaluate state P.Prune pruned));
 check "production prune mutates original entry" true pruned.pruned;
 (match Lwt.state(evaluate state P.Quit pruned)with
  |Lwt.Fail error->check "production quit exception identity" true (error==quit)
  |_->failwith "production quit was not rejected");
 ignore(evaluate state(P.Print "\n")pruned);
 check "nonempty flush passes through the provider promise" true (flush state==output);
 check "output buffer clears synchronously" true (flush state==Lwt.return_unit);
 ignore(evaluate state(P.Print "\n")pruned);
 let invoke()=
  let item=standalone () in
  Weak.set weak 0 (Some item);
  evaluate state (compile "-exec" ["echo";"{}";";"]) item in
 let result=Lwt.with_value key (Some "evaluate") invoke in
 check "direct command waits for buffered output" `Pending (observe result);
 check "direct command hasn't run during pending flush" [] !arguments;
 retained "waiting for output";
 Lwt.with_value key (Some "wake") (fun ()->Lwt.wakeup wake_output ());
 check "direct command waits for child" `Pending (observe result);
 retained "waiting for child";
 Lwt.wakeup wake_child 7;
 check "nonzero direct command result" (`Return false) (observe result);
 let batch=compile "-exec" ["batch";"{}";"+"] in
 ignore(evaluate state batch pruned);
 check "nonzero batch updates status" (`Return 1) (observe(finish state));
 ignore(evaluate state P.Ls pruned);
 ignore(evaluate state (P.Printf "%p %s %m") pruned);
 check "formatted flush returns provider promise" true (flush state==output);
 output_raises:=true;
 ignore(evaluate state(P.Print "\n")pruned);
 (match flush state with
  | exception actual->check "synchronous output exception identity" true (actual==thrown)
  | _->failwith "production flush changed a throw into a promise");
 check "throwing flush still clears output" true (flush state==Lwt.return_unit);
 ignore(evaluate state(P.Print "\n")pruned);
 (match invoke () with
  | exception actual->check "synchronous exec flush exception identity" true (actual==thrown)
  | _->failwith "direct exec changed a flush throw into a promise");
 let name="find-action-oracle" in
 let root=Vfs.entries Vfs.root in
 let node={Vfs.root with kind=Vfs.File {data=Vfs.Disk {off=0;size=0}}} in
 Hashtbl.add root name node;
 Fun.protect ~finally:(fun()->Hashtbl.remove root name) (fun()->
  (match lookup state name with
   |Some node->check "lookup node identity" true (node==Hashtbl.find root name)
   |None->failwith"production lookup lost node");
  let item=make_entry node name in
  check "production delete returns true" (`Return true) (observe(evaluate state P.Delete item));
  check "production delete removes original link" None (lookup state name));
 List.rev !phases,List.rev !messages,List.rev !arguments

let () =
 let frozen=production_trace A.create A.flush
  (fun state argument next token->A.compilation state ~argument ~next token) A.evaluate A.finish A.lookup in
 let module Generated=Find_action_native in
 let current=production_trace Generated.create Generated.flush Generated.compilation Generated.evaluate Generated.finish Generated.lookup in
 if frozen<>current then begin
  let trace name (phases,messages,arguments)=
   List.iter(fun (label,live,key)->
    Printf.eprintf "%s %s entry=%b key=%s\n" name label live (Option.value ~default:"unset" key))phases;
   Printf.eprintf "%s output=%S argv=%S\n" name (String.concat "" messages) (String.concat "|" (List.concat arguments)) in
  trace "frozen" frozen;
  trace "generated" current
 end;
 check "find action production liveness, phase and I/O trace" frozen current;
 Printf.printf "Find action production liveness, phase, mutation and alias checks passed\n"

let () =
 let thrown=R.Bad(String.make 13 'x') and argument=String.make 17 'a' in
 let probe get =
  let calls=ref [] in
  let next()=calls:="next":: !calls;None in
  let failure message=calls:=message:: !calls;thrown in
  (match get next failure with
   |exception error->check "argument error identity" true (error==thrown)
   |_->failwith "missing argument succeeded");
  List.rev !calls in
 let full get=probe(fun next failure->get next failure "-printf") in
 check "argument pop and failure order" (full A.argument) (full P.argument);
 check "primary token pop and failure order" (probe A.primary_token) (probe P.read_primary_token);
 check "argument return string identity" true (P.argument (fun()->Some argument) (fun _->raise Exit) "-printf"==argument);
 check "primary token return string identity" true (P.read_primary_token (fun()->Some argument) (fun _->raise Exit)==argument)

let () =
 let compile_trace compile =
  let observed=ref [] and weak=Weak.create 1 in
  let mark stage=
   Gc.full_major ();
   observed:=(stage,Weak.check weak 0):: !observed in
  let invoke ()=
   let token=Bytes.to_string(Bytes.of_string "-printf") in
   Weak.set weak 0 (Some token);
   compile (fun()->mark "set action") (fun()->mark "set depth")
    (fun _->mark "argument";"%p") (fun()->mark "next";None)
    (fun _->mark "add batch";ref []) token in
  let result=invoke () in
  mark "finished";
  result,List.rev !observed in
 let frozen=compile_trace(fun set_action set_depth argument next add_batch->
  A.compile_with ~set_action ~set_depth ~argument ~next ~add_batch) in
 let current=compile_trace P.compile_with in
 if frozen<>current then begin
  let report label (_,trace)=List.iter(fun(stage,live)->Printf.eprintf "%s %s token=%b\n" label stage live)trace in
  report "frozen" frozen;
  report "generated" current
 end;
 check "find compilation consumed token liveness" frozen current
