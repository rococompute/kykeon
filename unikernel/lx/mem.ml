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

let init () =
  (match Guest.user_memory () with
  | Some (start, stop) when start <= lo && stop > lo -> hi := round_down stop
  | Some (start, stop) ->
      failwith (Printf.sprintf "solo5 user memory [0x%x, 0x%x) does not cover 0x%x" start stop lo)
  | None -> failwith "no solo5 user memory 'guest': build with a solo5 that has it (0.13.0+hvf.4 or later)");
  free := Policy.initial lo !hi;
  Guest.set_bounds lo !hi

let total_free () = Policy.total_free !free
let release start len = free := Policy.release start len !free

let reserve_at start len =
  match Policy.reserve_at lo !hi start len !free with
  | None -> false
  | Some (remaining, zeroes) ->
      List.iter (fun r -> Guest.raw_memset r.start 0 r.len) zeroes;
      free := remaining;
      true

let runs () = Policy.runs !free

let alloc ?(align = page) len =
  match Policy.allocation align len !free with
  | None -> None
  | Some start -> ignore (reserve_at start (round_up len)); Some start

let is_free start len = Policy.is_free start len !free

let reserve_free_in start stop =
  let remaining, taken = Policy.reserve_free_in start stop !free in
  free := remaining;
  taken
