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
external enter_space : ctx -> int -> unit = "lx_enter_space"
external space_new_ro : int -> int -> int -> int -> int -> int = "lx_space_new" "lx_space_new_native"
let space_new lo hi priv = space_new_ro lo hi priv 0 0
external space_free : int -> unit = "lx_space_free"
external space_map : int -> int -> int -> bool = "lx_space_map"
external space_unmap : int -> int -> unit = "lx_space_unmap"

external raw_peek : int -> int -> string = "lx_peek"
external raw_poke_sub : int -> bytes -> int -> int -> unit = "lx_poke"
external raw_memset : int -> int -> int -> unit = "lx_memset"
external raw_memmove : int -> int -> int -> unit = "lx_memmove" [@@noalloc]
external raw_strlen : int -> int -> int = "lx_strlen"
external raw_get_u64 : int -> int = "lx_get_u64"
external raw_set_u64 : int -> int -> unit = "lx_set_u64"
external raw_get_u32 : int -> int = "lx_get_u32"
external raw_set_u32 : int -> int -> unit = "lx_set_u32"
external raw_poke_ba : int -> Cstruct.buffer -> int -> int -> unit = "lx_poke_ba"
external raw_peek_ba : int -> Cstruct.buffer -> int -> int -> unit = "lx_peek_ba"
external sync_icache : unit -> unit = "lx_sync_icache" [@@noalloc]
external image_bounds : unit -> int * int = "lx_image_bounds"
external user_memory : unit -> (int * int) option = "lx_user_memory"
external console_write_sub : bytes -> int -> int -> unit = "lx_console_write" [@@noalloc]

(* Address translation for processes with a private address space (see
   lx_space_new).  [lo, hi) of the process lives at [lo + delta, ...), and
   addresses from [high_base] up are demand-paged: [page va] returns the
   frame holding va's page (mapping one if va is reserved) or raises Fault.
   The current process travels with Lwt's implicit storage, so a system call
   that blocks and resumes later still reads and writes the right process. *)
type space = { lo : int; hi : int; delta : int; page : int -> int; cow_lo : int; cow_hi : int }
(* [cow_lo, cow_hi): a fork child's copy-on-write view of guest memory;
   [page] gives the child's own copy of a page (copying it on first use) *)

let high_base = 0x2_0000_0000 (* 8 GiB: above RAM and solo5's MMIO window *)
let high_top = 0x100_0000_0000 (* 1 TiB: VA_BITS = 40 *)

[@@@alert "-deprecated"]
let space_key : space Lwt.key = Lwt.new_key ()
let with_space sp f = Lwt.with_value space_key sp f
let current_space () = Lwt.get space_key
[@@@alert "+deprecated"]

let xl sp a =
  if a >= high_base || (a >= sp.cow_lo && a < sp.cow_hi) then sp.page a + (a land 0xfff)
  else if a >= sp.lo && a < sp.hi then a + sp.delta
  else a

let tr a = match current_space () with Some sp -> xl sp a | None -> a

(* the end of the translation run containing [a] *)
let run_end sp a =
  if a >= high_base || (a >= sp.cow_lo && a < sp.cow_hi) then (a lor 0xfff) + 1
  else List.fold_left (fun acc b -> if b > a && b < acc then b else acc) high_base [ sp.lo; sp.hi; sp.cow_lo; sp.cow_hi ]

(* apply [f phys off len] to the translated pieces of [a, a+len) *)
let pieces a len f =
  match current_space () with
  | None -> f a 0 len
  | Some sp ->
      let stop = a + len in
      let rec go s =
        if s < stop then begin
          let e = min stop (run_end sp s) in
          f (xl sp s) (s - a) (e - s);
          go e
        end
      in
      go a

let peek a len =
  if len <= 0 then ""
  else
    match current_space () with
    | None -> raw_peek a len
    | Some _ ->
        let b = Bytes.create len in
        pieces a len (fun x off l -> Bytes.blit_string (raw_peek x l) 0 b off l);
        Bytes.unsafe_to_string b

let poke_sub a b o len = if len > 0 then pieces a len (fun x off l -> raw_poke_sub x b (o + off) l)
let memset a v len = if len > 0 then pieces a len (fun x _ l -> raw_memset x v l)
let memmove d s len = raw_memmove (tr d) (tr s) len
let strlen a max =
  match current_space () with
  | None -> raw_strlen a max
  | Some sp ->
      let rec go a acc rem =
        let chunk = min rem (run_end sp a - a) in
        let n = raw_strlen (xl sp a) chunk in
        if n < chunk || chunk >= rem then acc + n else go (a + chunk) (acc + chunk) (rem - chunk)
      in
      go a 0 max
let get_u64 a = raw_get_u64 (tr a)
let set_u64 a v = raw_set_u64 (tr a) v
let get_u32 a = raw_get_u32 (tr a)
let set_u32 a v = raw_set_u32 (tr a) v
let poke_ba a buf o len = if len > 0 then pieces a len (fun x off l -> raw_poke_ba x buf (o + off) l)
let peek_ba a buf o len = if len > 0 then pieces a len (fun x off l -> raw_peek_ba x buf (o + off) l)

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
