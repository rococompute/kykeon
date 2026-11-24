open Lwt.Infix
module P=Shell_launch
module A=Shell_launch_adapter
let checked_run (ops : (_,_) A.effects) =
 Shell_launch.run {
  strings=Shell_launch_native.strings;wrapper=ops.wrapper;stdin=ops.stdin;read=ops.read;
  subshell=ops.subshell;script_exit=ops.script_exit;empty_input=ops.empty_input;merged_output=ops.merged_output;
  run_script=ops.run_script;arg0=ops.arg0;positions=ops.positions;clear_functions=ops.clear_functions;
  clear_locals=ops.clear_locals;condition=ops.condition;put_trap=ops.put_trap;get_trap=ops.get_trap;
  set_flag=ops.flag;set_status=ops.status;environment=ops.environment;put_environment=ops.put_environment;
  make_buffer=ops.buffer;read_descriptor=ops.read_descriptor;index=ops.index;slice=ops.slice;
  append_text=ops.append;contents=ops.contents;report=ops.report
 }
module O=Ocaml_shell_launch_reference
module St=Shell_state
let ()=if Array.length Sys.argv=3 && Sys.argv.(1)="--heap-options"then begin
 let size=int_of_string Sys.argv.(2)in let text="-"^String.make(size-1)'q'in
 Gc.full_major();let before=Gc.allocated_bytes()in let live=(Gc.stat()).Gc.live_words in
 let state,remaining=P.parse_options Shell_launch_native.strings[text]in
 if remaining<>[] || state.P.command_string || state.P.no_execute || state.P.option_flags<>[]then failwith"large option scan changed";
 let allocated=Gc.allocated_bytes()-.before in if allocated>1048576. then failwith"option scan allocated per byte";Gc.full_major();
 Printf.printf"launch option probe: bytes=%d allocated=%.0f retained_words=%d\n%!"size allocated((Gc.stat()).Gc.live_words-live);exit 0
end
let ()=if Array.length Sys.argv=3 && Sys.argv.(1)="--heap-grok"then begin
 let size=int_of_string Sys.argv.(2)in let bytes=Bytes.make size 'x'in Bytes.set bytes(size-1)'\000';
 let text=Bytes.unsafe_to_string bytes and buffer=Buffer.create 16 in
 Gc.full_major();let before=Gc.allocated_bytes()in
 (match P.slurp_step String.index_opt String.sub buffer text with
 |P.Slurp_append(buffer,chunk,P.Slurp_done)->Buffer.add_string buffer chunk
 |_->failwith"large NUL source policy changed");
 let result=Buffer.contents buffer in if String.length result<>size-1 then failwith"large NUL source result changed";
 let allocated=Gc.allocated_bytes()-.before in if allocated>float_of_int(4*size+4194304)then failwith"Grok slurp allocated per byte";
 Printf.printf"launch Grok probe: bytes=%d allocated=%.0f\n%!"size allocated;exit 0
end
let ()=if Array.length Sys.argv=2 && Sys.argv.(1)="--identity-environment"then begin
 let first=("first","value")and marker=("GROK_AGENT","old")and last=("last","value")in
 let suffix=[last]in let values=first::marker::suffix in
 (match P.remove_binding"GROK_AGENT"values[]with retained::tail when retained==first && tail==suffix->()|_->failwith"bytecode environment alias mismatch");
 (match P.remove_binding"missing"values[]with a::b::c::[]when a==first && b==marker && c==last->()|_->failwith"bytecode missing-key environment alias mismatch");
 Printf.printf"shell launch: bytecode retained environment pairs and suffix passed\n%!";exit 0
end
exception Exit of int
exception Return of int
exception Break of int
exception Continue of int
let context=Lwt.new_key()
type scope={source:int;output:int;errors:int}
type world={mutable state:int St.shell_state;mutable channels:int list;mutable piped:bool;
 mutable chunks:string list;events:string list ref;pending:(unit->unit)Queue.t;buffers:(int*Buffer.t)list ref}
