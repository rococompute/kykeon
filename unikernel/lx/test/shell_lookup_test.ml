open Lwt.Infix
module P=Shell_lookup
module A=Shell_lookup_adapter
module O=Ocaml_shell_lookup_reference
open O
let checked=ref 0 and comparisons=ref 0
let ensure text condition=incr checked;if not condition then failwith text
let error=function Harness_failure _ as e->raise e|e->Printexc.to_string e
let phase p=match Lwt.state p with Lwt.Return n->`Return n|Lwt.Fail e->`Fail(error e)|Lwt.Sleep->`Pending
let effects io output={A.byte=(fun text->O.String.get text 0);filter=O.List.filter;functions=(fun()->O.functions io);has_function=O.List.mem_assoc;
 builtin=O.builtin;lookup=O.lookup io;output;
 stdout=(fun (out:Shell.out)text->out.o text);stderr=(fun (out:Shell.out)text->out.e text)}
let source_effects (raw : ('f, 'o) A.effects) : ('f, 'o) P.effects = {
 P.byte=raw.byte;filter=raw.filter;functions=raw.functions;has_function=raw.has_function;
 builtin=raw.builtin;lookup=raw.lookup;output=raw.output;stdout=raw.stdout;stderr=raw.stderr
}
let generated_type raw args = P.type_command (source_effects raw) args
let generated_which raw command args = P.which_command (source_effects raw) command args
let initial={State.state_funcs=["function",1;"same",2;"function_builtin",3];paths=["path","/bin/path";"same","/bin/same";"echo","/bin/echo";"function","/bin/function"]}
let capture ?fault_at ?(injected=Fault 77) ?(frozen=false) original which command args mode cancel mutation=
 O.events:=[];O.ordinal:=0;O.fault:=None;O.injected:=injected;O.hook:=(fun _->());
 let args=Stdlib.List.map(fun value->Bytes.to_string(Bytes.of_string value))args in
 let command=Bytes.to_string(Bytes.of_string command)in
 let io={state=initial}and once=ref false and raw=ref[]and queue=Queue.create()in
 O.hook:=(fun event->if not !once then match mutation,event with
 |1,"functions"->once:=true;io.state<-{io.state with State.state_funcs=["echo",9;"later",8]}
 |2,"has_function"->once:=true;io.state<-{io.state with State.state_funcs=[]}
 |3,"builtin"->once:=true;io.state<-{io.state with State.state_funcs=["path",7]}
 |4,"lookup"->once:=true;io.state<-{io.state with State.paths=["missing","/found/now"]}
 |5,"byte"->once:=true;Stdlib.List.iter(fun text->if String.length text>0 then Bytes.set(Bytes.unsafe_of_string text)0 'x')args
 |6,"stdout"|6,"stderr"->once:=true;io.state<-{State.state_funcs=["missing",9];paths=[]}
 |7,"stdout"|7,"stderr"->once:=true;if String.length command=7 then Bytes.blit_string"changed"0(Bytes.unsafe_of_string command)0 7
 |8,"stdout"|8,"stderr"->once:=true;Stdlib.List.iter(fun text->if String.length text>=2 then Bytes.blit_string"-t"0(Bytes.unsafe_of_string text)0 2)args
 |_ ->());
 let write is_error text=
  O.emit(if is_error then "stderr"else"stdout")[text];
  match mode with
  |1->Lwt.fail(Fault 701)|2->raise(Fault 702)
  |3|4|5->let promise,wake=Lwt.task()in raw:=promise::!raw;
   if mode<>5 then Queue.add(fun()->if Lwt.is_sleeping promise then if mode=3 then Lwt.wakeup wake()else Lwt.wakeup_exn wake(Fault 703))queue;promise
  |_->Lwt.return_unit in
 let out={Shell.o=write false;e=write true}in O.fault:=fault_at;
 let start()=
  if original then if which then O.which_command io command args out(O.lookup io)else O.type_command io args out(O.lookup io)
  else if frozen then if which then A.which_command(effects io out)command args else A.type_command(effects io out)args
  else if which then generated_which(effects io out)command args else generated_type(effects io out)args in
 let observed=Lwt.with_value O.scope(Some"caller")(fun()->try `Promise(start())with Harness_failure _ as e->raise e|e->`Throw(error e))in
 let state()=match observed with `Throw e->`Throw e|`Promise p->phase p in
 let states=ref[state()]and before=List.rev !(O.events)in
 (match observed with `Promise p when cancel->Lwt.cancel p|_->());
 while not(Queue.is_empty queue)do let wake=Queue.take queue in Lwt.with_value O.scope(Some"resolver")wake;states:=state()::!states done;
 states:=state()::!states;
 let raw_states=Stdlib.List.map(fun p->match Lwt.state p with Lwt.Return()->"return"|Lwt.Fail e->error e|Lwt.Sleep->"pending")!raw in
 O.fault:=None;O.hook:=(fun _->());Stdlib.List.rev !states,before,List.rev !(O.events),io.state,args,command,raw_states
let compare_case ?fault_at ?injected which command args mode cancel mutation=
 let old=capture ?fault_at ?injected true which command args mode cancel mutation in
 let frozen=capture ?fault_at ?injected ~frozen:true false which command args mode cancel mutation in
 if old<>frozen then failwith"exact frozen lookup adapter differs from independent original";
 let fresh=capture ?fault_at ?injected false which command args mode cancel mutation in
 incr checked;incr comparisons;if old<>fresh then begin
  let show(states,_,events,_,_,_,_)=Format.asprintf"%s\n%s"(Marshal.to_string states[]|>String.escaped)(String.concat"\n"(Stdlib.List.map(fun(n,t,s)->n^":"^String.concat"|"t^"@"^Option.value s~default:"none")events))in
  failwith(Printf.sprintf"lookup mismatch#%d which=%b command=%S args=%s mode%d mut%d fault%s\nOLD%s\nNEW%s" !checked which command(String.concat"|"args)mode mutation(Option.fold~none:"none"~some:string_of_int fault_at)(show old)(show fresh))end;old
let ()=
 let tokens=["";"-t";"-p";"-P";"-V";"--";"-x";"function";"same";"echo";"path";"missing";"\255"]in
 let cases=ref[[]]in Stdlib.List.iter(fun a->cases:=[a]::!cases;Stdlib.List.iter(fun b->cases:=[a;b]::!cases;Stdlib.List.iter(fun c->cases:=[a;b;c]::!cases)tokens)tokens)tokens;
 Stdlib.List.iter(fun which->Stdlib.List.iter(fun command->Stdlib.List.iter(fun args->ignore(compare_case which command args 0 false 0))!cases)["which";"command"])[false;true];
 let rng=Random.State.make[|0x51554552;1729|]in
 for _=1 to 10000 do
  let args=Stdlib.List.init(Random.State.int rng 10)(fun _->Stdlib.List.nth tokens(Random.State.int rng(Stdlib.List.length tokens)))in
  let mode=Random.State.int rng 6 in ignore(compare_case(Random.State.bool rng)(if Random.State.bool rng then "which"else"command")args mode (mode=5||Random.State.bool rng)(Random.State.int rng 9))
 done;
 Stdlib.List.iter(fun(which,command,args)->for mutation=0 to 8 do Stdlib.List.iter(fun mode->
  let _,_,events,_,_,_,_=compare_case which command args mode(mode=5)mutation in
  Stdlib.List.iteri(fun i _->ignore(compare_case~fault_at:i which command args mode(mode=5)mutation);ignore(compare_case~fault_at:i~injected:(Vfs.Err 5)which command args mode(mode=5)mutation))events
 )[0;3;5]done)[false,"type",["function";"echo";"path";"missing"];false,"type",["-p";"same";"echo";"missing"];false,"type",["-t";"missing";"path"];true,"command",["same";"echo";"path";"missing"];true,"which",["same";"missing"];true,"command",["-V";"missing";"path"]];
 Printf.printf"PASS: %d type/which flags/live-state/precedence/output/fault/scope/promise differential observations\n%!" !comparisons
let names events=Stdlib.List.map(fun(name,_,_)->name)events
let ()=
 let _,_,events,_,_,_,_=compare_case false "type"["-p";"function"]0 false 0 in
 ensure"type path mode skipped function or builtin test"(names events=["filter";"byte";"byte";"functions";"has_function";"builtin";"lookup";"stdout"]);
 let _,_,events,_,_,_,_=compare_case true "command"["same"]0 false 0 in
 ensure"command failed to shortcircuit builtin after known function"(not(Stdlib.List.mem"builtin"(names events))&&not(Stdlib.List.mem"lookup"(names events)));
 let _,_,events,_,_,_,_=compare_case true "which"["same"]0 false 0 in
 ensure"ordinary which queried functions or builtins"(not(Stdlib.List.mem"functions"(names events))&&not(Stdlib.List.mem"builtin"(names events)));
 let states,_,_,_,_,_,_=compare_case false"type"["function"]5 false 0 in
 ensure"intentional pending output was not labeled"(Stdlib.List.for_all((=)`Pending)states);
 let states,_,_,_,_,_,_=compare_case false"type"["function"]5 true 0 in
 ensure"pending output cancellation did not propagate"(Stdlib.List.hd states=`Pending && Stdlib.List.exists(function `Fail _->true|_->false)states);
 let _,_,events,_,_,_,_=compare_case false"type"["missing";"function"]3 false 0 in
 ensure"delayed file continuation escaped caller scope"(Stdlib.List.for_all(fun(_,_,scope)->scope=Some"caller")events);
 let escaped=try ignore(capture~fault_at:0~injected:(Harness_failure"guard")false false"type"["function"]0 false 0);false with Harness_failure"guard"->true in
 ensure"harness failure became a compared native error"escaped;
 Printf.printf"PASS: type/which explicit lookup order, pending/completed/cancel and driver/scope contracts (%d total)\n%!" !checked

