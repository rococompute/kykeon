(* Frozen Mem orchestration at 3da02e3. Only ref reads/writes and
   existing checked allocator/raw-memory/format primitives are instrumented. *)
exception Fault
let observing=ref true
let events=ref[]
let ordinal=ref 0
let failure=ref None
let hook=ref(fun (_:string)->())
let emit name args=(if !observing then(events:=(name,args):: !events;let current= !ordinal in incr ordinal;if Some current= !failure then raise Fault));!hook name
let remaining:Allocator_policy.range list ref=ref[]
let zeroes:Allocator_policy.range list ref=ref[]
let taken:(int*int)list ref=ref[]
let reserve_mode=ref 0
let allocation_mode=ref 0
let free_in_mode=ref false
let user_region=ref(Some(0,0x1000000))
module Guest=struct
 let user_memory()=emit "user"[];!user_region
 let set_bounds low high=emit "bounds"[low;high]
 let raw_memset start value length=emit "zero"[start;value;length]
end
module Policy=struct
 include Allocator_policy
 let initial low high=emit "initial"[low;high];initial low high
 let round_down address=emit "down"[address];round_down address
 let round_up address=emit "up"[address];round_up address
 let reserve_at low high start length values=emit "reserve"[low;high;start;length;List.length values];
  if !reserve_mode=1 then None else if !reserve_mode=2 then Some(!remaining,!zeroes)else reserve_at low high start length values
 let allocation alignment length values=emit "allocation"[alignment;length;List.length values];
  if !allocation_mode=1 then None else if !allocation_mode=2 then Some 0x345678 else allocation alignment length values
 let reserve_free_in start stop values=emit "free-in"[start;stop;List.length values];
  if !free_in_mode then !remaining,!taken else reserve_free_in start stop values
 let total_free values=emit "total"[List.length values];total_free values
 let release start length values=emit "release"[start;length;List.length values];release start length values
 let runs values=emit "runs"[List.length values];runs values
 let is_free start length values=emit "is-free"[start;length;List.length values];is_free start length values
end
module Printf=struct include Printf
 let sprintf format=ksprintf(fun message->emit "format"[];message)format
end
type range = Policy.range = { start : int; len : int; dirty : bool }

let page = Policy.page
let round_up = Policy.round_up
let round_down = Policy.round_down
let lo = 0x200000
let hi = ref 0
let free : range list ref = ref []

let get_hi()=emit "get-hi"[];!hi
let set_hi value=emit "put-hi"[value];hi:=value;!hook "hi-written"
let get_free()=emit "get-free"[];!free
let set_free values=emit "put-free"[List.length values];free:=values;!hook "free-written"
let init () =
  (match Guest.user_memory () with
  | Some (start, stop) when start <= lo && stop > lo -> set_hi(round_down stop)
  | Some (start, stop) ->
      failwith (Printf.sprintf "solo5 user memory [0x%x, 0x%x) does not cover 0x%x" start stop lo)
  | None -> failwith "no solo5 user memory 'guest': build with a solo5 that has it (0.13.0+hvf.4 or later)");
  set_free(Policy.initial lo(get_hi()));
  Guest.set_bounds lo (get_hi())

let total_free () = Policy.total_free (get_free())
let release start len = set_free(Policy.release start len(get_free()))

let reserve_at start len =
  match Policy.reserve_at lo (get_hi()) start len (get_free()) with
  | None -> false
  | Some (remaining, zeroes) ->
      List.iter (fun r -> Guest.raw_memset r.start 0 r.len) zeroes;
      set_free remaining;
      true

let runs () = Policy.runs (get_free())

let alloc ?(align = page) len =
  match Policy.allocation align len (get_free()) with
  | None -> None
  | Some start -> ignore (reserve_at start (round_up len)); Some start

let is_free start len = Policy.is_free start len (get_free())

let reserve_free_in start stop =
  let remaining, taken = Policy.reserve_free_in start stop (get_free()) in
  set_free remaining;
  taken