let make ~mode ~target ~fault ~kind ~mutation ~result ~chunks ()=
 let remaining=ref fault and events=ref[]and pending=Queue.create()and buffers=ref[]and serial=ref 0 in
 let state={ (St.initial "/original"["A","before";"GROK_AGENT","old";"GROK_AGENT","shadow"])with
  St.state_arg0="caller";state_pos=["pos";"original"];state_funcs=["f",7];state_locals=[["A",Some"local"]];state_cond=5;
  state_errexit=true;state_nounset=true;state_xtrace=true;state_pipefail=true;state_exit_trap=Some"parent-trap";state_status=23;state_subst_status=29}in
 let world={state;channels=[1;2];piped=true;chunks;events;pending;buffers}in
 let failure()=match kind mod 5 with 0->Failure"launch primitive fault"|1->Invalid_argument"launch primitive fault"|2->Exit 37|3->Return 41|_->Break 2 in
 let log event=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!events;
  match !remaining with None->()|Some 0->raise(failure())|Some n->remaining:=Some(n-1)in
 let async name event action=
  log(name^":"^event);
  match if name=target then mode else 0 with
  |0->Lwt.return(action())
  |1->let p,w=Lwt.wait()in Queue.add(fun()->try Lwt.wakeup w(action())with error->Lwt.wakeup_exn w error)pending;p
  |2->Lwt.fail(Failure"launch IO rejected")|3->raise(Failure"launch IO threw")
  |4->let p,w=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn w(Failure"launch IO rejected"))pending;p
  |_->Lwt.fail Lwt.Canceled
 in
 let script_exit body=log"script-exit";Lwt.catch body(fun error->log("caught:"^Printexc.to_string error);match error with Exit rc|Return rc->Lwt.return rc|Break _|Continue _->Lwt.return 0|_->Lwt.fail error)in
 let update event change=log event;world.state<-change world.state;if kind>=5 then log(event^":written")in
 let scope value=Printf.sprintf"%d/%d/%d"value.source value.output value.errors in
 let effects={A.strings=A.native_strings;wrapper=Shell.grok_wrapper;
  stdin=(fun input->async"stdin"(scope input)(fun()->if mutation=2 then world.state<-St.with_pos world.state["read-mutated"];"stdin-source"));
  read=(fun path->async"read"path(fun()->if mutation=2 then world.state<-St.with_pos world.state["read-mutated"];if path="missing"then Error"missing file"else Ok"file-source"));
  subshell=(fun body->log"subshell-save";let saved=world.state and channels=world.channels and piped=world.piped in
   Lwt.finalize(fun()->script_exit body)(fun()->log"subshell-restore";world.state<-St.restore_scope saved world.state;world.channels<-channels;world.piped<-piped;if kind>=5 then log"subshell-restored";Lwt.return_unit));
  script_exit;
  empty_input=(fun input->log("empty-input:"^scope input);{input with source=0});
  merged_output=(fun input->log("merged-output:"^scope input);{input with errors=input.output});
  run_script=(fun text input->async"script"(text^":"^scope input)(fun()->
   world.channels<-[9];world.piped<-false;world.state<-St.with_status world.state 13;world.state<-St.with_subst_status world.state 17;
   if mutation=1 || text="trap-source"then world.state<-St.with_exit_trap world.state(Some"trap-body");
   match result with 0->7|1->raise(Exit 11)|2->raise(Return 19)|3->raise(Break 3)|4->raise(Continue 3)|5->failwith"script body failure"|_->raise Lwt.Canceled));
  arg0=(fun value->update("arg0:"^value)(fun state->St.with_arg0 state value));
  positions=(fun values->update("positions:"^String.concat"|"values)(fun state->St.with_pos state values));
  clear_functions=(fun()->update"clear-functions"(fun state->St.with_funcs state[]));
  clear_locals=(fun()->update"clear-locals"(fun state->St.with_locals state[]));
  condition=(fun value->update("condition:"^string_of_int value)(fun state->St.with_cond state value));
  put_trap=(fun value->update("put-trap:"^Option.value~default:"none"value)(fun state->St.with_exit_trap state value));
  get_trap=(fun()->log"get-trap";let value=world.state.St.state_exit_trap in if mutation=4 then world.state<-St.with_exit_trap world.state(Some"mutated-trap");value);
  flag=(fun which value->let name,set=match which with P.Flag_errexit->"errexit",St.with_errexit|P.Flag_nounset->"nounset",St.with_nounset|P.Flag_xtrace->"xtrace",St.with_xtrace|P.Flag_pipefail->"pipefail",St.with_pipefail in
   update(Printf.sprintf"flag:%s:%b"name value)(fun state->let state=set state value in if mutation=3 then St.with_exit_trap state(Some"flag-trap")else state));
  status=(fun value->update("status:"^string_of_int value)(fun state->St.with_status state value));
  environment=(fun()->log"environment";world.state.St.state_env);
  put_environment=(fun values->update("put-environment:"^String.concat"|"(List.map(fun(k,v)->k^"="^v)values))(fun state->St.with_env state values));
  buffer=(fun()->log"buffer";incr serial;let buffer=Buffer.create 16 in buffers:=(!serial,buffer)::!buffers;buffer);
  read_descriptor=(fun fd count->async"descriptor"(Printf.sprintf"%d:%d"fd count)(fun()->
   if mutation=5 then world.state<-St.with_env world.state(("GROK_AGENT","read-mutated")::world.state.St.state_env);
   match world.chunks with []->""|text::rest->world.chunks<-rest;text));
  index=(fun text c->log("index:"^text^":"^string_of_int(Char.code c));String.index_opt text c);
  slice=(fun text start count->log(Printf.sprintf"slice:%d:%d"start count);String.sub text start count);
  append=(fun buffer text->log("append:"^text);Buffer.add_string buffer text;if kind>=5 then log"appended");
  contents=(fun buffer->log"contents";Buffer.contents buffer);
  report=(fun input text->async"report"(scope input^":"^text)(fun()->()));
 }in world,effects
