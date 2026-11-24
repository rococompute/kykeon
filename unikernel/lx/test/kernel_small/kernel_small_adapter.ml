(* Native scalar/storage/collection operators and exact returned promises. *)
module P=Kernel_small
let rec sleep_run convert call=function
 |P.Sleep_convert(value,next)->let value=convert value in sleep_run convert call(next value)
 |P.Sleep_call value->call value
let sleep convert call value=sleep_run convert call(P.sleep_start value)
(* Keep the original leaf constructor: tuple field loads must stay at its native
   allocation stage, rather than being projected into an intermediate view. *)
let range_materialize=function P.Shared_range_layout->(fun(offset,size,address)->((offset,size),address))
let ranges lookup key=P.shared_ranges lookup List.map range_materialize key
let rec record_run lookup materialize replace=function
 |P.Record_lookup(node,next)->let found=lookup node in record_run lookup materialize replace(next found)
 |P.Record_materialize(offset,length,address,next)->let value=materialize offset length address in record_run lookup materialize replace(next value)
 |P.Record_replace(node,entries)->replace node entries
let record lookup materialize replace node offset length address=
 record_run lookup materialize replace(P.record_start node offset length address)
let flatten fold ranges=fold(P.flatten_step ranges List.rev_append)[]
(* Keep a single native evaluation frame, as in the original expression.
   Providers are not threaded through later stages: native drops them at the
   final invocation; bytecode keeps its evaluating frame until tail perform. *)
let unmap flatten argument plan effects perform=
 let next=P.unmap_start()in
 let shared=flatten()in
 let P.Unmap_length(index,next)=next shared in
 let length=argument index in
 let P.Unmap_address(index,next)=next length in
 let address=argument index in
 let P.Unmap_plan(shared,address,length,next)=next address in
 let value=plan shared address length in
 let next=next value in
 let value=effects()in
 let P.Unmap_perform(effects,plan)=next value in
 perform effects plan
let flock argument lookup bad=
 let next=P.flock_start bad in
 let descriptor=argument 0 in
 let P.Flock_lookup(descriptor,next)=next descriptor in
 let found=lookup descriptor in
 next found
let high_log enabled emit process address stop=P.high_log enabled emit(fun()->())process address stop
