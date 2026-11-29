type ctx = int
type space = Guest_layout.Layout.space = { lo : int; hi : int; delta : int; page : int -> int; cow_lo : int; cow_hi : int }

(* test fake: no guest memory *)
let poke_sub _ _ _ _ = ()
let poke_cstruct _ _ = ()

(* Only the host ABI test installs instrumented implementations. *)
let abi_memset : (int -> int -> int -> unit) ref = ref (fun _ _ _ -> assert false)
let abi_set_u16 : (int -> int -> unit) ref = ref (fun _ _ -> assert false)
let abi_set_u32 : (int -> int -> unit) ref = ref (fun _ _ -> assert false)
let abi_set_u64 : (int -> int -> unit) ref = ref (fun _ _ -> assert false)
let abi_poke : (int -> string -> unit) ref = ref (fun _ _ -> assert false)
let abi_get_u64 : (int -> int) ref = ref (fun _ -> assert false)
let memset a value n = !abi_memset a value n
let set_u16 a value = !abi_set_u16 a value
let set_u32 a value = !abi_set_u32 a value
let set_u64 a value = !abi_set_u64 a value
let poke a value = !abi_poke a value
let get_u64 a = !abi_get_u64 a

let socket_get_u32 : (int -> int) ref = ref (fun _ -> assert false)
let socket_peek : (int -> int -> string) ref = ref (fun _ _ -> assert false)
let get_u32 a = !socket_get_u32 a
let peek a n = !socket_peek a n

type space_scope = { run : 'a. space option -> (unit -> 'a) -> 'a }
let elf_with_space : space_scope ref = ref {run=(fun _ body -> body ())}
let elf_sync_icache : (unit -> unit) ref = ref (fun () -> assert false)
let with_space space body = (!elf_with_space).run space body
let sync_icache () = !elf_sync_icache ()

(* Instrumented memory-root primitives; never linked into a guest image. *)
exception Fault
let high_base = 0x100000000
let memory_clear : (int -> int -> int -> unit) ref = ref (fun _ _ _ -> assert false)
let memory_copy : (int -> int -> int -> unit) ref = ref (fun _ _ _ -> assert false)
let memory_map : (int -> int -> int -> bool) ref = ref (fun _ _ _ -> assert false)
let memory_unmap : (int -> int -> unit) ref = ref (fun _ _ -> assert false)
let memory_new : (int -> int -> int -> int) ref = ref (fun _ _ _ -> assert false)
let memory_borrow : (int -> int -> int -> int -> int -> int) ref = ref (fun _ _ _ _ _ -> assert false)
let raw_memset a b n = !memory_clear a b n
let raw_memmove a b n = !memory_copy a b n
let space_map root page frame = !memory_map root page frame
let space_unmap root page = !memory_unmap root page
let space_new a b c = !memory_new a b c
let space_new_ro a b c lo hi = !memory_borrow a b c lo hi