let snapshot world result=
 let state=match result with`Thrown error->"Throw:"^Printexc.to_string error|`Promise p->match Lwt.state p with Lwt.Return rc->"Return:"^string_of_int rc|Lwt.Fail error->"Fail:"^Printexc.to_string error|Lwt.Sleep->"Sleep"in
 state,world.state,world.channels,world.piped,world.chunks,List.rev !(world.events),List.map(fun(id,buffer)->id,Buffer.contents buffer)!(world.buffers),Queue.length world.pending
let observe world start=
 let result=try`Promise(Lwt.with_value context(Some 777)start)with error->`Thrown error in
 let states=ref[snapshot world result]in
 while not(Queue.is_empty world.pending)do let resolve=Queue.take world.pending in
  (try Lwt.with_value context(Some 999)resolve with error->world.events:=("resolver:"^Printexc.to_string error)::!(world.events));states:=snapshot world result::!states done;
 List.rev !states
let checked=ref 0
let check ?(mode=0)?(target="script")?fault?(kind=0)?(mutation=0)?(result=0)?(chunks=["one";"two\000ignored";"unread"])args=
 incr checked;
 let old,oe=make~mode~target~fault~kind~mutation~result~chunks()and fresh,ne=make~mode~target~fault~kind~mutation~result~chunks()in
 let entry={source=1;output=2;errors=3}in
 let expected=observe old(fun()->O.run oe "bash"args entry)and actual=observe fresh(fun()->checked_run ne "bash"args entry)in
 if expected<>actual then failwith(Printf.sprintf"launch mismatch #%d mode=%d target=%s fault=%s kind=%d mutation=%d result=%d args=%s old=%s new=%s"!checked mode target(match fault with None->"none"|Some n->string_of_int n)kind mutation result(String.concat"|"args)(Marshal.to_string expected[]|>String.escaped)(Marshal.to_string actual[]|>String.escaped))