let prepare_actual ()=
 Hashtbl.reset(Vfs.entries Vfs.root);ignore(Vfs.mkdir_p"/bin");
 Stdlib.List.iter(fun name->Vfs.install("/bin/"^name)(Vfs.new_file"data"))["echo";"path";"function"]
let actual_io ()=
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["PATH","/bin:/usr/bin:"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
 io.Shell.state<-Shell_state.with_funcs io.state["function",Shell_parser.Simple[];"echo",Shell_parser.Simple[]];io
let actual_run original command args io out=
 if original then if command="type"then O.actual_type io args out(O.actual_lookup io)else O.actual_which io command args out(O.actual_lookup io)
 else Shell.command io(command::args)~stdin:Cmd.no_input out
let ()=
 let fixtures=["type",["echo";"path";"missing"];"type",["-p";"echo";"function"];"type",["-t";"-p";"echo"];"type",["-t";"missing";"path"];"which",["echo";"path";"missing"];"command",["-v";"echo";"function";"path"];"command",["-V";"echo";"missing"]]in
 Stdlib.List.iter(fun(command,args)->
  let run original=prepare_actual();let io=actual_io()in let output=ref[]in
   let write is_error text=output:=(is_error,text)::!output;io.Shell.state<-Shell_state.with_funcs io.state[];Lwt.return_unit in
   let result=actual_run original command args io{Shell.o=write false;e=write true}in phase result,List.rev !output in
  ensure"actual production type/which live state/output mismatch"(run true=run false)
 )fixtures;
 Printf.printf"PASS: actual Shell.command type/which/command branches match raw original live-state/output (%d total)\n%!" !checked
let[@inline never] actual_resources original command args error_output=
 prepare_actual();let io=actual_io()in let raw,wake=Lwt.task()in
 let stdout_marker=Bytes.make(1024*1024)'o'and stderr_marker=Bytes.make(1024*1024)'e'in
 let wo=Weak.create 1 and we=Weak.create 1 and record=Weak.create 1 in
 Weak.set wo 0(Some stdout_marker);Weak.set we 0(Some stderr_marker);
 let out={Shell.o=(fun _->if Bytes.length(Sys.opaque_identity stdout_marker)<>1024*1024 then raise(Harness_failure"stdout-marker");if error_output then Lwt.return_unit else raw);
  e=(fun _->if Bytes.length(Sys.opaque_identity stderr_marker)<>1024*1024 then raise(Harness_failure"stderr-marker");if error_output then raw else Lwt.return_unit)}in
 Weak.set record 0(Some out);
 let promise=Lwt.with_value O.scope(Some"raw-caller")(fun()->actual_run original command args io out)in
 record,wo,we,promise,raw,wake
let ()=
 Stdlib.List.iter(fun(command,args,error_output)->Stdlib.List.iter(fun cancel->
  let observe original=
   let record,stdout,stderr,promise,raw,wake=actual_resources original command args error_output in
   ensure"raw output probe did not reach pending output"(Lwt.is_sleeping promise);
   Gc.full_major();Gc.full_major();let before=Weak.check record 0,Weak.check stdout 0,Weak.check stderr 0 in
   if cancel then Lwt.cancel promise else Lwt.with_value O.scope(Some"raw-resolver")(fun()->Lwt.wakeup wake());
   let final=phase promise in Gc.full_major();Gc.full_major();
   let after=Weak.check record 0,Weak.check stdout 0,Weak.check stderr 0 in ignore(Sys.opaque_identity raw);before,after,final in
  let old=observe true and fresh=observe false in
  ensure"actual raw output record or peer callbacks lifetime changed"(old=fresh);
  let before,after,_=old in ensure"raw output record lifetime witness lost"(before=(true,true,true)&&after=(false,false,false))
 )[false;true])[
  "type",["function";"path"],false;"type",["function"],false;"type",["missing";"function"],true;
  "which",["path";"echo"],false;"which",["path"],false;"command",["-V";"function";"path"],false];
 Printf.printf"PASS: raw-original/public actual output record +both peer callbacks retained through pending folds and released after settle/cancel (%d total)\n%!" !checked
let ()=
 let run original which=
  O.fault:=None;O.hook:=(fun _->());O.events:=[];
  let command=Bytes.unsafe_to_string(Bytes.of_string"command")and operand=Bytes.unsafe_to_string(Bytes.of_string"function")and flag=Bytes.unsafe_to_string(Bytes.of_string"-p")in
  let io={state={initial with State.paths=["function","/before";"xunction","/after"]}}in
  let output=ref[]and once=ref false and gate,wake=Lwt.task()in
  let write is_error text=output:=(is_error,text)::!output;
   if not !once then begin once:=true;Bytes.set(Bytes.unsafe_of_string operand)0 'x';Bytes.blit_string"changed"0(Bytes.unsafe_of_string command)0 7;Bytes.blit_string"-t"0(Bytes.unsafe_of_string flag)0 2;gate end else Lwt.return_unit in
  let out={Shell.o=write false;e=write true}in
  let args=if which then[operand;operand]else[flag;operand;operand]in
  let promise=if original then if which then O.which_command io command args out(O.lookup io)else O.type_command io args out(O.lookup io)
   else if which then generated_which(effects io out)command args else generated_type(effects io out)args in
  let before=phase promise in Lwt.wakeup wake();phase promise,before,List.rev !output,List.rev !(O.events)in
 Stdlib.List.iter(fun which->ensure"unsafe shared command/operand/flag aliases changed"(run true which=run false which))[false;true];
 let _,_,events,_,_,_,_=capture true false"type"["function";"function"]3 false 0 in
 let rec second_function ordinal seen=function []->raise(Harness_failure"no delayed function query")|(name,_,_)::rest->if name="functions"&&seen then ordinal else second_function(ordinal+1)(seen||name="functions")rest in
 let delayed=second_function 0 false events in
 let escaped=try ignore(capture~fault_at:delayed~injected:(Harness_failure"delayed-guard")false false"type"["function";"function"]3 false 0);false with Harness_failure"delayed-guard"->true in
 ensure"delayed harness failure became a native failed promise"escaped;
 Printf.printf"PASS: unsafe shared aliases and delayed failed-driver escape matched (%d total)\n%!" !checked
let[@inline never] consumed_function_body original=
 prepare_actual();let io=actual_io()in
 let bytes=Bytes.make(1024*1024)'f'in let weak=Weak.create 1 in Weak.set weak 0(Some bytes);
 io.Shell.state<-Shell_state.with_funcs io.state["function",Shell_parser.Simple[Shell_parser.W(Bytes.unsafe_to_string bytes)]];
 let raw,wake=Lwt.task()in
 let out={Shell.o=(fun _->io.Shell.state<-Shell_state.with_funcs io.state[];raw);e=(fun _->raw)}in
 let promise=actual_run original"type"["function"]io out in weak,promise,raw,wake
let ()=
 Stdlib.List.iter(fun original->let weak,promise,raw,wake=consumed_function_body original in
  Gc.full_major();Gc.full_major();ensure"membership retained consumed previous function-table body"(not(Weak.check weak 0)&&Lwt.is_sleeping promise);
  Lwt.wakeup wake();ensure"function-table pruning changed result"(phase promise=`Return 0);ignore(Sys.opaque_identity raw)
 )[true;false];
 let module L=Stdlib.List in
 let flags=L.init 1000000(fun _->"--ignored")in
 let out={Shell.o=(fun _->raise(Harness_failure"unexpected flags output"));e=(fun _->raise(Harness_failure"unexpected flags diagnostic"))}in
 let io={state={State.state_funcs=[];paths=[]}}in
 ensure"million-option raw type result changed"(phase(O.type_command io flags out(O.lookup io))=`Return 0);
 O.events:=[];ensure"million-option Source type result changed"(phase(generated_type(effects io out)flags)=`Return 0);O.events:=[];
 let actual=actual_io()and written=ref 0 in
 let output={Shell.o=(fun _->incr written;Lwt.return_unit);e=(fun _->raise(Harness_failure"unexpected long-file diagnostic"))}in
 let files=L.init 100001(fun _->"file")in
 let run original=written:=0;
  let promise=if original then O.actual_type actual files output(fun _->Some"/file")
   else P.type_command{P.byte=(fun text->text.[0]);filter=L.filter;functions=(fun()->actual.Shell.state.Shell_state.state_funcs);has_function=L.mem_assoc;
    builtin=(fun name->L.mem name Shell.shell_builtins);lookup=(fun _->Some"/file");output;stdout=(fun (out:Shell.out)text->out.o text);stderr=(fun (out:Shell.out)text->out.e text)}files in
  ensure"100001-file query lost tail safety/output"(phase promise=`Return 0&& !written=100001)in
 run true;run false;
 Printf.printf"PASS: consumed table-body Weak pruning,1M options,100001 file folds passed (%d total)\n%!" !checked
let ()=Printf.printf"PASS: shell lookup %d differential observations +%d explicit/actual/resource/stress contracts =%d total checks; pending remains explicitly labeled\n%!" !comparisons(!checked - !comparisons)!checked
let ()=
 let sample original operand=
  prepare_actual();let io=actual_io()and texts=ref[]in
  let out={Shell.o=(fun text->texts:=text::!texts;Lwt.return_unit);e=(fun _->raise(Harness_failure"unexpected terse diagnostic"))}in
  let result=actual_run original"type"["-t";operand]io out in
  ensure"terse reply probe did not complete"(phase result=`Return 0);
  match !texts with [text]->text|_->raise(Harness_failure"missing terse reply")in
 Stdlib.List.iter(fun(operand,expected)->Stdlib.List.iter(fun original->
  let first=sample original operand and second=sample original operand in
  ensure(Printf.sprintf"terse reply lost canonical identity original=%b operand=%s"original operand)(first==second && first=expected);
  let saved=first.[0]in let changed=if saved='X' then 'Y' else 'X' in
  Bytes.set(Bytes.unsafe_of_string first)0 changed;
  let third=sample original operand in let mutation_visible=third==first && third.[0]=changed in
  Bytes.set(Bytes.unsafe_of_string first)0 saved;
  ensure"terse canonical reply mutation did not persist"mutation_visible
 )[true;false])["function","function\n";"pwd","builtin\n";"path","file\n"];
 Printf.printf"PASS: actual/raw terse type function/builtin/file reply canonical identities and unsafe mutations (%d total)\n%!" !checked
let ()=
 let sample original command args status error_output=
  prepare_actual();let io=actual_io()and texts=ref[]in
  let write is_error text=if is_error<>error_output then raise(Harness_failure"unexpected dynamic output channel");texts:=text::!texts;Lwt.return_unit in
  let result=actual_run original command args io{Shell.o=write false;e=write true}in
  ensure"dynamic reply probe did not complete"(phase result=`Return status);
  match !texts with [text]->text|_->raise(Harness_failure"missing dynamic reply")in
 Stdlib.List.iter(fun(command,args,status,error_output)->Stdlib.List.iter(fun original->
  let first=sample original command args status error_output and second=sample original command args status error_output in
  ensure"dynamic lookup reply became a cached whole literal"(first<>"" && first=second && first!=second);
  let expected=Bytes.to_string(Bytes.of_string first)and saved=first.[0]in
  Bytes.set(Bytes.unsafe_of_string first)0(if saved='X' then 'Y' else 'X');
  let third=sample original command args status error_output in
  let fresh=third=expected && third!=first in Bytes.set(Bytes.unsafe_of_string first)0 saved;
  ensure"dynamic lookup reply retained a previous output mutation"fresh
 )[true;false])[
  "type",["function"],0,false;"type",["pwd"],0,false;"type",["path"],0,false;"type",["-p";"path"],0,false;
  "type",["missing"],1,true;"which",["path"],0,false;"command",["-v";"function"],0,false;"command",["-V";"function"],0,false];
 Printf.printf"PASS: static terse labels stay canonical while name/path/which/diagnostic replies stay fresh (%d differential +%d contracts =%d total)\n%!" !comparisons(!checked - !comparisons)!checked

let ()=
 let marker=Failure(Bytes.to_string(Bytes.of_string "lookup provider exception")) in
 let text=Bytes.to_string(Bytes.of_string "borrowed lookup output") in
 let owner=ref 0 in
 let unused _=raise(Harness_failure"unexpected terminal operation") in
 let run engine is_error mode =
  let seen=ref [] in
  let pending,wake=Lwt.task() in
  let response=if mode=1 then Lwt.fail marker else pending in
  let emit error actual value=
   ensure"lookup borrows raw output record and text"(actual==owner && value==text && error=is_error);
   seen:=Lwt.get O.scope::!seen;
   if mode=0 then raise marker else response in
  let native={A.byte=unused;filter=unused;functions=unused;has_function=unused;
   builtin=unused;lookup=unused;output=owner;stdout=emit false;stderr=emit true}in
  let observed=try `Result(Lwt.with_value O.scope(Some"direct-caller")
   (fun()->engine native(P.Output(is_error,text,23))))with exn when exn==marker->`Exact_throw in
  let inspect=function
   | `Exact_throw->`Thrown,false
   | `Result result->
     let phase=match Lwt.state result with
      |Lwt.Return status->`Return status|Lwt.Sleep->`Pending
      |Lwt.Fail exn when exn==marker->`Exact_failure
      |Lwt.Fail exn->raise exn in
     phase,Obj.repr result==Obj.repr response in
  let before=inspect observed in
  if mode>=2 then Lwt.with_value O.scope(Some"direct-resolver")(fun()->
   if mode=2 then Lwt.wakeup wake()else Lwt.wakeup_exn wake marker);
  before,inspect observed,!seen in
 Stdlib.List.iter(fun error_output->for mode=0 to 3 do
  let old=run A.execute error_output mode in
  let current=run (fun effects action->P.execute(source_effects effects)action) error_output mode in
  ensure"lookup raw output synchronous/mapped identity phase changed"(old=current)
 done)[false;true];
 Printf.printf"PASS: direct lookup output record/string, exact boxed exceptions and promise phases (%d total)\n%!" !checked
