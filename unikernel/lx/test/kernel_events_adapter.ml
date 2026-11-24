(* Test-only names for the generated executor. *)
module E=Kernel_events
type ('p,'o,'h,'r,'c,'m) effects=('p,'o,'h,'r,'c,'m)E.NativeBindings.effects={
 arg:int->int;fd:'p->int->'o option;view:'o->('h,'m)E.object_view;
 table:int->'h;resource:'h E.resource_request->'m;make:int->'m->'o;install:'p->'o->bool->int;
 timespec:int->int option;clock:unit->int;zero:int->int->unit;notify:unit->unit;
 timer_get:'m->E.timer_field->int;timer_set:'m->E.timer_field->int->unit;
 member:'h->int->bool;find:'h->int->'r option;remove:'h->int->unit;insert:'h->int->'r->unit;
 entry:int->int->'o->int->int->'r;entry_object:'r->'o;entry_get:'r->E.entry_field->int;entry_set:'r->E.entry_field->int->unit;
 generation:'o->int;ready:'o->int->int;report:'r->int;
 read32:int->int;read64:int->int;write32:int->int->unit;write64:int->int->unit;
 counter:int->'c;counter_get:'c->int;counter_set:'c->int->unit;
 iter:'h->('r->unit)->unit;
 filter:'h->('r->bool)->unit;objects:'h->'o list;refs:'o->int;
 read_i32:int->int;write16:int->int->unit;indices:int->int list;poll:'o->bool*bool*bool;
 wait:int->(unit->int option)->[ `Ok of int|`Timeout|`Dead|`Intr ] Lwt.t;
 sleep:int->unit Lwt.t;
}
let perform=E.native_perform
let run=E.native_run
let syscall=E.native_syscall
