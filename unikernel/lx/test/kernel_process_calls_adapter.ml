(* Test-only names for the generated Soma process-call executor. *)
module S=Kernel_process_calls
type 'p selection='p S.SelectionBindings.effects={field:'p->S.process_field->int;reaped:'p->bool;status:'p->int option;fold:('p->bool)->'p list}
type 'p reaping='p S.ReapingBindings.effects={pid:'p->int;status:'p->int option;mark:'p->unit;remove:int->unit;store:int->int->unit}
type ('p,'t) initialization=('p,'t)S.InitializationBindings.effects={log:string list->int->unit;threads:'p->'t list;spawn:'t->unit;exited:int Lwt.t}
type ('p,'t,'o,'c,'d) effects=('p,'t,'o,'c,'d)S.NativeBindings.effects={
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
let select=S.native_select
let reap=S.native_reap
let initialize=S.native_initialize
let perform=S.native_perform
let run=S.native_run
let start_init effects ~argv ~env ~cwd ~tty ~stdin_null=S.native_start_init effects argv env cwd tty stdin_null