let ()=
 let fixtures=[[];["-c"];["-c";"command"];["-c";"command";"arg0";"arg1";"arg2"];["-lc";"command"];
  ["-c";"-l";"command"];["-xc";"command"];["-n";"-c";"command"];["-n"];["-n";"script";"arg"];
  ["-o";"pipefail";"+e";"-uxc";"trap-source"];["-o";"errexit";"+o";"errexit";"-c";"command"];
  ["-O";"extglob";"-c";"command"];["-o"];["+o"];["-O"];["+O"];["--"];["--";"-c";"command"];
  ["--login";"--noprofile";"-c";"command"];["+c";"script"];["--c";"script"];["-";"arg"];["+";"arg"];
  ["script";"one";"two"];["missing"];["-n";"missing"];
  ["-c";Shell.grok_wrapper];["-nxc";Shell.grok_wrapper;"ignored"];["-c";Shell.grok_wrapper^"suffix"]]in
 List.iter(fun args->List.iter(fun result->List.iter(fun mutation->check~result~mutation args)[0;1;2;3;4;5])[0;1;2;3;4;5;6])fixtures;
 List.iter(fun args->List.iter(fun target->List.iter(fun mode->check~mode~target~mutation:1 args)[0;1;2;3;4;5])["script";"stdin";"read";"descriptor";"report"])fixtures;
 List.iter(fun args->List.iter(fun kind->for fault=0 to 55 do List.iter(fun mode->check~mode~target:"script"~kind~fault~mutation:1 args)[0;1]done)[0;1;2;3;4;5;6;7;8;9])fixtures;
 List.iter(fun chunks->List.iter(fun mode->check~chunks~mode~target:"descriptor"["-c";Shell.grok_wrapper])[0;1;2;3;4])[[""];["\000after"];["one";"";"ignored"];["one\000";"ignored"];["\000\000"];[]];
 for byte=0 to 255 do let c=String.make 1(Char.chr byte)in List.iter(fun sign->check[sign^c;"-c";"command"])["-";"+"]done;
 let random=Random.State.make[|532;993|]in
 let atoms=["-";"+";"--";"-c";"-n";"+c";"+n";"-o";"+o";"-O";"+O";"-euxc";"+eunx";"--login";"";"script";"command";"pipefail";"trap-source";"errexit";Shell.grok_wrapper]in
 for _=1 to 8000 do
  let args=List.init(Random.State.int random 12)(fun _->List.nth atoms(Random.State.int random(List.length atoms)))in
  check~mode:(Random.State.int random 2)~target:(List.nth["script";"stdin";"read";"descriptor"](Random.State.int random 4))~mutation:(Random.State.int random 6)~result:(Random.State.int random 7)args
 done;
 check["-"^String.make 1000000 'q';"-c";"command"];
 check(List.init 10000(fun _->"-x")@["-c";"command"]);
 Printf.printf"shell launch: %d values/full states/effects/async phases/restoration comparisons passed\n%!"!checked

let ()=
 List.iter(fun size->
  let pid=Unix.create_process Sys.executable_name[|Sys.executable_name;"--heap-options";string_of_int size|]Unix.stdin Unix.stdout Unix.stderr in
  let rec wait()=try snd(Unix.waitpid[]pid)with Unix.Unix_error(Unix.EINTR,_,_)->wait()in
  match wait()with Unix.WEXITED 0->()|_->failwith"large option probe failed"
 )[16777216;67108864]

let ()=
 List.iter(fun args->List.iter(fun target->List.iter(fun mode->List.iter(fun kind->for fault=0 to 55 do
  check~mode~target~kind~fault~mutation:3 args
 done)[0;1;5])[1;4])["script";"stdin";"read";"descriptor";"report"])
 [ [];["script"];["-c";"trap-source"];["-nxc";Shell.grok_wrapper];["-c"];["missing"] ];
 Printf.printf"shell launch total: %d comparisons including delayed source/descriptor/trap faults passed\n%!"!checked

