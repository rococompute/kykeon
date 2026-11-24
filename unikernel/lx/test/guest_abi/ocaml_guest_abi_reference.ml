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

module Policy=Guest_memory
let native:space Policy.intrinsics={Policy.current=current_space;native_lo=(fun sp->sp.lo);native_hi=(fun sp->sp.hi);
 native_delta=(fun sp->sp.delta);native_cow_lo=(fun sp->sp.cow_lo);native_cow_hi=(fun sp->sp.cow_hi);native_page=(fun sp address->sp.page address)}
let length_primitive=raw_strlen
let xl sp address=Policy.xl native sp address
let tr address=Policy.tr native address
let run_end sp address=Policy.run_end native sp address
let pieces address length callback=Policy.run_pieces native length_primitive address length callback

let storage={Policy.bytes=Bytes.create;bytes_string=Bytes.unsafe_to_string;string_bytes=Bytes.unsafe_of_string;
 blit=(fun text buffer offset count->Bytes.blit_string text 0 buffer offset count);word16=(fun buffer value->Bytes.set_uint16_le buffer 0 value);
 peek_bytes=raw_peek;poke_bytes=raw_poke_sub;fill_bytes=raw_memset;move=raw_memmove;array_write=raw_poke_ba;array_read=raw_peek_ba;
 get64=raw_get_u64;get32=raw_get_u32;set64=raw_set_u64;set32=raw_set_u32;
 console=(fun buffer count->console_write_sub buffer 0 count);raw_strlen}
let done_unit()=Policy.Finish Policy.Unit
let done_text value=Policy.Finish(Policy.Text value)
let done_texts values=Policy.Finish(Policy.Texts values)
let peek address count=Policy.run_text native storage(Policy.peek native address count done_text)
let poke_sub address buffer offset count=Policy.run_unit native storage(Policy.poke_sub address buffer offset count done_unit)
let memset address value count=Policy.run_unit native storage(Policy.memset address value count done_unit)
let memmove destination source count=raw_memmove(tr destination)(tr source)count
let strlen address maximum=Policy.run_strlen native length_primitive address maximum
let get_u64 address=raw_get_u64(tr address)
let get_u32 address=raw_get_u32(tr address)
let set_u64 address value=raw_set_u64(tr address)value
let set_u32 address value=raw_set_u32(tr address)value
let poke_ba address buffer offset count=Policy.run_unit native storage(Policy.poke_ba address buffer offset count done_unit)
let peek_ba address buffer offset count=Policy.run_unit native storage(Policy.peek_ba address buffer offset count done_unit)

let r_sp = 31 and r_pc = 32 and r_pstate = 33 and r_tpidr = 34
and r_esr = 37 and r_far = 38

let poke address text=Policy.run_unit native storage(Policy.poke String.length address text done_unit)
let poke_cstruct address(c:Cstruct.t)=poke_ba address c.buffer c.off c.len
let peek_cstruct address(c:Cstruct.t)=peek_ba address c.buffer c.off c.len
let console_write text=Policy.run_unit native storage(Policy.console_write String.length text done_unit)
let cstring ?(max=65536)address=Policy.run_text native storage(Policy.cstring native max address done_text)
let cstring_array address=Policy.run_texts native storage(Policy.cstring_array address done_texts)
let set_u16 address value=Policy.run_unit native storage(Policy.set_u16 address value done_unit)
let get_i32 address=Policy.signed32(get_u32 address)
