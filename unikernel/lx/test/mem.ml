let round_down value = value land lnot 4095
let round_up value = (value + 4095) land lnot 4095

let allocator : (int option -> int -> int option) ref = ref (fun _ _ -> assert false)
let reserver : (int -> int -> bool) ref = ref (fun _ _ -> assert false)

let alloc ?align length = !allocator align length
let reserve_at start length = !reserver start length
