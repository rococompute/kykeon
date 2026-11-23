(* Native promises, guest-memory/table access, and exact bind/map scopes. *)
open Lwt.Infix
module P=Kernel_wait
type 't wait_operations={alive:'t->bool;signals:'t->bool;clock:unit->int;
 changed:unit->unit Lwt.t;sleep:int->unit Lwt.t;pick:unit Lwt.t list->unit Lwt.t}
let rec wait ops=function
|P.Wait_done reply->Lwt.return(match reply with P.Ready value->`Ok value|P.Dead->`Dead|P.Interrupted->`Intr|P.Timeout->`Timeout)
|P.Wait_more(thread,deadline,condition)->wait ops(P.wait_start thread deadline condition)
|P.Wait_alive(thread,next)->wait ops(next(ops.alive thread))
|P.Condition_poll(condition,next)->wait ops(next(condition()))
|P.Signals_poll(thread,next)->wait ops(next(ops.signals thread))
|P.Clock_poll next->wait ops(next(ops.clock()))
|P.Wait_changed next->wait ops(next(ops.changed()))
|P.Wait_sleep(duration,next)->wait ops(next(ops.sleep duration))
|P.Wait_pick(promises,next)->wait ops(next(ops.pick promises))
|P.Wait_bind(promise,next)->promise >>=fun()->wait ops(next())
let wait_until ops ?(deadline=max_int)thread condition=wait ops(P.wait_start thread deadline condition)
let rec interrupt=function
|P.Interrupt_done->()
|P.Interrupt_sleeping(promise,next)->interrupt(next(Lwt.is_sleeping promise))
|P.Interrupt_wake resolver->Lwt.wakeup_later resolver()
let setting=function None->None|Some(promise,resolver)->Some(fun()->interrupt(P.interrupt_start promise resolver))
type 't futex_operations={arg:int->int;read32:int->int;timespec:int->int option;clock:unit->int;realtime:unit->int;
 translate:int->int;lookup:int->('t*unit Lwt.u)list option;store:int->('t*unit Lwt.u)list->unit;remove:int->unit;
 set_interrupt:'t->(unit->unit)option->unit;deliverable:'t->bool;wake:int->int->int;
 new_wait:unit->unit Lwt.t*unit Lwt.u;map_unit:(unit->int)->unit Lwt.t->int Lwt.t;
 sleep:int->unit Lwt.t;pick:int Lwt.t list->int Lwt.t;immediate:int->int Lwt.t;
 map_result:(int->int)->int Lwt.t->int Lwt.t}
type 't cleanup_operations={cleanup_lookup:int->('t*unit Lwt.u)list option;cleanup_store:int->('t*unit Lwt.u)list->unit;
 cleanup_remove:int->unit;cleanup_interrupt:'t->(unit->unit)option->unit}
let rec perform e=function
|P.Done value->value
|P.Arg(index,next)->perform e(next(e.arg index))
|P.Read32(address,next)->perform e(next(e.read32 address))
|P.Timespec(address,next)->perform e(next(e.timespec address))
|P.Clock next->perform e(next(e.clock()))
|P.Realtime next->perform e(next(e.realtime()))
|P.Translate(address,next)->perform e(next(e.translate address))
|P.Lookup(address,next)->perform e(next(e.lookup address))
|P.Store(address,waiters,next)->e.store address waiters;perform e next
|P.Remove(address,next)->e.remove address;perform e next
|P.Interrupt(thread,value,next)->e.set_interrupt thread(setting value);perform e next
|P.Deliverable(thread,next)->perform e(next(e.deliverable thread))
|P.Filter(thread,waiters,next)->perform e(next(List.filter(P.keep_waiter(==)thread)waiters))
|P.Wake(address,count,next)->perform e(next(e.wake address count))
let rec cleanup e=function
|P.Done value->value
|P.Lookup(address,next)->cleanup e(next(e.cleanup_lookup address))
|P.Store(address,waiters,next)->e.cleanup_store address waiters;cleanup e next
|P.Remove(address,next)->e.cleanup_remove address;cleanup e next
|P.Interrupt(thread,value,next)->e.cleanup_interrupt thread(setting value);cleanup e next
|P.Filter(thread,waiters,next)->cleanup e(next(List.filter(P.keep_waiter(==)thread)waiters))
|_->assert false
let rec run e=function
|P.Return value->e.immediate value
|P.Perform action->run e(perform e action)
|P.New_wait next->let promise,resolver=e.new_wait()in run e(next promise resolver)
|P.Map_unit(promise,value,next)->let mapped=e.map_unit(P.unit_value value)promise in run e(next mapped)
|P.Sleep(duration,next)->run e(next(e.sleep duration))
|P.Pick(promises,next)->run e(next(e.pick promises))
|P.Immediate(value,next)->run e(next(e.immediate value))
|P.Finish(promise,map)->
 let terminal={cleanup_lookup=e.lookup;cleanup_store=e.store;cleanup_remove=e.remove;cleanup_interrupt=e.set_interrupt}in
 e.map_result(fun value->cleanup terminal(map value))promise
let futex e thread=run e(P.futex_start thread)
