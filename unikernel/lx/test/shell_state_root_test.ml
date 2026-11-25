module F=Shell_state_root_frozen
module S=Shell_state_root_production
open Shell_io.Layout
let require name value=if not value then failwith name
module type Root=sig
 val channel:io->int->channel
 val read_fd:io->int->int->string Lwt.t
 val write_fd:io->int->string->unit Lwt.t
 val set_channel:io->int->channel->unit
 val closed_channel:channel
 val starts_with:string->string->bool
 val drop:int->string->string
 val is_name:string->bool
 val assign_parts:string->(string*bool*string)option
 val is_assign:string->bool
 val natural_index:int->int
 val io_get:io->string->string option
 val set_var:io->string->string->unit
 val unset_var:io->string->unit
 val make_local:io->string->unit
 val assign_builtin:io->string->string list->unit
 val assertion_errors:unit->exn list
 val clear_callbacks:unit->unit
end
let initialize before failure=
 if before then begin F.stages:=[];F.failure:=failure;
  try let module V=F.Build()in Ok(module V:Root),List.rev !F.stages
  with error->require "original exact preparation fault"(error==F.fault);Error(),List.rev !F.stages
 end else begin S.stages:=[];S.failure:=failure;
  try let module V=S.Build()in Ok(module V:Root),List.rev !S.stages
  with error->require "compiled exact preparation fault"(error==S.fault);Error(),List.rev !S.stages
 end
let owner()=Shell_io.make_io ~read:(fun _ _->Lwt.return "fallback") ~write:(fun _ _->Lwt.return_unit)
 ~cwd:"/" ~env:["A","first"] ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()
