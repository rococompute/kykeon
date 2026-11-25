module F=Kernel_exec_clone_root_frozen
module S=Kernel_exec_clone_root_production
open Kernel_proc_layout.Layout
open Kernel_objects.Layout
let require name value=if not value then failwith name
module type Root=sig
 val allocate:int->int option
 val do_execve:thread->string->string list->string list->int Lwt.t
 val do_clone:thread->int->int->int->int->int->int Lwt.t
 val without_translation:(unit->int Lwt.t)->int Lwt.t
 val thread:proc->int option->int->thread
 val process:proc->proc
 val copy:proc->int->fd->unit
 val cow:proc->proc->bool
end
let make_owner()=
 let process_state=Kernel_process.initial 71 None(Hashtbl.create 4)(Hashtbl.create 4)in
 let p={process_state}in p,{tid=79;proc=p;ctx=0;clear_tid=0;alive=false;sigmask=0;altstack=(0,2,0);pending=[];interrupt=None}
let initialize before failure=
 if before then begin F.stages:=[];F.failure:=failure;
  try let module V=F.Build()in Ok(module V:Root),List.rev !F.stages
  with error->require "original initialization exact fault"(error==F.fault);Error(),List.rev !F.stages
 end else begin S.stages:=[];S.failure:=failure;
  try let module V=S.Build()in Ok(module V:Root),List.rev !S.stages
  with error->require "Source initialization exact fault"(error==S.fault);Error(),List.rev !S.stages
 end
