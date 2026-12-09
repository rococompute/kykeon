(* Guest policy bodies from 4657d2b with fork-window precedence from 094c6b1.
   Current-space/page callbacks,
   raw memory and native byte primitives are supplied by the host test. *)
exception Fault
exception Stop
let observing=ref true
let events=ref []
let ordinal=ref 0
let fault=ref None
let maximum_events=ref 200
let emit name values=if !observing then(events:=(name,values):: !events;let current= !ordinal in incr ordinal;
 if Some current= !fault then raise Fault;if current>= !maximum_events then raise Stop)
type space = { lo : int; hi : int; delta : int; page : int -> int; cow_lo : int; cow_hi : int }

let active:space option ref=ref None
let alternate:space option ref=ref None
let rotating=ref false
let current_space()=emit "current"[];let answer= !active in if !rotating then active:= !alternate;answer
let raw_answer=ref 0
let raw_strlen address maximum=emit "strlen"[address;maximum];match !raw_answer with
 |0->maximum|1->min 3 maximum|2-> -1|3->maximum+1|_->0
let high_base=0x2_0000_0000
let high_top=0x100_0000_0000

(* A fork child owns its private window even where it overlaps a COW range. *)
let is_paged sp a =
  a >= high_base ||
  (sp.cow_lo <= a && a < sp.cow_hi && (a < sp.lo || sp.hi <= a))

let xl sp a =
  if is_paged sp a then sp.page a + (a land 0xfff)
  else if a >= sp.lo && a < sp.hi then a + sp.delta
  else a

let tr a = match current_space () with Some sp -> xl sp a | None -> a

(* the end of the translation run containing [a] *)
let run_end sp a =
  if is_paged sp a then (a lor 0xfff) + 1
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



let memory:(int,int)Hashtbl.t=Hashtbl.create 32
let words64:(int,int)Hashtbl.t=Hashtbl.create 32
let words32:(int,int)Hashtbl.t=Hashtbl.create 32
let after_allocate=ref(fun()->())
let buffers:bytes list ref=ref[]
let arrays:Cstruct.buffer list ref=ref[]
let identify values value=let rec go index=function []->raise Not_found|item::rest->if item==value then index else go(index+1)rest in go 0 values
let buffer_id value=try identify !buffers value with Not_found->let id=List.length !buffers in buffers:= !buffers@[value];id
let array_id value=try identify !arrays value with Not_found->let id=List.length !arrays in arrays:= !arrays@[value];id
(* Initialize fake allocations deterministically; production Bytes.create is
   unchanged. Sparse raw writes touch at most 32 bytes and trace full requests. *)
module Bytes=struct
 include Bytes
 let create count=emit "bytes"[count];if count>8192 then raise Stop;let buffer=create count in Stdlib.Bytes.fill buffer 0 count '\000';ignore(buffer_id buffer);!after_allocate();buffer
 let unsafe_to_string buffer=emit "bytes-string"[buffer_id buffer];unsafe_to_string buffer
 let unsafe_of_string text=emit "string-bytes"[String.length text];let buffer=unsafe_of_string text in ignore(buffer_id buffer);buffer
 let blit_string text start buffer offset count=emit "blit"[String.length text;start;buffer_id buffer;offset;count];blit_string text start buffer offset count
 let set_uint16_le buffer offset value=emit "word16"[buffer_id buffer;offset;value];set_uint16_le buffer offset value
end
let raw_peek address count=emit "peek"[address;count];if count>8192 then raise Stop;
 String.init count(fun offset->Char.chr(Option.value ~default:0(Hashtbl.find_opt memory(address+offset))))
let raw_poke_sub address buffer offset count=emit "poke"[address;buffer_id buffer;offset;count];
 if count>0 then for i=0 to min 32 count-1 do Hashtbl.replace memory(address+i)(Char.code(Stdlib.Bytes.get buffer(offset+i)))done
let raw_memset address value count=emit "memset"[address;value;count];
 if count>0 then for i=0 to min 32 count-1 do Hashtbl.replace memory(address+i)(value land 255)done
let raw_memmove destination source count=emit "memmove"[destination;source;count];
 if count>0 then let values=List.init(min 32 count)(fun index->Option.value ~default:0(Hashtbl.find_opt memory(source+index)))in
 List.iteri(fun index value->Hashtbl.replace memory(destination+index)value)values
let get64_hook:(int->int)option ref=ref None
let raw_get_u64 address=emit "get64"[address];match !get64_hook with Some read->read address|None->Option.value ~default:0(Hashtbl.find_opt words64 address)
let raw_get_u32 address=emit "get32"[address];Option.value ~default:0(Hashtbl.find_opt words32 address)
let raw_set_u64 address value=emit "set64"[address;value];Hashtbl.replace words64 address value
let raw_set_u32 address value=emit "set32"[address;value];Hashtbl.replace words32 address value
let raw_poke_ba address buffer offset count=emit "array-write"[address;array_id buffer;offset;count];
 if count>0 then let data=Cstruct.of_bigarray buffer in for index=0 to min 32 count-1 do Hashtbl.replace memory(address+index)(Cstruct.get_uint8 data(offset+index))done
let raw_peek_ba address buffer offset count=emit "array-read"[address;array_id buffer;offset;count];
 if count>0 then let data=Cstruct.of_bigarray buffer in for index=0 to min 32 count-1 do Cstruct.set_uint8 data(offset+index)(Option.value ~default:0(Hashtbl.find_opt memory(address+index)))done
let console_write_sub buffer offset count=emit "console"[buffer_id buffer;offset;count]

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
