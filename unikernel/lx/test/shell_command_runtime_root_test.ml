module F=Shell_command_runtime_root_frozen
module S=Shell_command_runtime_root_production
let require name value=if not value then failwith name
let initialize before failure=
 let events,fail=if before then F.stages,F.failure else S.stages,S.failure in
 events:=[];fail:=failure;
 let result=try(if before then let module V=F.Build()in ignore V.consumable else let module V=S.Build()in ignore V.consumable);true
 with error->if error!=(if before then F.fault else S.fault)then raise error;false in
 fail:=None;result,List.rev !events
let ()=
 let expected=["empty";"prompt";"external";"scope";"top";"names";"clocks";"sleep";"line-literals";"line-text";"tools";"routes"]in
 let a=initialize true None and b=initialize false None in
 Printf.printf "Original initialization %s\nSource initialization %s\n%!"(String.concat ","(snd a))(String.concat ","(snd b));
 require "original initialization sensitivity"(snd a=expected);require "full construction order"(a=b);
 List.iter(fun failure->require "full initialization fault prefix and identity"(initialize true(Some failure)=initialize false(Some failure)))expected
module O=F.Build()
module N=S.Build()
let matrix values=List.map(fun a->List.map((==)a)values)values
let ()=
 let module O2=F.Build()in let module N2=S.Build()in
 require "closed zero/formatter/head/tail/lookup callback sharing"(matrix(O.callback_ids()@O2.callback_ids())=matrix(N.callback_ids()@N2.callback_ids()));
 require "fresh consumable reference"(O.consumable!=O2.consumable&&N.consumable!=N2.consumable);
 require "empty consumable initial state"(!(O.consumable)=[]&& !(N.consumable)=[]);
 require "exact original literals"(O.literal_texts()=N.literal_texts());
 require "literal occurrence sharing"(matrix(O.literal_texts())=matrix(N.literal_texts()));
 require "float bits"(List.map Int64.bits_of_float(O.float_values())=List.map Int64.bits_of_float(N.float_values()));
 require "float occurrence sharing"(matrix(O.float_values()@O2.float_values())=matrix(N.float_values()@N2.float_values()));
 require "zero callback literal identity"(O.zero()==O.zero()&&N.zero()==N.zero());
 List.iter(fun n->List.iter(fun text->require "closed line formatter behavior"(O.format n text=N.format n text)) ["";"text";"a\000b"])[min_int;-1;0;17;max_int];
 print_endline "PASS: complete runtime initialization/fault stages, direct returned aliases, closed callbacks, string/float pools and formatting."
module type Root=sig
 val consumable:((unit->string Lwt.t)*string option ref)list ref
 val runtime_input_empty:unit Lwt.t->string Lwt.t
 val script_exit:(unit->int Lwt.t)->int Lwt.t
 val subshell:Shell.io->(unit->int Lwt.t)->int Lwt.t
 val lex:string->Shell.tok list
 val fixed_tools:(unit->int Lwt.t)->Shell_command.builtin_kind->(unit->Cmd.ctx)->string list->int Lwt.t
 val unset_builtin:Shell.io->string list->int Lwt.t
 val trap_builtin:Shell.io->string list->int Lwt.t
 val shift_builtin:Shell.io->string list->int Lwt.t
 val format:int->string->string
 val literal_texts:unit->string list
end
let ()=ignore(module O:Root);ignore(module N:Root)
let shape tokens=List.map(function
 |Shell_parser.W text->`Word text|Shell_parser.Op text->`Op text|Shell_parser.Redir text->`Redirect text|Shell_parser.Heredoc slot->`Here !slot)tokens
