(* Native resources only. In particular, table iteration keeps the original
   callback order and partial mutations when a callback raises. *)
open Lwt.Infix
module E=Kernel_events
type ('p,'o,'h,'r,'c,'m) effects={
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
let rec perform:type p o h r c m a.(p,o,h,r,c,m)effects->(p,o,h,r,c,m,a)E.event_action->a=fun e->function
 |E.Events_done value->value
 |E.Events_arg(index,next)->perform e(next(e.arg index))
 |E.Events_fd(p,number,next)->perform e(next(e.fd p number))
 |E.Events_object(o,next)->perform e(next(e.view o))
 |E.Events_table(capacity,next)->perform e(next(e.table capacity))
 |E.Events_resource(request,next)->perform e(next(e.resource request))
 |E.Events_make(flags,kind,next)->perform e(next(e.make flags kind))
 |E.Events_install(p,o,cloexec,next)->perform e(next(e.install p o cloexec))
 |E.Events_timespec(address,next)->perform e(next(e.timespec address))
 |E.Events_clock next->perform e(next(e.clock()))
 |E.Events_zero(address,size,next)->e.zero address size;perform e next
 |E.Events_notify next->e.notify();perform e next
 |E.Events_timer_get(timer,field,next)->perform e(next(e.timer_get timer field))
 |E.Events_timer_set(timer,field,value,next)->e.timer_set timer field value;perform e next
 |E.Events_member(table,number,next)->perform e(next(e.member table number))
 |E.Events_find(table,number,next)->perform e(next(e.find table number))
 |E.Events_remove(table,number,next)->e.remove table number;perform e next
 |E.Events_insert(table,number,entry,next)->e.insert table number entry;perform e next
 |E.Events_entry(mask,data,object_,last,generation,next)->perform e(next(e.entry mask data object_ last generation))
 |E.Events_entry_object(entry,next)->perform e(next(e.entry_object entry))
 |E.Events_entry_get(entry,field,next)->perform e(next(e.entry_get entry field))
 |E.Events_entry_set(entry,field,value,next)->e.entry_set entry field value;perform e next
 |E.Events_generation(object_,next)->perform e(next(e.generation object_))
 |E.Events_ready(object_,mask,next)->perform e(next(e.ready object_ mask))
 |E.Events_report(entry,next)->perform e(next(e.report entry))
 |E.Events_read32(address,next)->perform e(next(e.read32 address))
 |E.Events_read64(address,next)->perform e(next(e.read64 address))
 |E.Events_write32(address,value,next)->e.write32 address value;perform e next
 |E.Events_write64(address,value,next)->e.write64 address value;perform e next
 |E.Events_counter(value,next)->perform e(next(e.counter value))
 |E.Events_counter_get(counter,next)->perform e(next(e.counter_get counter))
 |E.Events_counter_set(counter,value,next)->e.counter_set counter value;perform e next
 |E.Events_iter(table,body,next)->e.iter table(fun entry->perform e(body entry));perform e next
 |E.Events_timer_fold(objects,deadline,next)->perform e(E.timer_fold_step objects deadline next)
 |E.Events_filter(table,keep,next)->e.filter table(fun entry->perform e(keep entry));perform e next
 |E.Events_objects(table,next)->perform e(next(e.objects table))
 |E.Events_refs(object_,next)->perform e(next(e.refs object_))
 |E.Events_read_i32(address,next)->perform e(next(e.read_i32 address))
 |E.Events_write16(address,value,next)->e.write16 address value;perform e next
 |E.Events_indices(count,next)->perform e(next(e.indices count))
 |E.Events_poll(object_,next)->let read,write,hangup=e.poll object_ in perform e(next read write hangup)
 |E.Events_poll_objects(p,address,indices,objects,next)->perform e(E.poll_objects_step p address indices objects next)
 |E.Events_poll_scan(p,address,index,count,total,next)->perform e(E.poll_scan_step p address index count total next)
(* The bind is deliberately unwrapped: immediate continuation faults throw,
   while faults after a pending wait reject its promise, as in the original. *)
let rec run e=function
 |E.Program_return value->Lwt.return value
 |E.Program_clock next->run e(next(e.clock()))
 |E.Program_timer_bound(objects,next)->let bound=perform e(E.timer_deadline objects(fun value->E.Events_done value))in run e(next bound)
 |E.Program_wait(deadline,condition,next)->e.wait deadline(fun()->perform e condition) >>=fun reply->
  run e(next(match reply with `Ok count->E.Wait_ready count|`Timeout->E.Wait_timeout|`Dead->E.Wait_dead|`Intr->E.Wait_interrupted))
 |E.Program_sleep duration->e.sleep duration >|=fun()->0
 |E.Program_epoll_loop(table,address,maximum,deadline,bound)->run e(E.epoll_loop_step table address maximum deadline bound)
 |E.Program_poll_loop(p,address,count,objects,deadline)->run e(E.poll_loop_step p address count objects deadline)
let syscall e action=run e(perform e action)
