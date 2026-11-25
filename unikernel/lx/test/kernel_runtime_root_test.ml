module F=Kernel_runtime_root_frozen
module S=Kernel_runtime_root_production
module type Root = sig
 val run : Kernel_proc_layout.Layout.thread -> unit Lwt.t
 val spawn_thread : Kernel_proc_layout.Layout.thread -> unit
 val page : Kernel_proc_layout.Layout.proc -> int -> unit
end
let require name value=if not value then failwith name
let initialize before failure=
 if before then begin F.stages:=[];F.failure:=failure;
  try let module Value=F.Build()in Ok(module Value:Root),List.rev !F.stages
  with error->require "original exact initialization fault"(error==F.fault);Error(),List.rev !F.stages
 end else begin S.stages:=[];S.failure:=failure;
  try let module Value=S.Build()in Ok(module Value:Root),List.rev !S.stages
  with error->require "Source exact initialization fault"(error==S.fault);Error(),List.rev !S.stages
 end
let make_owner()=
 let open Kernel_proc_layout.Layout in
 let process_state=Kernel_process.initial 71 None(Hashtbl.create 4)(Hashtbl.create 4)in
 let proc={process_state}in
 let thread={tid=97;proc;ctx=0;clear_tid=0;alive=false;sigmask=0;altstack=(0,0,0);pending=[];interrupt=None}in proc,thread
let ()=
 let sequence=["configuration";"console";"signal";"block";"result";"error";"effects";"run";"spawn"]in
 List.iter(fun failure->
  let old,stages=initialize true failure and fresh,after=initialize false failure in
  require "preparation/evaluation/fault phase parity"(stages=after&&Result.is_ok old=Result.is_ok fresh);
  if failure=None then require "original preparation sequence"(stages=sequence))
  (None::List.map Option.some sequence);
 let old,_=initialize true None and fresh,_=initialize false None in
 let module Old=(val Result.get_ok old:Root)in
 let module Current=(val Result.get_ok fresh:Root)in
 let owner,thread=make_owner()in
 let page_sample before=
  let weak=Weak.create 1 and seen=ref[]in
  let hook owner address=require "page address"(address=0x400000);ignore(Sys.opaque_identity owner);Gc.full_major();Gc.full_major();
   seen:=Weak.check weak 0 :: !seen;min_int in
  if before then F.page_hook:=hook else S.page_hook:=hook;
  let invoke()=let owner,_=make_owner()in Weak.set weak 0(Some owner);
   (if before then Old.page else Current.page) owner 0x400000 in
  invoke();Gc.full_major();Gc.full_major();List.rev !seen,Weak.check weak 0 in
 let original_page=page_sample true and source_page=page_sample false in
 require "page callback owner Weak phase"(original_page=source_page);
 require "page callback releases consumed owner"(not(snd source_page));
 let page_fault=Failure "page callback"in
 F.page_hook:=(fun _ _->raise page_fault);S.page_hook:=(fun _ _->raise page_fault);
 List.iter(fun page->require "exact page callback fault"(try page owner 0;false with error->error==page_fault))[Old.page;Current.page];
 let invoke mode=
  let promise,wake=Lwt.task()and canceled=ref 0 and fault=Failure "runner callback"in
  Lwt.on_cancel promise(fun()->incr canceled);
  let hook before actual=
   require "borrowed runner thread"(actual==thread);
   require "invocation Lwt context"((if before then Lwt.get F.context else Lwt.get S.context)=Some "caller");
   match mode with 0->Lwt.return_unit|1->promise|2->Lwt.fail fault|_->raise fault in
  F.run_hook:=Some(hook true);S.run_hook:=Some(hook false);
  let call before=
   try Ok(if before then Lwt.with_value F.context(Some "caller")(fun()->Old.run thread)
    else Lwt.with_value S.context(Some "caller")(fun()->Current.run thread))with error->Error error in
  let a=call true and b=call false in
  match a,b with
  |Ok a,Ok b->(match mode with
    |0->require "exact immediate promise"(a==Lwt.return_unit&&b==Lwt.return_unit)
    |1->require "exact pending promise"(a==promise&&b==promise);Lwt.cancel b;require "exact cancellation"(!canceled=1&&Lwt.state a=Lwt.Fail Lwt.Canceled)
    |_->require "exact rejected fault"(match Lwt.state a,Lwt.state b with Lwt.Fail x,Lwt.Fail y->x==fault&&y==fault|_->false));ignore(Sys.opaque_identity wake)
  |Error a,Error b->require "exact synchronous runner fault"(a==fault&&b==fault)
  |_->failwith "runner changed callback phase"in
 for mode=0 to 3 do invoke mode done;
 let spawn_fault=Failure "spawn callback"in
 F.spawn_hook:=Some(fun actual->require "original spawn thread"(actual==thread);raise spawn_fault);
 S.spawn_hook:=Some(fun actual->require "Source spawn thread"(actual==thread);raise spawn_fault);
 List.iter(fun spawn->require "exact spawn fault"(try spawn thread;false with error->error==spawn_fault))[Old.spawn_thread;Current.spawn_thread];
 let allocation before run=
  F.run_hook:=Some(fun _->Lwt.return_unit);S.run_hook:=Some(fun _->Lwt.return_unit);
  Gc.full_major();let start=Gc.allocated_bytes()in
  if before then Lwt.with_value F.context(Some "caller")(fun()->for _=1 to 10000 do ignore(Sys.opaque_identity(run thread))done)
  else Lwt.with_value S.context(Some "caller")(fun()->for _=1 to 10000 do ignore(Sys.opaque_identity(run thread))done);
  Gc.allocated_bytes()-.start in
 let a=allocation true Old.run and b=allocation false Current.run in
 require "no extra public runner call allocation"(a=b);
 F.run_hook:=None;S.run_hook:=None;F.spawn_hook:=None;S.spawn_hook:=None;
 require "real checked runtime on dead thread"(Lwt.state(Old.run thread)=Lwt.Return()&&Lwt.state(Current.run thread)=Lwt.Return());
 Old.spawn_thread thread;Current.spawn_thread thread;
 Printf.printf "PASS: actual runtime-root input/object/function identities, right-to-left callback preparation and exact faults, page owner Weak phase, direct runner promises/context/cancellation, real checked runtime and original allocation (%.0f/%.0f B).\n"a b
