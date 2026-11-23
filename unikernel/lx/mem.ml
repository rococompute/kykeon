(* Native adapter for the allocator defined and checked in soma/allocator.soma.
   State transitions, range splitting/coalescing, fitting and the zeroing plan
   come from Soma. This adapter retains the existing Guest/C ABI and Mem API. *)
module Policy = Allocator_policy

type range = Policy.range = { start : int; len : int; dirty : bool }

let page = Policy.page
let round_up = Policy.round_up
let round_down = Policy.round_down
let lo = 0x200000
let hi = ref 0
let free : range list ref = ref []

module Runtime=Mem_runtime
module Native=Mem_runtime_adapter
let effects={Native.user_memory=Guest.user_memory;hi=(fun()-> !hi);put_hi=(fun value->hi:=value);
 free=(fun()-> !free);put_free=(fun values->free:=values);initial=Policy.initial;round_down;round_up;
 bounds=Guest.set_bounds;reserve=Policy.reserve_at;zero=(fun range->Guest.raw_memset range.start 0 range.len);
 allocation=Policy.allocation;free_in=Policy.reserve_free_in;
 window_message=(fun start stop low->Printf.sprintf "solo5 user memory [0x%x, 0x%x) does not cover 0x%x"start stop low)}
let init()=Native.unit effects(Runtime.init lo)
let total_free()=Policy.total_free !free
let release start length=free:=Policy.release start length !free
let reserve_at start length=Native.boolean effects(Runtime.reserve_at lo start length(fun result->Runtime.Done(Runtime.Boolean result)))
let runs()=Policy.runs !free
let alloc ?(align=page)length=Native.address effects(Runtime.alloc lo align length)
let is_free start length=Policy.is_free start length !free
let reserve_free_in start stop=Native.pairs effects(Runtime.reserve_free_in start stop)
