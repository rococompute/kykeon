(* Primitive executor shared with lifecycle regression tests. Scoped translation
   and table iteration execute callbacks before continuing outside their scope. *)
module L=Kernel_lifecycle
type ('p,'t,'w,'i) effects={
 process:'p->'w L.process_view;
 thread:'t->('p,'i)L.thread_view;
 threads:'p->'t list;
 set_threads:'p->'t list->unit;
 alive:'t->bool->unit;
 pending:'t->int list->unit;
 interrupt:'i->unit;
 translate:int->int;
 waiters:int->('t*'w)list option;
 futex_remove:int->unit;
 futex_store:int->('t*'w)list->unit;
 wake:'w->unit;
 write32:int->int->unit;
 clear_vfork:'p->unit;
 with_translation:'p->(unit->unit)->unit;
 status:'p->int->unit;
 close_descriptors:'p->unit;
 reset_descriptors:'p->unit;
 release_maps:'p->unit;
 leave_images:'p->unit;
 drop_space:'p->unit;
 processes:('p->unit)->unit;
 parent:'p->int->unit;
 init_pid:unit->int;
 init_exit:int->unit;
 find_process:int->'p option;
 sigaction:'p->int->string option;
 notify:unit->unit;
}
let rec perform : type p t w i a. (p,t,w,i)effects->(p,t,w,i,a)L.lifecycle_action->a=fun e->function
 |L.Lifecycle_done value->value
 |L.Lifecycle_process(p,next)->perform e(next(e.process p))
 |L.Lifecycle_thread(t,next)->perform e(next(e.thread t))
 |L.Lifecycle_threads(p,next)->perform e(next(e.threads p))
 |L.Lifecycle_set_threads(p,threads,next)->e.set_threads p threads;perform e next
 |L.Lifecycle_alive(t,value,next)->e.alive t value;perform e next
 |L.Lifecycle_pending(t,value,next)->e.pending t value;perform e next
 |L.Lifecycle_interrupt(i,next)->e.interrupt i;perform e next
 |L.Lifecycle_translate(address,next)->perform e(next(e.translate address))
 |L.Lifecycle_waiters(address,next)->perform e(next(e.waiters address))
 |L.Lifecycle_futex_remove(address,next)->e.futex_remove address;perform e next
 |L.Lifecycle_futex_store(address,waiters,next)->e.futex_store address waiters;perform e next
 |L.Lifecycle_wake(waiter,next)->e.wake waiter;perform e next
 |L.Lifecycle_write32(address,value,next)->e.write32 address value;perform e next
 |L.Lifecycle_clear_vfork(p,next)->e.clear_vfork p;perform e next
 |L.Lifecycle_with_translation(p,body,next)->e.with_translation p(fun()->perform e body);perform e next
 |L.Lifecycle_status(p,status,next)->e.status p status;perform e next
 |L.Lifecycle_close_descriptors(p,next)->e.close_descriptors p;perform e next
 |L.Lifecycle_reset_descriptors(p,next)->e.reset_descriptors p;perform e next
 |L.Lifecycle_release_maps(p,next)->e.release_maps p;perform e next
 |L.Lifecycle_leave_images(p,next)->e.leave_images p;perform e next
 |L.Lifecycle_drop_space(p,next)->e.drop_space p;perform e next
 |L.Lifecycle_processes(body,next)->e.processes(fun p->perform e(body p));perform e next
 |L.Lifecycle_parent(p,pid,next)->e.parent p pid;perform e next
 |L.Lifecycle_init_pid next->perform e(next(e.init_pid()))
 |L.Lifecycle_init_exit(status,next)->e.init_exit status;perform e next
 |L.Lifecycle_find_process(pid,next)->perform e(next(e.find_process pid))
 |L.Lifecycle_sigaction(p,signo,next)->perform e(next(e.sigaction p signo))
 |L.Lifecycle_notify next->e.notify();perform e next
 |L.Lifecycle_futex_scan(address,limit,count,waiters,next)->perform e(L.futex_scan_step address limit count waiters next)

 |L.Lifecycle_exit_threads(same,threads,next)->perform e(L.exit_threads_step same threads next)
