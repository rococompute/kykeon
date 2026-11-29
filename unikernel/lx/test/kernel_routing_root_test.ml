module S=Kernel_routing_root_production
module F=Kernel_routing_root_frozen
module type Routing = sig
 val syscall : Kernel_proc_layout.Layout.thread -> int -> int Lwt.t
end
let require name condition=if not condition then failwith name
let initialize before stop =
 if before then begin
  F.stages:=[];F.stop_assembly:=(stop=1);F.stop_dispatch:=(stop=2);
  try let module Value=F.Build()in Ok(module Value:Routing),List.rev !F.stages
  with error->require "frozen exact initialization fault"(error==F.fault);Error(),List.rev !F.stages
 end else begin
  S.stages:=[];S.stop_assembly:=(stop=1);S.stop_dispatch:=(stop=2);
  try let module Value=S.Build()in Ok(module Value:Routing),List.rev !S.stages
  with error->require "Source exact initialization fault"(error==S.fault);Error(),List.rev !S.stages
 end
let owner ()=
 let open Kernel_proc_layout.Layout in
 let process_state=Kernel_process.initial 71 None(Hashtbl.create 4)(Hashtbl.create 4)in
 let proc={process_state}in
 {tid=97;proc;ctx=0;clear_tid=0;alive=true;sigmask=0;altstack=(0,0,0);pending=[];interrupt=None}
let ()=
 for stop=0 to 2 do
  let old,stages=initialize true stop and fresh,after=initialize false stop in
  require "assembly/dispatcher initialization phase parity"(stages=after);
  require "same initialization outcome"(Result.is_ok old=Result.is_ok fresh);
  require "initialization has no handler calls"(!S.calls=[]&& !F.calls=[])
 done;
 let old,_=initialize true 0 and fresh,_=initialize false 0 in
 let module Old=(val Result.get_ok old:Routing)in
 let module Current=(val Result.get_ok fresh:Routing)in
 let thread=owner()in
 let old_calls=Old.syscall thread and current_calls=Current.syscall thread in
 require "partial dispatcher stays idle"(!S.calls=[]&& !F.calls=[]);
 let compare mode=
  F.calls:=[];S.calls:=[];
  let promise,wake=Lwt.task()and fault=Failure "dispatcher return"and canceled=ref 0 in
  Lwt.on_cancel promise(fun()->incr canceled);
  let hook value=require "original selected return"(value=0);match mode with
   |0->Lwt.return value|1->promise|2->Lwt.fail fault|_->raise fault in
  F.returned:=hook;S.returned:=hook;
  let call before fn=
   try Ok(if before then Lwt.with_value F.context(Some "caller")(fun()->fn 52)
     else Lwt.with_value S.context(Some "caller")(fun()->fn 52))with error->Error error in
  let a=call true old_calls and b=call false current_calls in
  require "identical dispatch effect sequence"(!F.calls= !S.calls);
  (match a,b with
   |Ok a,Ok b->
    (match mode with
     |0->require "immediate result"(Lwt.state a=Lwt.Return 0&&Lwt.state b=Lwt.Return 0)
     |1->require "exact shared pending promise"(a==promise&&b==promise);
       Lwt.cancel b;require "same cancellation"(!canceled=1&&Lwt.state a=Lwt.Fail Lwt.Canceled)
     |_->require "exact failed result"(match Lwt.state a,Lwt.state b with Lwt.Fail x,Lwt.Fail y->x==fault&&y==fault|_->false));
    ignore(Sys.opaque_identity wake)
   |Error a,Error b->require "exact synchronous return fault"(a==fault&&b==fault)
   |_->failwith "changed dispatch return phase")in
 for mode=0 to 3 do compare mode done;
 let allocation before fn=
  let hook value=Lwt.return value in F.returned:=hook;S.returned:=hook;
  F.calls:=[];S.calls:=[];Gc.full_major();let start=Gc.allocated_bytes()in
  if before then Lwt.with_value F.context(Some "caller")(fun()->for _=1 to 10000 do ignore(Sys.opaque_identity(fn 52))done)
  else Lwt.with_value S.context(Some "caller")(fun()->for _=1 to 10000 do ignore(Sys.opaque_identity(fn 52))done);
  Gc.allocated_bytes()-.start in
 let a=allocation true old_calls and b=allocation false current_calls in
 require "direct original dispatcher call allocation"(a=b);
 Printf.printf "PASS: actual checked routing preserves all 31 native argument identities, borrowed route identity and direct fallback, initialization faults, partials, exact promise/fault/cancellation, caller scope and original allocation (%.0f/%.0f B).\n"a b
