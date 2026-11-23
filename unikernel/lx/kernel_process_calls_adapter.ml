(* Storage, memory and existing process/loader/wait primitives. Source owns
   selection, live-read order and map versus bind continuation boundaries. *)
open Lwt.Infix
module S=Kernel_process_calls
type 'p selection={field:'p->S.process_field->int;reaped:'p->bool;status:'p->int option;fold:('p->bool)->'p list}
type 'p reaping={pid:'p->int;status:'p->int option;mark:'p->unit;remove:int->unit;store:int->int->unit}
type ('p,'t) initialization={log:string list->int->unit;threads:'p->'t list;spawn:'t->unit;exited:int Lwt.t}
type ('p,'t,'o,'c,'d) effects={
 selection:'p selection;reaping:'p reaping;initialization:('p,'t)initialization;
 arg:int->int;path:int->string;array:int->string list;lookup:int->'p option;
 owner:'t->'p;threads:'p->'t list;thread_exit:'t->unit;exit:'p->int->unit;
 clear_tid:'t->int->unit;tid:'t->int;store:int->int->unit;group:'p->int->unit;
 session:'p->unit;mask:'p->int->int;trace:unit->bool;log:'p->string->string list->unit;
 exec:'t->string->string list->string list->int Lwt.t;
 wait:'t->(unit->'p option)->[ `Ok of 'p | `Dead | `Intr | `Timeout ] Lwt.t;
 console:'d->unit;new_process:unit->'p;init_pid:int->unit;cwd:'p->string->unit;
 object_new:'d option->'o;install:'p->'o->unit;context:unit->'c;thread:'p->int->'c->'t;
}
let rec select:type p a.p selection->(p,a)S.select_action->a=fun e->function
 |S.Select_done value->value
 |S.Select_field(p,field,k)->select e(k(e.field p field))
 |S.Select_reaped(p,k)->select e(k(e.reaped p))
 |S.Select_status(p,k)->select e(k(e.status p))
 |S.Select_fold(predicate,k)->select e(k(e.fold(fun p->select e(predicate p))))
let rec reap e=function
 |S.Reap_done value->value
 |S.Reap_mark(p,k)->e.mark p;reap e k
 |S.Reap_pid(p,k)->reap e(k(e.pid p))
 |S.Reap_status(p,k)->reap e(k(e.status p))
 |S.Reap_remove(pid,k)->e.remove pid;reap e k
 |S.Reap_store(address,value,k)->e.store address value;reap e k
 |S.Reap_missing_status->Option.get None
let rec initialize (e:('p,'t)initialization)=function
 |S.Init_done value->Lwt.return value
 |S.Init_log(argv,errno,k)->e.log argv errno;initialize e k
 |S.Init_threads(p,k)->initialize e(k(e.threads p))
 |S.Init_spawn(t,k)->e.spawn t;initialize e k
 |S.Init_exit->e.exited
let rec perform e=function
 |S.Process_done value->Lwt.return value
 |S.Process_arg(i,k)->perform e(k(e.arg i))
 |S.Process_path(i,k)->perform e(k(e.path i))
 |S.Process_array(address,k)->perform e(k(e.array address))
 |S.Process_field_get(p,field,k)->perform e(k(e.selection.field p field))
 |S.Process_lookup(pid,k)->perform e(k(e.lookup pid))
 |S.Process_owner(t,k)->perform e(k(e.owner t))
 |S.Process_threads(p,k)->perform e(k(e.threads p))
 |S.Process_thread_exit(t,k)->e.thread_exit t;perform e k
 |S.Process_exit(p,status,k)->e.exit p status;perform e k
 |S.Process_clear_tid(t,address,k)->e.clear_tid t address;perform e k
 |S.Process_tid(t,k)->perform e(k(e.tid t))
 |S.Process_store(address,value,k)->e.store address value;perform e k
 |S.Process_group(p,value,k)->e.group p value;perform e k
 |S.Process_session(p,k)->e.session p;perform e k
 |S.Process_mask(p,value,k)->perform e(k(e.mask p value))
 |S.Process_trace k->perform e(k(e.trace()))
 |S.Process_log(p,path,argv,k)->e.log p path argv;perform e k
 |S.Process_exec(t,path,argv,env,k)->e.exec t path argv env >|= k
 |S.Process_select(action,k)->perform e(k(select e.selection action))
 |S.Process_find(children,k)->perform e(k(select e.selection(S.find_status children)))
 |S.Process_reap action->Lwt.return(reap e.reaping action)
 |S.Process_wait(t,find,k)->
  let selection=e.selection and cleanup=e.reaping in
  let waiting=e.wait t(fun()->select selection(find()))in
  waiting >>=fun result->Lwt.return(reap cleanup(k(match result with `Ok child->S.Process_ready child|_->S.Process_interrupted)))
 |S.Process_console(tty,k)->e.console tty;perform e k
 |S.Process_new k->perform e(k(e.new_process()))
 |S.Process_init_pid(pid,k)->e.init_pid pid;perform e k
 |S.Process_cwd(p,cwd,k)->e.cwd p cwd;perform e k
 |S.Process_object(tty,k)->perform e(k(e.object_new tty))
 |S.Process_install(p,o,k)->e.install p o;perform e k
 |S.Process_context k->perform e(k(e.context()))
 |S.Process_thread(p,pid,context,k)->perform e(k(e.thread p pid context))
 |S.Process_init_exec(t,path,argv,env,k)->
  let result=e.exec t path argv env in
  let continuation=e.initialization in result >>=fun value->initialize continuation(k value)
 |S.Process_empty_argv->failwith "hd"
let run effects call thread parent=perform effects(S.start call thread parent)
let start_init effects ~argv ~env ~cwd ~tty ~stdin_null=perform effects(S.start_init argv env cwd tty stdin_null)