let outcome call=try Ok(call())with error->Error(Printexc.to_string error)
let ()=
 let sequence=["setter";"endpoints";"closed";"parts";"api";"reader";"two";"one";"one";"two"]in
 List.iter(fun failure->let a,old=initialize true failure and b,current=initialize false failure in
  require "preparation and fault phase parity"(old=current&&Result.is_ok a=Result.is_ok b);
  if failure=None then require "original preparation sequence"(old=sequence))
 (None::List.map Option.some sequence);
 let a,_=initialize true None and b,_=initialize false None in
 let module Old=(val Result.get_ok a:Root)in let module Current=(val Result.get_ok b:Root)in
 let aliases(module V:Root)=
  require "starts_with direct alias"(V.starts_with==Cmd.starts_with);
  require "drop direct alias"(V.drop==Cmd.drop);
  require "is_name direct alias"(V.is_name==Shell_words.is_name);
  require "is_assign direct alias"(V.is_assign==Shell_words.is_assign)in
 aliases(module Old);aliases(module Current);
 let a=Old.assertion_errors()and b=Current.assertion_errors()in
 require "original assertion locations"(List.map Printexc.to_string a=List.map Printexc.to_string b);
 List.iter2(fun line column->require "exact assertion diagnostic"(List.exists(function Assert_failure(file,l,c)->file="shell.ml"&&l=line&&c=column|_->false)b))[67;67][13;38];
 require "fresh assertion exceptions"(List.for_all2(!=)b(Current.assertion_errors()));
 let ids before(module V:Root)=
  ignore(V.natural_index 1);let first=if before then Option.get !F.invalid_seen else Option.get !S.invalid_seen in
  ignore(V.natural_index max_int);let second=if before then Option.get !F.invalid_seen else Option.get !S.invalid_seen in
  require "invalid callback negative behavior"(outcome first=Error "Invalid_argument(\"negative shell index\")");
  first==second in
 require "closed invalid callback creation identity"(ids true(module Old)=ids false(module Current));
 List.iter(fun value->require "index boundary parity"(outcome(fun()->Old.natural_index value)=outcome(fun()->Current.natural_index value)))
 [min_int;-100;-1;0;1;max_int];
 let left=owner()and right=owner()in
 let queries=["A";"missing";"?";"#";"@";"*";"$";"!";"-";"0";"1";"2";"99";"";"999999999999999999999999999999999999"]in
 let compare_get()=List.iter(fun key->require "parameter read parity"(outcome(fun()->Old.io_get left key)=outcome(fun()->Current.io_get right key)))queries in
 compare_get();
 left.state<-Shell_state.with_pos left.state["one";"two"];right.state<-Shell_state.with_pos right.state["one";"two"];
 left.state<-Shell_state.with_arg0 left.state "shell";right.state<-Shell_state.with_arg0 right.state "shell";
 compare_get();
 left.state<-Shell_state.with_nounset left.state true;right.state<-Shell_state.with_nounset right.state true;compare_get();
 let shared=String.make 1048576 'v'in
 let p=Old.set_var left "A"and q=Current.set_var right "A"in
 require "partial mutation has no effects"(Old.io_get left "A"=Some "first"&&Current.io_get right "A"=Some "first");
 p shared;q shared;
 require "state values borrowed"(Option.get(Old.io_get left "A")==shared&&Option.get(Current.io_get right "A")==shared);
 let before=right.state in S.failure:=Some "put";
 require "mutation exact synchronous fault"(try Current.set_var right "A" "bad";false with error->error==S.fault);
 require "failure leaves original state"(right.state==before);S.failure:=None;
 Old.unset_var left "A";Current.unset_var right "A";compare_get();
 left.state<-Shell_state.with_locals left.state[[]];right.state<-Shell_state.with_locals right.state[[]];
 Old.make_local left "A";Current.make_local right "A";
 Old.assign_builtin left "export"["A=assigned"];Current.assign_builtin right "export"["A=assigned"];compare_get();
 (* Every endpoint reads the current owner fields, preserving exact returned promises and faults. *)
 let pending,wake=Lwt.task()and canceled=ref 0 in Lwt.on_cancel pending(fun()->incr canceled);
 let immediate=Lwt.return shared and fault=Failure "read callback"in let rejected=Lwt.fail fault in
 List.iter(fun result->
  let read fd count=require "endpoint args"(fd=min_int&&count=max_int);result in
  let channel={input=(fun n->require "selected count"(n=max_int);result);output=(fun _->Lwt.return_unit)}in
  let x={left with read;channels=[]}and y={right with read;channels=[]}in
  require "fallback exact promise"(Old.read_fd x min_int max_int==result&&Current.read_fd y min_int max_int==result);
  Old.set_channel x min_int channel;Current.set_channel y min_int channel;
  require "installed channel alias"(Old.channel x min_int==channel&&Current.channel y min_int==channel);
  require "installed exact promise"(Old.read_fd x min_int max_int==result&&Current.read_fd y min_int max_int==result);
  let replacement={channel with input=(fun _->immediate)}in x.channels<-[min_int,replacement];y.channels<-[min_int,replacement];
  require "live channel table"(Old.read_fd x min_int max_int==immediate&&Current.read_fd y min_int max_int==immediate))
 [immediate;pending;rejected];
 Lwt.cancel pending;require "endpoint cancellation"(!canceled=1);ignore(Sys.opaque_identity wake);
 let text=String.make 31 'w'in let pending,wake=Lwt.task()in
 let calls=ref[]in let writer bytes=require "borrowed write input"(bytes==text);calls:="write" :: !calls;pending in
 let selected={input=(fun _->immediate);output=writer}in
 left.channels<-[7,selected];right.channels<-[7,selected];
 require "write exact promise"(Old.write_fd left 7 text==pending&&Current.write_fd right 7 text==pending);
 require "write entered once per call"(!calls=["write";"write"]);ignore(Sys.opaque_identity wake);
 require "closed output singleton"(Old.closed_channel.output text==Lwt.return_unit&&Current.closed_channel.output text==Lwt.return_unit);
 require "closed input parity"(Lwt.state(Old.closed_channel.input 9)=Lwt.state(Current.closed_channel.input 9));
 List.iter(fun value->require "assignment facade parity"(Old.assign_parts value=Current.assign_parts value))["A=value";"A+=value";"not-assignment";"9X=bad"];
 let measure run=Gc.full_major();let before=Gc.allocated_bytes()in for _=1 to 10000 do run()done;Gc.allocated_bytes()-.before in
 let compare name old current=let a=measure old and b=measure current in
  Printf.printf "%s allocation %.0f/%.0f B\n%!"name a b;require(name^" allocation parity")(a=b)in
 compare "natural_index"(fun()->ignore(Sys.opaque_identity(Old.natural_index 1)))(fun()->ignore(Sys.opaque_identity(Current.natural_index 1)));
 compare "io_get"(fun()->ignore(Sys.opaque_identity(Old.io_get left "A")))(fun()->ignore(Sys.opaque_identity(Current.io_get right "A")));
 compare "channel"(fun()->ignore(Sys.opaque_identity(Old.channel left 7)))(fun()->ignore(Sys.opaque_identity(Current.channel right 7)));
 (* The prepared root must not change callback context, fault timing, or owner lifetimes. *)
 let read_fault before(module V:Root)=
  let fault=Failure "endpoint synchronous"in
  let called=ref 0 in
  let read _ _=incr called;require "endpoint invocation context"((if before then Lwt.get F.context else Lwt.get S.context)=Some "caller");raise fault in
  let io={ (owner())with read;channels=[]}in
  let partial=V.read_fd io 29 in require "partial endpoint stays lazy"(!called=0);
  require "exact endpoint synchronous fault"(try
   ignore(if before then Lwt.with_value F.context(Some "caller")(fun()->partial 31)
    else Lwt.with_value S.context(Some "caller")(fun()->partial 31));false with error->error==fault);
  require "one callback invocation"(!called=1)in
 read_fault true(module Old);read_fault false(module Current);
 let lifetime(module V:Root)=
  let weak=Weak.create 1 and snapshots=ref[]in
  let collect()=Gc.full_major();Gc.full_major();Weak.check weak 0 in
  let observe()=snapshots:=collect() :: !snapshots in
  let[@inline never] prepare()=
   let io=owner()in Weak.set weak 0(Some io);
   let io={io with read=(fun _ _->observe();immediate)}in Weak.set weak 0(Some io);
   V.read_fd io 29 in
  let partial=ref(Some(prepare()))in
  require "partial endpoint retains owner"(collect());
  let[@inline never] enter()=let call=Option.get !partial in partial:=None;call 31 in
  let result=enter()in require "lifetime result identity"(result==immediate);
  let after=collect()in require "completed endpoint releases owner"(not after);
  List.rev !snapshots in
 require "callback owner Weak phases"(lifetime(module Old)=lifetime(module Current));
 let mutation_lifetime(module V:Root)=
  let weak=Weak.create 1 in
  let collect()=Gc.full_major();Gc.full_major();Weak.check weak 0 in
  let[@inline never] prepare()=let io=owner()in Weak.set weak 0(Some io);V.set_var io "A"in
  let partial=ref(Some(prepare()))in require "partial mutation retains owner"(collect());
  let[@inline never] finish()=let call=Option.get !partial in partial:=None;call "after"in
  finish();require "completed mutation releases owner"(not(collect()))in
 mutation_lifetime(module Old);mutation_lifetime(module Current);
 Old.clear_callbacks();Current.clear_callbacks();
 print_endline "PASS: original/compiled Shell state preparation, diagnostics, callbacks, live reads, mutation phases, borrowed aliases, promise/cancellation and allocation parity."