let ()=
 let sequence=["elf";"warn";"exec-effects";"clone-effects";"launch"]in
 List.iter(fun failure->let a,stages=initialize true failure and b,after=initialize false failure in
  require "preparation and fault phases"(stages=after&&Result.is_ok a=Result.is_ok b);
  if failure=None then require "original preparation sequence"(stages=sequence))
  (None::List.map Option.some sequence);
 let a,_=initialize true None and b,_=initialize false None in
 let module Old=(val Result.get_ok a:Root)in
 let module Current=(val Result.get_ok b:Root)in
 let parent,thread=make_owner()and child,_=make_owner()in
 let fresh=String.make 9 'p'and argv=[String.make 11 'a']and env=[String.make 12 'e']in
 F.stages:=[];S.stages:=[];
 let old=Old.do_execve thread fresh argv and current=Current.do_execve thread fresh argv in
 require "partial exec is lazy"(!F.stages=[]&& !S.stages=[]);
 let invoke mode=
  let pending,wake=Lwt.task()and canceled=ref 0 and fault=Failure "public promises"in
  Lwt.on_cancel pending(fun()->incr canceled);
  let immediate=Lwt.return max_int and rejected=Lwt.fail fault in
  let result before()=require "invocation Lwt context"((if before then Lwt.get F.context else Lwt.get S.context)=Some "caller");
   match mode with 0->immediate|1->pending|2->rejected|_->raise fault in
  let exec before actual path args environment=require "exec argument identities"(actual==thread&&path==fresh&&args==argv&&environment==env);result before()in
  let clone before actual flags stack ptid tls ctid=require "clone arguments"(actual==thread&&flags=min_int&&stack=max_int&&ptid=71&&tls=72&&ctid=73);result before()in
  F.exec_hook:=Some(exec true);S.exec_hook:=Some(exec false);F.clone_hook:=Some(clone true);S.clone_hook:=Some(clone false);
  let call before clone=try Ok(if before then Lwt.with_value F.context(Some "caller")(fun()->if clone then Old.do_clone thread min_int max_int 71 72 73 else old env)
   else Lwt.with_value S.context(Some "caller")(fun()->if clone then Current.do_clone thread min_int max_int 71 72 73 else current env))with error->Error error in
  List.iter(fun clone->match call true clone,call false clone with
   |Ok a,Ok b->let expected=match mode with 0->immediate|1->pending|_->rejected in require "exact public promise"(a==expected&&b==expected)
   |Error a,Error b->require "exact public synchronous exception"(a==fault&&b==fault)
   |_->failwith "public promise phase")[false;true];
  if mode=1 then (Lwt.cancel pending;require "public cancellation"(!canceled=1));ignore(Sys.opaque_identity wake)in
 for mode=0 to 3 do invoke mode done;
 let returned=ref None in
 let thread_leaf owner tid context=require "thread callback labels/arguments"(owner==parent&&context=83&&(tid=None||tid=Some 89));
  let value={thread with tid=Option.value tid ~default:0;ctx=context}in returned:=Some value;value in
 F.thread_hook:=thread_leaf;S.thread_hook:=thread_leaf;
 List.iter(fun tid->List.iter(fun create->let value=create parent tid 83 in
  require "thread callback result identity"(match !returned with Some v->v==value|None->false))[Old.thread;Current.thread])[None;Some 89];
 let process_leaf owner=require "process callback parent label"(match owner with Some p->p==parent|None->false);child in
 F.process_hook:=process_leaf;S.process_hook:=process_leaf;
 require "process callback direct result"(Old.process parent==child&&Current.process parent==child);
 let cow_leaf a b=require "COW callback label/argument identities"(a==parent&&b==child);false in
 F.cow_hook:=cow_leaf;S.cow_hook:=cow_leaf;
 require "COW callback direct false result"(not(Old.cow parent child)&&not(Current.cow parent child));
 let obj={k=Null;fl=2;pos=0;refs=1;opath=""}in
 let fd={obj;cloexec=true}in
 F.stages:=[];S.stages:=[];
 Old.copy parent 97 fd;Current.copy child 97 fd;
 require "copy action precedes effects"(List.rev !F.stages=["copy-action";"fd-effects";"fd-perform"]&& !F.stages= !S.stages);
 let copied=Hashtbl.find(Kernel_process.read_fds parent.process_state)97 and other=Hashtbl.find(Kernel_process.read_fds child.process_state)97 in
 require "actual descriptor copy borrows object and copies flags"(copied!=fd&&other!=fd&&copied.obj==obj&&other.obj==obj&&copied.cloexec&&other.cloexec&&obj.refs=3);
 List.iter(fun stage->F.failure:=Some stage;S.failure:=Some stage;
  let call before=try(if before then Old.copy else Current.copy)parent 101 fd;false with error->error==(if before then F.fault else S.fault)in
  require "descriptor callback exact failure phase"(call true&&call false)) ["copy-action";"fd-effects";"fd-perform"];
 F.failure:=None;S.failure:=None;
 let allocate align amount=require "default allocator alignment"(align=None);Some amount in
 F.allocate_hook:=allocate;S.allocate_hook:=allocate;
 List.iter(fun amount->require "native allocator extremes"(Old.allocate amount=Some amount&&Current.allocate amount=Some amount))[min_int;0;1;max_int];
 F.failure:=Some "allocate";S.failure:=Some "allocate";
 List.iter(fun before->require "allocator exact failure"(try ignore((if before then Old.allocate else Current.allocate)71);false with error->error==(if before then F.fault else S.fault)))[true;false];
 F.failure:=None;S.failure:=None;
 let weak_sample before kind=
  let weak=Weak.create 1 and seen=ref[]in
  let observe stage=if List.mem stage ["thread";"process";"cow";"copy-action";"fd-effects";"fd-perform"]then
   (Gc.full_major();Gc.full_major();seen:=(stage,Weak.check weak 0)::!seen)in
  if before then (F.leaf_hook:=observe;F.descriptor_hook:=Some(fun()->());F.thread_hook:=(fun _ _ _->thread);F.process_hook:=(fun _->child);F.cow_hook:=(fun _ _->false))
  else (S.leaf_hook:=observe;S.descriptor_hook:=Some(fun()->());S.thread_hook:=(fun _ _ _->thread);S.process_hook:=(fun _->child);S.cow_hook:=(fun _ _->false));
  let invoke()=let p,_=make_owner()in Weak.set weak 0(Some p);
   if before then (match kind with 0->ignore(Old.thread p None 0)|1->ignore(Old.process p)|2->ignore(Old.cow p child)|_->Old.copy p 111 fd)
   else (match kind with 0->ignore(Current.thread p None 0)|1->ignore(Current.process p)|2->ignore(Current.cow p child)|_->Current.copy p 111 fd)in
  invoke();Gc.full_major();Gc.full_major();List.rev !seen,Weak.check weak 0 in
 for kind=0 to 3 do let a=weak_sample true kind and b=weak_sample false kind in
  require "callback owner Weak phases"(a=b);require "callback releases consumed owner"(not(snd b))done;
 F.leaf_hook:=(fun _->());S.leaf_hook:=(fun _->());
 let descriptor_sample before=
  let weak=Weak.create 1 and seen=ref[]in
  let observe stage=if List.mem stage ["copy-action";"fd-effects";"fd-perform"]then
   (Gc.full_major();Gc.full_major();seen:=(stage,Weak.check weak 0)::!seen)in
  if before then F.leaf_hook:=observe else S.leaf_hook:=observe;
  let invoke()=let fd={obj;cloexec=false}in Weak.set weak 0(Some fd);
   (if before then Old.copy else Current.copy)parent 113 fd in
  invoke();Gc.full_major();Gc.full_major();List.rev !seen,Weak.check weak 0 in
 let a=descriptor_sample true and b=descriptor_sample false in
 require "descriptor Weak phases"(a=b);require "callback releases consumed descriptor"(not(snd b));
 F.leaf_hook:=(fun _->());S.leaf_hook:=(fun _->());
 let invoke_scope mode=
  let pending,wake=Lwt.task()and fault=Failure "scope result"in
  let expected=match mode with 0->Lwt.return min_int|1->pending|_->Lwt.fail fault in
  let body()=if mode=3 then raise fault else expected in
  let observe before actual=require "scope callback identity"(actual==body);
   require "scope invocation context"((if before then Lwt.get F.context else Lwt.get S.context)=Some "caller");actual()in
  F.scope_hook:=observe true;S.scope_hook:=observe false;
  let call before=try Ok(if before then Lwt.with_value F.context(Some "caller")(fun()->Old.without_translation body)
   else Lwt.with_value S.context(Some "caller")(fun()->Current.without_translation body))with error->Error error in
  (match call true,call false with
   |Ok a,Ok b->require "scope exact promise"(a==expected&&b==expected);if mode=1 then Lwt.cancel b
   |Error a,Error b->require "scope synchronous exact fault"(a==fault&&b==fault)
   |_->failwith "scope phase");ignore(Sys.opaque_identity wake)in
 for mode=0 to 3 do invoke_scope mode done;
 F.scope_hook:=(fun body->body());S.scope_hook:=(fun body->body());
 let immediate=Lwt.return 71 in
 F.exec_hook:=Some(fun _ _ _ _->immediate);S.exec_hook:=Some(fun _ _ _ _->immediate);
 F.clone_hook:=Some(fun _ _ _ _ _ _->immediate);S.clone_hook:=Some(fun _ _ _ _ _ _->immediate);
 let measure call=Gc.full_major();let start=Gc.allocated_bytes()in
  for _=1 to 10000 do call()done;Gc.allocated_bytes()-.start in
 let compare name old current=let a=measure old and b=measure current in
  Printf.printf "%s allocation: %.0f/%.0f B\n"name a b;
  require(name^" no extra per-call allocation")(a=b)in
 compare "exec"(fun()->ignore(Sys.opaque_identity(Old.do_execve thread fresh argv env)))(fun()->ignore(Sys.opaque_identity(Current.do_execve thread fresh argv env)));
 compare "clone"(fun()->ignore(Sys.opaque_identity(Old.do_clone thread 1 2 3 4 5)))(fun()->ignore(Sys.opaque_identity(Current.do_clone thread 1 2 3 4 5)));
 compare "scope"(fun()->ignore(Sys.opaque_identity(Old.without_translation(fun()->immediate))))(fun()->ignore(Sys.opaque_identity(Current.without_translation(fun()->immediate))));
 compare "thread"(fun()->ignore(Sys.opaque_identity(Old.thread parent(Some 97)83)))(fun()->ignore(Sys.opaque_identity(Current.thread parent(Some 97)83)));
 compare "process"(fun()->ignore(Sys.opaque_identity(Old.process parent)))(fun()->ignore(Sys.opaque_identity(Current.process parent)));
 compare "descriptor"(fun()->Old.copy parent 117 fd)(fun()->Current.copy parent 117 fd);
 compare "cow"(fun()->ignore(Sys.opaque_identity(Old.cow parent child)))(fun()->ignore(Sys.opaque_identity(Current.cow parent child)));
 compare "allocate"(fun()->ignore(Sys.opaque_identity(Old.allocate 1024)))(fun()->ignore(Sys.opaque_identity(Current.allocate 1024)));
 Printf.printf "PASS: actual exec/clone root inputs, provider/public identities, preparation/exception phases, labels, descriptor evaluation order, direct promises/context/cancellation and actual descriptor copy.\n"
