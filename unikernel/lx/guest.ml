(* Bindings to lx_stubs.c: guest CPU contexts and raw guest memory.
   Addresses and register values are OCaml ints (63-bit, sign-extended), which
   is exact for every address below 4 GiB and for small negative numbers. *)

type ctx = int

exception Fault
let () = Callback.register_exception "lx_fault" Fault
external set_bounds : int -> int -> unit = "lx_set_bounds" [@@noalloc]

external ctx_new : unit -> ctx = "lx_ctx_new"
external ctx_copy : ctx -> ctx = "lx_ctx_copy"
external ctx_free : ctx -> unit = "lx_ctx_free"
external get : ctx -> int -> int = "lx_ctx_get" [@@noalloc]
external set : ctx -> int -> int -> unit = "lx_ctx_set" [@@noalloc]
external enter : ctx -> unit = "lx_enter"

external peek : int -> int -> string = "lx_peek"
external poke_sub : int -> bytes -> int -> int -> unit = "lx_poke"
external memset : int -> int -> int -> unit = "lx_memset"
external memmove : int -> int -> int -> unit = "lx_memmove" [@@noalloc]
external strlen : int -> int -> int = "lx_strlen"
external get_u64 : int -> int = "lx_get_u64"
external set_u64 : int -> int -> unit = "lx_set_u64"
external get_u32 : int -> int = "lx_get_u32"
external set_u32 : int -> int -> unit = "lx_set_u32"
external poke_ba : int -> Cstruct.buffer -> int -> int -> unit = "lx_poke_ba"
external peek_ba : int -> Cstruct.buffer -> int -> int -> unit = "lx_peek_ba"
external sync_icache : unit -> unit = "lx_sync_icache" [@@noalloc]
external image_bounds : unit -> int * int = "lx_image_bounds"
external console_write_sub : bytes -> int -> int -> unit = "lx_console_write" [@@noalloc]

let r_sp = 31 and r_pc = 32 and r_pstate = 33 and r_tpidr = 34
and r_esr = 37 and r_far = 38

let poke addr s = poke_sub addr (Bytes.unsafe_of_string s) 0 (String.length s)
let poke_cstruct addr (c : Cstruct.t) = poke_ba addr c.buffer c.off c.len
let peek_cstruct addr (c : Cstruct.t) = peek_ba addr c.buffer c.off c.len
let console_write s =
  console_write_sub (Bytes.unsafe_of_string s) 0 (String.length s)

let cstring ?(max = 65536) addr =
  if addr = 0 then "" else peek addr (strlen addr max)

(* NULL-terminated array of char* *)
let cstring_array addr =
  if addr = 0 then []
  else
    let rec go i acc =
      let p = get_u64 (addr + (8 * i)) in
      if p = 0 then List.rev acc else go (i + 1) (cstring p :: acc)
    in
    go 0 []

let set_u16 a v =
  let b = Bytes.create 2 in
  Bytes.set_uint16_le b 0 v;
  poke_sub a b 0 2

let get_i32 a =
  let v = get_u32 a in
  if v land 0x8000_0000 <> 0 then v - 0x1_0000_0000 else v
