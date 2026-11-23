(* The differential allocator test never reads or writes native memory. *)
let writes : (int * int * int) list ref = ref []
let layout = ref (Some (0x200000, 0x300000))
let user_memory () = !layout
let set_bounds _ _ = ()
let raw_memset addr value len = writes := (addr, value, len) :: !writes