let ()=
 List.iter(fun args->
  let expected=match args with "-c"::_::_::positions->positions|_::positions->positions|_->assert false in
  List.iter(fun engine->
   let world,effects=make~mode:0~target:"none"~fault:None~kind:0~mutation:0~result:0~chunks:[]()in
   let positions=effects.A.positions in
   let effects={effects with A.positions=(fun values->if values!=expected then failwith"positional argument suffix was copied";positions values)}in
   ignore(observe world(fun()->engine effects"bash"args{source=1;output=2;errors=3}))
  )[O.run;A.run;checked_run]
 )[ ["-c";"command";"arg0";"first";"second"];["script";"first";"second"] ];
 Printf.printf"shell launch: positional suffix identity retained\n%!"

let ()=
 let io_for ~input ~descriptor=
  let output=Buffer.create 32 and errors=Buffer.create 32 and ordinary=ref input and special=ref descriptor in
  let reads=ref[]in
  let read fd _=reads:=fd::!reads;let source=if fd=5 then special else ordinary in let text= !source in source:="";Lwt.return text in
  let io=Shell.make_io~read~write:(fun fd text->Buffer.add_string(if fd=2 then errors else output)text;Lwt.return_unit)
   ~cwd:"/"~env:["A","outer"]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  io,output,errors,reads in
 Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 8);
 let io,output,errors,_=io_for~input:""~descriptor:""in
 io.Shell.state<-St.with_pos io.Shell.state["parent"];
 let rc=Lwt_main.run(Shell.run io["bash";"-e";"+e";"-c";"false; printf '%s:%s' \"$0\" \"$1\"";"child";"one"])in
 if rc<>0 || Buffer.contents output<>"child:one" || Buffer.contents errors<>"" || io.Shell.state.St.state_pos<>["parent"]then failwith"production launch flags/argv/restore changed";
 let io,output,errors,_=io_for~input:""~descriptor:""in
 let rc=Lwt_main.run(Shell.run io["sh";"-c";"trap 'printf \"trap:%s\" \"$?\"' EXIT; printf body; exit 7"])in
 if rc<>7 || Buffer.contents output<>"bodytrap:7" || Buffer.contents errors<>""then failwith"production exit trap status/order changed";
 let io,output,errors,reads=io_for~input:"IFS= read value; printf 'value:%s' \"$value\""~descriptor:""in
 let rc=Lwt_main.run(Shell.run io["sh"])in
 if rc<>0 || Buffer.contents output<>"value:" || Buffer.contents errors<>"" || List.length !reads<>2 then failwith"production stdin script reused its consumed input";
 let io,output,errors,reads=io_for~input:"unused"~descriptor:"printf '%s' \"$GROK_AGENT\"; printf err >&2\000ignored"in
 let rc=Lwt_main.run(Shell.run io["bash";"-nxc";Shell.grok_wrapper;"ignored"])in
 if rc<>0 || Buffer.contents output<>"1err" || Buffer.contents errors<>"" || !reads<>[5] || List.assoc_opt"GROK_AGENT"io.Shell.state.St.state_env<>Some"1"then failwith"production Grok bypass/env/merged stderr changed";
 Printf.printf"shell launch: production options, positional scope, exit trap, stdin identity and Grok bypass passed\n%!"

