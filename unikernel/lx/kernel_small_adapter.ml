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
let rec unmap_run flatten argument plan effects perform=function
 |P.Unmap_flatten next->let shared=flatten()in unmap_run flatten argument plan effects perform(next shared)
 |P.Unmap_argument(index,next)->let value=argument index in unmap_run flatten argument plan effects perform(next value)
 |P.Unmap_plan(shared,address,length,next)->let value=plan shared address length in unmap_run flatten argument plan effects perform(next value)
 |P.Unmap_effects next->let value=effects()in unmap_run flatten argument plan effects perform(next value)
 |P.Unmap_perform(effects,plan)->perform effects plan
let unmap flatten argument plan effects perform=
 unmap_run flatten argument plan effects perform(P.unmap_start())
let rec flock_run argument lookup=function
 |P.Flock_argument next->let value=argument 0 in flock_run argument lookup(next value)
 |P.Flock_lookup(descriptor,next)->let value=lookup descriptor in flock_run argument lookup(next value)
 |P.Flock_result value->value
let flock argument lookup bad=flock_run argument lookup(P.flock_start bad)
let high_log enabled emit process address stop=P.high_log enabled emit(fun()->())process address stop