let ()=
 F.slots:=[];S.slots:=[];
 List.iter(fun text->require "complete public lexer behavior"(shape(O.lex text)=shape(N.lex text)))
  ["";"echo a b";"cat <<EOF\nbody\nEOF\n";"cat <<A <<B\none\nA\ntwo\nB\n";"printf '%s' x"];
 require "per-call lexer slot callback sharing"(matrix(List.map Obj.repr !F.slots)=matrix(List.map Obj.repr !S.slots));
 let sample callbacks=List.map(fun make->let a=make()and b=make()in require "fresh refs borrow one site literal"(a!=b&& !a== !b);!a)callbacks in
 let a=sample !F.slots and b=sample !S.slots in
 require "slot/default and runtime/clock/line literal sharing"(matrix(a@O.literal_texts())=matrix(b@N.literal_texts()));
 let input()=Lwt.return "input"in let cache=ref(Some "cached")in
 let borrowed=[input,cache]in O.consumable:=borrowed;require "consumable data borrowed"(!(O.consumable)==borrowed);
 require "independent consumable ownership"(!(N.consumable)=[]);O.consumable:=[];
 let check(module V:Root)=let gate,wake=Lwt.task()in let promise=V.runtime_input_empty gate in
  require "empty mapper remains pending"(Lwt.is_sleeping promise);
  Lwt.wakeup wake();let value=Lwt_main.run promise in
  require "empty result borrows original literal"(value==List.hd(V.literal_texts()));
  let gate,_=Lwt.task()in let promise=V.runtime_input_empty gate in Lwt.cancel promise;
  require "empty mapper direct cancellation"(match Lwt.state gate with Lwt.Fail Lwt.Canceled->true|_->false)in
 check(module O);check(module N);
 print_endline "PASS: actual lexer/slot callbacks, fresh cache ownership, complete-unit literal pools and prompt mapper identity/cancellation."
let owner()=Shell.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)
 ~cwd:"/"~env:["A","outer"]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()
let ()=
 let check(module V:Root)=
  let io=owner()in
  let ready=Lwt.return 17 and fault=Failure "root scope"in
  let success=V.script_exit(fun()->ready)in
  let failed=V.script_exit(fun()->Lwt.fail fault)in
  let control=V.script_exit(fun()->Lwt.fail(Shell.Exit_shell 23))in
  let scoped=V.subshell io(fun()->Shell.set_var io "A" "inner";Lwt.return 29)in
  let args=Shell.State.set_arguments io.state["first";"second"]in io.state<-args;
  let shifted=Lwt_main.run(V.shift_builtin io["1"])in
  ignore(Lwt_main.run(V.unset_builtin io["A"]));
  success==ready,(match Lwt.state failed with Lwt.Fail error->error==fault|_->false),Lwt_main.run control,Lwt_main.run scoped,
  shifted,Shell.State.read_environment io.state in
 require "real script exit/subshell/state builtin callbacks"(check(module O)=check(module N));
 let run(module V:Root)kind=
  let output=Buffer.create 32 in
  let ctx=Cmd.{cwd="/";env=[];out=(fun text->Buffer.add_string output text;Lwt.return_unit);err=(fun _->Lwt.return_unit);
   stdin=(fun()->Lwt.return "one\ntwo\nthree\n");piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
  let result=Lwt_main.run(V.fixed_tools(fun()->failwith "unexpected tool fallback")kind(fun()->ctx)["-n";"1"])in result,Buffer.contents output in
 let head=run(module O)Shell_command.Builtin_head and tail=run(module O)Shell_command.Builtin_tail in
 require "bound head versus tail flags select different results"(head=(0,"one\n")&&tail=(0,"three\n"));
 require "actual head/tail bindings"(head=run(module N)Shell_command.Builtin_head&&tail=run(module N)Shell_command.Builtin_tail);
 print_endline "PASS: actual state/scope operations and closed head/tail tool bindings select original behavior."
let ()=
 let measure call=Gc.full_major();let before=Gc.allocated_bytes()in for _=1 to 1000 do ignore(Sys.opaque_identity(call()))done;Gc.allocated_bytes()-.before in
 let compare name old current=let a=measure old and b=measure current in
  Printf.printf "%s allocation %.0f/%.0f B\n%!"name a b;require(name^" exact allocation")(a=b)in
 compare "lexer"(fun()->O.lex "echo plain")(fun()->N.lex "echo plain");
 compare "heredoc lexer"(fun()->O.lex "cat <<EOF\nbody\nEOF\n")(fun()->N.lex "cat <<EOF\nbody\nEOF\n");
 compare "line formatter"(fun()->O.format 17 "line")(fun()->N.format 17 "line");
 compare "empty mapper"(fun()->O.runtime_input_empty Lwt.return_unit)(fun()->N.runtime_input_empty Lwt.return_unit);
 print_endline "PASS: actual command runtime boundaries preserve original native/bytecode per-call allocations."