let ()=
 List.iter(fun target->
  let run engine=
   let world,effects=make~mode:0~target:"none"~fault:None~kind:0~mutation:1~result:0~chunks:[]()in
   let pending,_=Lwt.task()in
   let calls=ref 0 and original=effects.A.run_script in
   let effects=match target with
   |"body"->{effects with A.run_script=(fun _ _->pending>|=fun()->0)}
   |"trap"->{effects with A.run_script=(fun source scope->incr calls;if !calls=1 then original source scope else pending>|=fun()->0)}
   |"stdin"->{effects with A.stdin=(fun _->pending>|=fun()->"")}
   |"file"->{effects with A.read=(fun _->pending>|=fun()->Ok"")}
   |"descriptor"->{effects with A.read_descriptor=(fun _ _->pending>|=fun()->"")}
   |_->assert false in
   let args=match target with "stdin"->[]|"file"->["script"]|"descriptor"->["-c";Shell.grok_wrapper]|_->["-c";"trap-source"]in
   let result=engine effects"bash"args{source=1;output=2;errors=3}in
   let before=snapshot world(`Promise result)in Lwt.cancel result;before,snapshot world(`Promise result)
  in if run O.run<>run checked_run then failwith"pending launch cancellation cleanup differed"
 )["body";"trap";"stdin";"file";"descriptor"];
 Printf.printf"shell launch: pending body/trap/stdin/file/descriptor cancellation matched\n%!"

let ()=
 List.iter(fun size->
  let pid=Unix.create_process Sys.executable_name[|Sys.executable_name;"--heap-grok";string_of_int size|]Unix.stdin Unix.stdout Unix.stderr in
  let rec wait()=try snd(Unix.waitpid[]pid)with Unix.Unix_error(Unix.EINTR,_,_)->wait()in
  match wait()with Unix.WEXITED 0->()|_->failwith"large Grok probe failed"
 )[16777216;67108864]

let ()=
 List.iter(fun index->
  let run engine=
   let world,effects=make~mode:0~target:"none"~fault:None~kind:0~mutation:0~result:0~chunks:["abc"]()in
   let effects={effects with A.index=(fun _ _->Some index)}in
   observe world(fun()->engine effects"bash"["-c";Shell.grok_wrapper]{source=1;output=2;errors=3})
  in if run O.run<>run checked_run then failwith"strict native NUL substring errors differed"
 )[min_int;-1;0;3;4;max_int];
 Printf.printf"shell launch: strict substring native faults matched\n%!"

let ()=
 let first=("first","kept")and second=("second","kept")and marker=("GROK_AGENT","old")and tail=("tail","kept")in
 List.iter(fun environment->
  let expected=List.remove_assoc"GROK_AGENT"environment and actual=P.remove_binding"GROK_AGENT"environment[]in
  List.iter2(fun old fresh->if old!=fresh then failwith"remove_binding copied retained environment pair")expected actual;
  let rec removed_prefix length=function []->None|(name,_)::remaining->if name="GROK_AGENT"then Some(length,remaining)else removed_prefix(length+1)remaining in
  let rec drop count values=if count=0 then values else match values with _::remaining->drop(count-1)remaining|[]->assert false in
  let check_suffix values=match removed_prefix 0 environment with None->()|Some(prefix,suffix)->if drop prefix values!=suffix then failwith"retained environment suffix identity changed"in
  check_suffix actual;
  List.iter(fun engine->
   let world,effects=make~mode:0~target:"none"~fault:None~kind:0~mutation:0~result:0~chunks:["\000"]()in
   world.state<-St.with_env world.state environment;
   let put=effects.A.put_environment in
   let effects={effects with A.put_environment=(fun values->
    (match values with _::remaining->List.iter2(fun old fresh->if old!=fresh then failwith"Grok copied retained environment pair")expected remaining;check_suffix remaining|_->assert false);
    put values)}in
   ignore(observe world(fun()->engine effects"bash"["-c";Shell.grok_wrapper]{source=1;output=2;errors=3}))
  )[O.run;A.run;checked_run]
 )[ [first;marker;second;tail];[first;second;tail];[marker;first;second;tail];[first;second;marker;tail] ];
 let suffix=[second;tail]in let original=first::marker::suffix in
 (match P.remove_binding"GROK_AGENT"original[]with preserved::remaining when preserved==first && remaining==suffix->()|_->failwith"remove_binding prefix pair/suffix identity changed");
 Printf.printf"shell launch: retained environment pair and suffix identities matched native removal and Grok path\n%!"
