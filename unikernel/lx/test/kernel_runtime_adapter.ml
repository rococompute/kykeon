(* Resource and Lwt interpretation only. Scope/catch/state/await/yield choices
   are explicit Source actions; page continuation runs outside its catch. *)
open Lwt.Infix
module S=Kernel_runtime
type ('t,'h) effects={
 alive:'t->bool;pending:'t->bool;deliver_pending:'t->unit;
 scope:'t->(unit->unit Lwt.t)->unit Lwt.t;enter:'t->unit;
 get:'t->int->int;set:'t->int->int->unit;increment:unit->unit;
 syscall:'t->int->int Lwt.t;classify:exn->exn S.runtime_error;
 state:int Lwt.t->exn S.runtime_promise_state;pause:unit->unit Lwt.t;trace:unit->bool;
 log_error:'t->int->exn->unit;log_result:'t->int->int->unit;log_block:'t->int->unit;log_signal:'t->int->int->unit;dump:'t->unit;
 hvm:'t->'h option;cow:'h->int*int;has_page:'h->int->bool;page:'t->int->unit;
 mask:'t->int;deliver:'t->int->int->int->bool;pid:'t->int;init_pid:unit->int;console:int->unit;exit:'t->int->unit;
 async:(unit->unit Lwt.t)->unit;
}
let rec handle e=function
 |S.Handler_done value->Lwt.return value
 |S.Handler_log(thread,number,error,next)->e.log_error thread number error;handle e next
let rec perform e=function
 |S.Runtime_done->Lwt.return_unit
 |S.Runtime_alive(thread,next)->perform e(next(e.alive thread))
 |S.Runtime_has_pending(thread,next)->perform e(next(e.pending thread))
 |S.Runtime_deliver_pending(thread,next)->e.deliver_pending thread;perform e next
 |S.Runtime_scope(thread,body)->e.scope thread(fun()->perform e body)
 |S.Runtime_enter(thread,next)->e.enter thread;perform e next
 |S.Runtime_get(thread,index,next)->perform e(next(e.get thread index))
 |S.Runtime_set(thread,index,value,next)->e.set thread index value;perform e next
 |S.Runtime_increment next->e.increment();perform e next
 |S.Runtime_call(thread,number,handler,next)->
  let promise=Lwt.catch(fun()->e.syscall thread number)(fun error->handle e(handler(e.classify error)))in perform e(next promise)
 |S.Runtime_state(promise,next)->perform e(next(e.state promise))
 |S.Runtime_await(promise,next)->promise >>=fun value->perform e(next value)
 |S.Runtime_fail error->Lwt.fail error
 |S.Runtime_pause next->e.pause() >>=fun()->perform e next
 |S.Runtime_trace next->perform e(next(e.trace()))
 |S.Runtime_log_result(thread,number,result,next)->e.log_result thread number result;perform e next
 |S.Runtime_log_block(thread,number,next)->e.log_block thread number;perform e next
 |S.Runtime_log_signal(thread,signo,address,next)->e.log_signal thread signo address;perform e next
 |S.Runtime_dump(thread,next)->e.dump thread;perform e next
 |S.Runtime_hvm(thread,next)->perform e(next(e.hvm thread))
 |S.Runtime_cow(high,next)->let low,high=e.cow high in perform e(next low high)
 |S.Runtime_has_page(high,address,next)->perform e(next(e.has_page high address))
 |S.Runtime_page(thread,address,next)->
  let populated=try e.page thread address;true with error->match e.classify error with S.Runtime_guest_fault->false|S.Runtime_other _->raise error in
  perform e(next populated)
 |S.Runtime_mask(thread,next)->perform e(next(e.mask thread))
 |S.Runtime_deliver(thread,signo,code,address,next)->perform e(next(e.deliver thread signo code address))
 |S.Runtime_pid(thread,next)->perform e(next(e.pid thread))
 |S.Runtime_init_pid next->perform e(next(e.init_pid()))
 |S.Runtime_console(signo,next)->e.console signo;perform e next
 |S.Runtime_exit(thread,status,next)->e.exit thread status;perform e next
 |S.Runtime_async(body,next)->e.async(fun()->perform e body);perform e next
 |S.Runtime_loop(config,thread,remaining)->perform e(S.loop_step config thread remaining)
 |S.Runtime_step(config,thread,remaining)->perform e(S.step config thread remaining)
 |S.Runtime_start(config,thread)->perform e(S.start config thread)
let run e config thread=perform e(S.start config thread)
let spawn e config thread=ignore(perform e(S.spawn config thread))
