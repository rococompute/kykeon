(* Native resource operations and explicit map interpretation. Signal policy
   and ordering live in Source; mapped continuations stay synchronous. *)
open Lwt.Infix
module S=Kernel_signal_calls
type ('p,'t,'i) effects={
 arg:int->int;process_member:int->bool;process_find:int->'p option;same:'p->'p->bool;
 pid:'p->int;threads:'p->'t list;tid:'t->int;pending:'t->int list;pending_set:'t->int list->unit;
 append:int list->int list->int list;filter:(int->bool)->int list->int list;
 interrupt:'t->'i option;interrupt_call:'i->unit;notify:unit->unit;exit:'p->int->unit;
 lookup:'p->int->string option;replace:'p->int->string->unit;peek:int->int->string;poke:int->string->unit;zero:int->int->unit;
 hi:unit->int;read32:int->int;read64:int->int;write32:int->int->unit;write64:int->int->unit;
 mask:'t->int;mask_set:'t->int->unit;stack:'t->int*int*int;stack_set:'t->int->int->int->unit;
 wait:'t->[ `Ok of unit|`Dead|`Intr|`Timeout ]Lwt.t;
 get:'t->int->int;set:'t->int->int->unit;deliver:'t->int->int->int->bool;
 timespec:int->int option;sleep:int->unit Lwt.t;sigreturn:'t->unit;
}
let step e finish next=function
 |S.Calls_done value->finish value
 |S.Calls_arg(index,k)->next(k(e.arg index))
 |S.Calls_process_member(pid,k)->next(k(e.process_member pid))
 |S.Calls_process_find(pid,k)->next(k(e.process_find pid))
 |S.Calls_same(first,second,k)->next(k(e.same first second))
 |S.Calls_pid(p,k)->next(k(e.pid p))
 |S.Calls_threads(p,k)->next(k(e.threads p))
 |S.Calls_tid(t,k)->next(k(e.tid t))
 |S.Calls_pending(t,k)->next(k(e.pending t))
 |S.Calls_pending_set(t,values,k)->e.pending_set t values;next k
 |S.Calls_append(first,second,k)->next(k(e.append first second))
 |S.Calls_filter(values,keep,k)->next(k(e.filter keep values))
 |S.Calls_interrupt(t,k)->next(k(e.interrupt t))
 |S.Calls_interrupt_call(interrupt,k)->e.interrupt_call interrupt;next k
 |S.Calls_notify k->e.notify();next k
 |S.Calls_exit(p,status,k)->e.exit p status;next k
 |S.Calls_lookup(p,number,k)->next(k(e.lookup p number))
 |S.Calls_replace(p,number,bytes,k)->e.replace p number bytes;next k
 |S.Calls_peek(address,length,k)->next(k(e.peek address length))
 |S.Calls_poke(address,bytes,k)->e.poke address bytes;next k
 |S.Calls_zero(address,length,k)->e.zero address length;next k
 |S.Calls_hi k->next(k(e.hi()))
 |S.Calls_read32(address,k)->next(k(e.read32 address))
 |S.Calls_read64(address,k)->next(k(e.read64 address))
 |S.Calls_write32(address,value,k)->e.write32 address value;next k
 |S.Calls_write64(address,value,k)->e.write64 address value;next k
 |S.Calls_mask(t,k)->next(k(e.mask t))
 |S.Calls_mask_set(t,mask,k)->e.mask_set t mask;next k
 |S.Calls_stack(t,k)->let pointer,flags,size=e.stack t in next(k pointer flags size)
 |S.Calls_stack_set(t,pointer,flags,size,k)->e.stack_set t pointer flags size;next k
 |S.Calls_get(t,index,k)->next(k(e.get t index))
 |S.Calls_set(t,index,value,k)->e.set t index value;next k
 |S.Calls_deliver(t,number,code,address,k)->next(k(e.deliver t number code address))
 |S.Calls_timespec(address,k)->next(k(e.timespec address))
 |S.Calls_sigreturn(t,k)->e.sigreturn t;next k
 |S.Calls_find_thread(pid,threads,k)->next(S.find_thread_step pid threads k)
 |S.Calls_find_signal(t,numbers,k)->next(S.find_signal_step t numbers k)
 |S.Calls_wait_map _|S.Calls_sleep _->assert false
let rec synchronous e action=step e Fun.id(synchronous e)action
let rec perform e=function
 |S.Calls_wait_map(t,next)->e.wait t >|=fun _->synchronous e next
 |S.Calls_sleep(duration,result)->e.sleep duration >|=fun()->result
 |action->step e Lwt.return(perform e)action
