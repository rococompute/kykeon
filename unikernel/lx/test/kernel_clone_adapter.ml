(* Runtime primitives for Soma's clone orchestration. Only awaiting the parent
   promise suspends this interpreter; all preceding effects retain their order. *)
open Lwt.Infix
module C=Kernel_clone
type ('p,'t,'ctx,'promise,'waiter) effects={
 parent:'t->'p;
 copy_context:'t->'ctx;
 register:'ctx->int->int->unit;
 new_thread:'p->int option->'ctx->'t;
 copy_mask:'t->'t->unit;
 copy_altstack:'t->'t->unit;
 thread_id:'t->int;
 process_id:'p->int;
 write32:int->int->unit;
 write_child32:'p->int->int->unit;
 clear_tid:'t->int->unit;
 spawn:'t->unit;
 new_process:'p->'p;
 inherit_field:'p->'p->C.inherited_field->unit;
 descriptors:'p->'p->unit;
 cow_state:'p->C.cow_view;
 make_cow:'p->'p->bool;
 stack_pointer:'t->int->int;
 maps:'p->(int*int)list;
 peek:int->int->string;
 waiter:unit->'promise*'waiter;
 store_waiter:'p->'waiter->unit;
 await:'promise->unit Lwt.t;
 poke:int->string->unit;
}
let rec perform e=function
 |C.Clone_done value->Lwt.return value
 |C.Clone_parent(t,next)->perform e(next(e.parent t))
 |C.Clone_copy_context(t,next)->perform e(next(e.copy_context t))
 |C.Clone_register(ctx,index,value,next)->e.register ctx index value;perform e next
 |C.Clone_new_thread(p,tid,ctx,next)->perform e(next(e.new_thread p tid ctx))
 |C.Clone_copy_mask(source,target,next)->e.copy_mask source target;perform e next
 |C.Clone_copy_altstack(source,target,next)->e.copy_altstack source target;perform e next
 |C.Clone_thread_id(t,next)->perform e(next(e.thread_id t))
 |C.Clone_process_id(p,next)->perform e(next(e.process_id p))
 |C.Clone_write32(address,value,next)->e.write32 address value;perform e next
 |C.Clone_write_child32(p,address,value,next)->e.write_child32 p address value;perform e next
 |C.Clone_clear_tid(t,address,next)->e.clear_tid t address;perform e next
 |C.Clone_spawn(t,next)->e.spawn t;perform e next
 |C.Clone_new_process(p,next)->perform e(next(e.new_process p))
 |C.Clone_inherit(source,target,field,next)->e.inherit_field source target field;perform e next
 |C.Clone_descriptors(source,target,next)->e.descriptors source target;perform e next
 |C.Clone_cow_state(p,next)->perform e(next(e.cow_state p))
 |C.Clone_make_cow(parent,child,next)->perform e(next(e.make_cow parent child))
 |C.Clone_stack_pointer(t,index,next)->perform e(next(e.stack_pointer t index))
 |C.Clone_maps(p,next)->perform e(next(e.maps p))
 |C.Clone_peek(address,length,next)->perform e(next(e.peek address length))
 |C.Clone_waiter next->let promise,waiter=e.waiter()in perform e(next promise waiter)
 |C.Clone_store_waiter(p,waiter,next)->e.store_waiter p waiter;perform e next
 |C.Clone_await(promise,next)->
    let waiting=e.await promise in
    waiting >>=fun()->Lwt.catch(fun()->perform e next)Lwt.fail
 |C.Clone_poke(address,data,next)->e.poke address data;perform e next
