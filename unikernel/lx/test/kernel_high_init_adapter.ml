(* Synchronous native allocation/state primitives; no catch or promise boundary. *)
module P=Kernel_high_init
type ('p,'h,'s,'w) operations={root:'p->int;high:'p->'h option;new_root:unit->int;
 set_root:'p->int->unit;set_owned:'p->int->unit;initial:'p->'h;set_high:'p->'h->unit;
 window:'p->'w option;window_view:'w->(int*int)*int;set_window:'p->int->int->int->int->int->unit;
 low:unit->int;limit:unit->int;new_readonly:int->int->int;snapshot:'h->'s;fork:'p->int->int->'s option->'h;fault:unit->exn;
 allocate:int->int option;copy:int->int->int->unit;release:int->int->unit;
 new_private:int->int->int->int->int->int;set_owned_private:'p->int->int->int->unit}
let rec perform:type p h s w a.(p,h,s,w)operations->(p,h,s,w,a)P.action->a=fun ops->function
|P.Done value->value|P.Fault->raise(ops.fault())
|P.Root(process,next)->perform ops(next(ops.root process))
|P.High(process,next)->perform ops(next(ops.high process))
|P.New_root next->perform ops(next(ops.new_root()))
|P.Set_root(process,root,next)->ops.set_root process root;perform ops next
|P.Set_owned(process,root,next)->ops.set_owned process root;perform ops next
|P.Initial(process,next)->perform ops(next(ops.initial process))
|P.Set_high(process,high,next)->ops.set_high process high;perform ops next
|P.Window(process,next)->perform ops(next(ops.window process))
|P.Window_view(window,next)->perform ops(next(ops.window_view window))
|P.Set_window(process,low,high,delta,cow_low,cow_high,next)->ops.set_window process low high delta cow_low cow_high;perform ops next
|P.Low next->perform ops(next(ops.low()))|P.Limit next->perform ops(next(ops.limit()))
|P.New_readonly(low,high,next)->perform ops(next(ops.new_readonly low high))
|P.Snapshot(high,next)->perform ops(next(ops.snapshot high))
|P.Fork(process,low,high,parent,next)->perform ops(next(ops.fork process low high parent))
|P.Allocate(length,next)->perform ops(next(ops.allocate length))
|P.Copy(destination,source,length,next)->ops.copy destination source length;perform ops next
|P.Release(address,length,next)->ops.release address length;perform ops next
|P.New_private(lo,hi,copy,ro_lo,ro_hi,next)->perform ops(next(ops.new_private lo hi copy ro_lo ro_hi))
|P.Set_owned_private(process,root,copy,length,next)->ops.set_owned_private process root copy length;perform ops next
let ensure ops process=perform ops(P.ensure process)
let cow_child ops ~parent process=perform ops(P.cow_child parent process)
