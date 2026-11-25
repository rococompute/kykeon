module F=Kernel_program_root_frozen
module S=Kernel_program_root_production
open Kernel_proc_layout.Layout
let require name value=if not value then failwith name
module type Root=sig
 val spawn_program:proc->cwd:string->env:(string*string)list->string list->stdin:(unit->string Lwt.t)option->out:(string->unit Lwt.t)->err:(string->unit Lwt.t)->int option Lwt.t
 val run_program:cwd:string->env:string list->string list->(int*string*string)Lwt.t
 val run_builtin:proc->string->string list->string list->unit
end
let make_owner()=
 let process_state=Kernel_process.initial 71 None(Hashtbl.create 4)(Hashtbl.create 4)in {process_state}
let initialize before failure=
 if before then begin F.stages:=[];F.failure:=failure;
  try let module V=F.Build()in Ok(module V:Root),List.rev !F.stages
  with error->require "original exact initialization fault"(error==F.fault);Error(),List.rev !F.stages
 end else begin S.stages:=[];S.failure:=failure;
  try let module V=S.Build()in Ok(module V:Root),List.rev !S.stages
  with error->require "Source exact initialization fault"(error==S.fault);Error(),List.rev !S.stages
 end
let ()=
 let sequence=["providers";"log-builtin";"shell";"log-program";"effects";"run-native";"launch"]in
 List.iter(fun failure->let a,stages=initialize true failure and b,after=initialize false failure in
  require "preparation/fault phase parity"(stages=after&&Result.is_ok a=Result.is_ok b);
  if failure=None then require "original initialization sequence"(stages=sequence))
  (None::List.map Option.some sequence);
 let a,_=initialize true None and b,_=initialize false None in
 let module Old=(val Result.get_ok a:Root)in
 let module Current=(val Result.get_ok b:Root)in
 let owner=make_owner()in
 let cwd=String.make 5 'c' and env=[String.make 7 'k',String.make 8 'v']and argv=[String.make 9 'a']in
 let stdin=Some(fun()->Lwt.return "input")and out=fun _->Lwt.return_unit and err=fun _->Lwt.return_unit in
 let observe p c e a i o r=require "spawn argument identities"(p==owner&&c==cwd&&e==env&&a==argv&&i==stdin&&o==out&&r==err)in
 F.spawn_observe:=observe;S.spawn_observe:=observe;
 F.perform_hook:=Some(fun()->Lwt.return None);S.perform_hook:=Some(fun()->Lwt.return None);
 F.stages:=[];S.stages:=[];
 let pa=Old.spawn_program owner ~cwd and pb=Current.spawn_program owner ~cwd in
 require "partial spawn is lazy"(!F.stages=[]&& !S.stages=[]);
 let pa=pa ~env argv ~stdin and pb=pb ~env argv ~stdin in
 require "remaining partial spawn is lazy"(!F.stages=[]&& !S.stages=[]);
 ignore(pa ~err ~out);ignore(pb ~err ~out);
 require "construct precedes perform"(List.rev !F.stages=["construct";"perform"]&& !F.stages= !S.stages);
 let faults=["construct";"perform"]in
 List.iter(fun stage->
  F.failure:=Some stage;S.failure:=Some stage;
  let call before=try ignore((if before then Old.spawn_program else Current.spawn_program)owner ~cwd ~env argv ~stdin ~out ~err);false
   with error->error==(if before then F.fault else S.fault)in
  require "exact spawn boundary failures"(call true&&call false))faults;
 F.failure:=None;S.failure:=None;
 let invoke_spawn mode=
  let promise,wake=Lwt.task()and canceled=ref 0 and fault=Failure "spawn promise"in
  Lwt.on_cancel promise(fun()->incr canceled);
  let immediate=Lwt.return(Some min_int)and rejected=Lwt.fail fault in
  let hook before ()=
   require "spawn invocation Lwt context"((if before then Lwt.get F.context else Lwt.get S.context)=Some "caller");
   match mode with 0->immediate|1->promise|2->rejected|_->raise fault in
  F.perform_hook:=Some(hook true);S.perform_hook:=Some(hook false);
  let call before=try Ok(if before then Lwt.with_value F.context(Some "caller")(fun()->Old.spawn_program owner ~cwd ~env argv ~stdin ~out ~err)
   else Lwt.with_value S.context(Some "caller")(fun()->Current.spawn_program owner ~cwd ~env argv ~stdin ~out ~err))with e->Error e in
  (match call true,call false with
   |Ok a,Ok b->let expected=match mode with 0->immediate|1->promise|_->rejected in
    require "exact spawn promise"(a==expected&&b==expected);
    if mode=1 then (Lwt.cancel b;require "spawn cancellation"(!canceled=1&&Lwt.state a=Lwt.Fail Lwt.Canceled))
   |Error a,Error b->require "exact synchronous spawn failure"(a==fault&&b==fault)
   |_->failwith "spawn promise phase");ignore(Sys.opaque_identity wake)in
 for mode=0 to 3 do invoke_spawn mode done;
 F.spawn_observe:=(fun _ _ _ _ _ _ _->());S.spawn_observe:=(fun _ _ _ _ _ _ _->());
 let sample before=
  let weak=Weak.create 1 and seen=ref[]in
  let observe()=Gc.full_major();Gc.full_major();seen:=Weak.check weak 0 :: !seen in
  if before then (F.construct_hook:=observe;F.perform_hook:=Some(fun()->observe();Lwt.return None))
  else (S.construct_hook:=observe;S.perform_hook:=Some(fun()->observe();Lwt.return None));
  let invoke()=let p=make_owner()in Weak.set weak 0(Some p);
   ignore((if before then Old.spawn_program else Current.spawn_program)p ~cwd ~env argv ~stdin ~out ~err)in
  invoke();Gc.full_major();Gc.full_major();List.rev !seen,Weak.check weak 0 in
 let original=sample true and current=sample false in
 require "spawn owner Weak phases"(original=current);
 require "spawn releases consumed owner"(not(snd current));
 F.construct_hook:=(fun()->());S.construct_hook:=(fun()->());
 let cwd=String.make 6 'r' and env=[String.make 8 'e']and argv=[String.make 10 'p']in
 let run_observe c e a empty=require "run argument identities"(c==cwd&&e==env&&a==argv);
  require "empty input thunk"(Lwt.state(empty())=Lwt.Return "")in
 F.run_observe:=run_observe;S.run_observe:=run_observe;
 let invoke_run mode=
  let pending,wake=Lwt.task()and canceled=ref 0 and fault=Failure "run promise"in
  Lwt.on_cancel pending(fun()->incr canceled);
  let immediate=Lwt.return(max_int,String.make 11 'o',String.make 12 'e')and rejected=Lwt.fail fault in
  let hook before _=require "run invocation Lwt context"((if before then Lwt.get F.context else Lwt.get S.context)=Some "caller");
   match mode with 0->immediate|1->pending|2->rejected|_->raise fault in
  F.run_hook:=Some(hook true);S.run_hook:=Some(hook false);
  let call before=try Ok(if before then Lwt.with_value F.context(Some "caller")(fun()->Old.run_program ~cwd ~env argv)
   else Lwt.with_value S.context(Some "caller")(fun()->Current.run_program ~cwd ~env argv))with e->Error e in
  (match call true,call false with
   |Ok a,Ok b->let expected=match mode with 0->immediate|1->pending|_->rejected in
    require "exact run promise"(a==expected&&b==expected);
    if mode=1 then (Lwt.cancel b;require "run cancellation"(!canceled=1&&Lwt.state a=Lwt.Fail Lwt.Canceled))
   |Error a,Error b->require "exact synchronous run failure"(a==fault&&b==fault)
   |_->failwith "run promise phase");ignore(Sys.opaque_identity wake)in
 for mode=0 to 3 do invoke_run mode done;
 let name=String.make 9 'b'in
 let observe p ctx n a e=require "builtin argument identities and context"(p==owner&&ctx=0&&n==name&&a==argv&&e==env)in
 F.builtin_observe:=observe;S.builtin_observe:=observe;
 let fault=Failure "builtin callback"in
 let hook before()=require "builtin invocation Lwt context"((if before then Lwt.get F.context else Lwt.get S.context)=Some "caller");raise fault in
 F.builtin_hook:=Some(hook true);S.builtin_hook:=Some(hook false);
 let call before=try
   if before then Lwt.with_value F.context(Some "caller")(fun()->Old.run_builtin owner name argv env)
   else Lwt.with_value S.context(Some "caller")(fun()->Current.run_builtin owner name argv env);false
  with error->error==fault in
 require "exact builtin synchronous failure"(call true&&call false);
 let builtin_sample before=
  let weak=Weak.create 1 and seen=ref[]in
  let hook()=Gc.full_major();Gc.full_major();seen:=Weak.check weak 0 :: !seen in
  if before then (F.builtin_observe:=(fun _ _ _ _ _->());F.builtin_hook:=Some hook)
  else (S.builtin_observe:=(fun _ _ _ _ _->());S.builtin_hook:=Some hook);
  let invoke()=let p=make_owner()in Weak.set weak 0(Some p);
   (if before then Old.run_builtin else Current.run_builtin)p name argv env in
  invoke();Gc.full_major();Gc.full_major();List.rev !seen,Weak.check weak 0 in
 let a=builtin_sample true and b=builtin_sample false in
 require "builtin owner Weak phases"(a=b);
 require "builtin releases consumed owner"(not(snd b));
 F.spawn_observe:=(fun _ _ _ _ _ _ _->());S.spawn_observe:=(fun _ _ _ _ _ _ _->());
 F.run_observe:=(fun _ _ _ _->());S.run_observe:=(fun _ _ _ _->());
 F.builtin_observe:=(fun _ _ _ _ _->());S.builtin_observe:=(fun _ _ _ _ _->());
 let immediate=Lwt.return None and run_immediate=Lwt.return(0,"","")in
 F.perform_hook:=Some(fun()->immediate);S.perform_hook:=Some(fun()->immediate);
 F.run_hook:=Some(fun _->run_immediate);S.run_hook:=Some(fun _->run_immediate);
 F.builtin_hook:=Some(fun()->());S.builtin_hook:=Some(fun()->());
 let allocation call=Gc.full_major();let start=Gc.allocated_bytes()in
  for _=1 to 10000 do call()done;Gc.allocated_bytes()-.start in
 let compare name a b=let before=allocation a and after=allocation b in
  Printf.printf "%s allocation: %.0f/%.0f B\n"name before after;
  require(name^" has no extra per-call allocation")(before=after)in
 compare "spawn" (fun()->ignore(Sys.opaque_identity(Old.spawn_program owner ~cwd ~env:[] [] ~stdin:None ~out ~err)))
  (fun()->ignore(Sys.opaque_identity(Current.spawn_program owner ~cwd ~env:[] [] ~stdin:None ~out ~err)));
 compare "run" (fun()->ignore(Sys.opaque_identity(Old.run_program ~cwd ~env argv)))
  (fun()->ignore(Sys.opaque_identity(Current.run_program ~cwd ~env argv)));
 compare "builtin" (fun()->Old.run_builtin owner name argv env)(fun()->Current.run_builtin owner name argv env);
 F.perform_hook:=None;S.perform_hook:=None;F.run_hook:=None;S.run_hook:=None;F.builtin_hook:=None;S.builtin_hook:=None;
 require "actual checked empty spawn"(Lwt.state(Old.spawn_program owner ~cwd:"/" ~env:[] [] ~stdin:None ~out ~err)=Lwt.Return None&&
  Lwt.state(Current.spawn_program owner ~cwd:"/" ~env:[] [] ~stdin:None ~out ~err)=Lwt.Return None);
 require "actual checked standalone empty program"(Lwt.state(Old.run_program ~cwd:"/" ~env:[] [])=Lwt.Return(127,"","")&&
  Lwt.state(Current.run_program ~cwd:"/" ~env:[] [])=Lwt.Return(127,"",""));
 Printf.printf "PASS: actual program-root identities, preparation/fault phases, labelled partial calls, native promises/context/cancellation, owner Weak phases and real checked empty programs.\n"
