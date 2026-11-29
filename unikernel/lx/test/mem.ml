let round_down value = value land lnot 4095
let round_up value = (value + 4095) land lnot 4095

let allocator : (int option -> int -> int option) ref = ref (fun _ _ -> assert false)
let reserver : (int -> int -> bool) ref = ref (fun _ _ -> assert false)

let releaser : (int -> int -> unit) ref = ref (fun _ _ -> assert false)

let alloc ?align length = !allocator align length
let release start length = !releaser start length
let reserve_at start length = !reserver start length

(* Live bounds for the concrete memory-root host fixture. *)
let lo = 0x1000
let hi = ref 0x9000
