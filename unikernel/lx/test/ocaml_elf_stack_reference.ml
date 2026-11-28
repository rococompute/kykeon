(* Original stack body, with individual memory/RNG/scalar-field tracing. *)
exception Bad of string
exception Fault of string
type image={mutable phdr:int;mutable phnum:int;mutable interp_base:int;mutable prog_entry:int}
let events=ref []
let serial=ref 0
let fault=ref None
let bytes:(int,int)Hashtbl.t=Hashtbl.create 128
let words:(int,int)Hashtbl.t=Hashtbl.create 128
let allocation=ref(Some 0x100000)
let rng=ref "0123456789abcdef"
let random_calls=ref 0
let mutate=ref false
let current_image:image option ref=ref None
let emit name args text=events:=(name,args,text)::!events;let index= !serial in incr serial;if !fault=Some index then raise(Fault name)
let reset ?at ?(base=Some 0x100000) ?(random="0123456789abcdef") ?(changing=false) image=
 events:=[];serial:=0;fault:=at;Hashtbl.reset bytes;Hashtbl.reset words;allocation:=base;rng:=random;random_calls:=0;mutate:=changing;current_image:=Some image
let change()=if !mutate then Option.iter(fun image->image.phdr<-image.phdr+1;image.phnum<-image.phnum+3;image.interp_base<-image.interp_base-1;image.prog_entry<-image.prog_entry+7)!current_image
let image_field image field=
 let tag,value=match field with Elf_stack.Image_phdr->0,image.phdr|Elf_stack.Image_phnum->1,image.phnum|Elf_stack.Image_interp->2,image.interp_base|Elf_stack.Image_entry->3,image.prog_entry in
 emit "image"[tag;value]"";change();value
module String=struct include String
 let length text=emit "length"[]text;String.length text
end
module Mem=struct
 let alloc length=emit "allocate"[length]""; !allocation
end
module Guest=struct
 let poke address text=emit "poke"[address]text;
  for i=0 to min 16(Stdlib.String.length text)-1 do Hashtbl.replace bytes(address+i)(Char.code text.[i])done;
  change();emit "poked"[address;Stdlib.String.length text]""
 let set_u64 address value=emit "word"[address;value]"";Hashtbl.replace words address value;emit "worded"[address]""
end
module Mirage_crypto_rng=struct
 let generate length=emit "random"[length]"";incr random_calls; !rng
end
(* aarch64 HWCAP bits for an Apple M-series core. *)
let hwcap =
  let b n = 1 lsl n in
  b 0 (* fp *) lor b 1 (* asimd *) lor b 3 (* aes *) lor b 4 (* pmull *) lor b 5 (* sha1 *)
  lor b 6 (* sha2 *) lor b 7 (* crc32 *) lor b 8 (* atomics *) lor b 9 (* fphp *)
  lor b 10 (* asimdhp *) lor b 11 (* cpuid *) lor b 12 (* asimdrdm *) lor b 13 (* jscvt *)
  lor b 14 (* fcma *) lor b 15 (* lrcpc *) lor b 16 (* dcpop *) lor b 17 (* sha3 *)
  lor b 20 (* asimddp *) lor b 21 (* sha512 *) lor b 23 (* asimdfhm *) lor b 24 (* dit *)
  lor b 25 (* uscat *) lor b 26 (* ilrcpc *) lor b 27 (* flagm *) lor b 28 (* ssbs *)
  lor b 29 (* sb *)

let stack_size = 8 * 1024 * 1024

(* Build argv/envp/auxv on a fresh stack; returns (sp, stack mapping). *)
let setup_stack img ~argv ~envp ~execfn =
  let base =
    match Mem.alloc stack_size with Some b -> b | None -> raise (Bad "out of memory for stack")
  in
  let top = base + stack_size in
  let p = ref top in
  let push_bytes s =
    p := !p - String.length s;
    Guest.poke !p s;
    !p
  in
  let push_str s = push_bytes (s ^ "\000") in
  let execfn_a = push_str execfn in
  let platform_a = push_str "aarch64" in
  let random_a = push_bytes (Mirage_crypto_rng.generate 16) in
  let envp_a = List.rev (List.map push_str (List.rev envp)) in
  let argv_a = List.rev (List.map push_str (List.rev argv)) in
  let auxv =
    [ (3, (image_field img Elf_stack.Image_phdr)); (4, 56); (5, (image_field img Elf_stack.Image_phnum)); (6, 4096); (7, (image_field img Elf_stack.Image_interp)); (8, 0);
      (9, (image_field img Elf_stack.Image_entry)); (11, 1000); (12, 1000); (13, 1000); (14, 1000); (16, hwcap);
      (17, 100); (23, 0); (25, random_a); (26, 0); (31, execfn_a); (15, platform_a);
      (51, 5120); (0, 0) ]
  in
  let words =
    (List.length argv :: argv_a) @ [ 0 ] @ envp_a @ [ 0 ]
    @ List.concat_map (fun (k, v) -> [ k; v ]) auxv
  in
  let n = List.length words in
  p := (!p - (8 * n)) land lnot 15;
  List.iteri (fun i w -> Guest.set_u64 (!p + (8 * i)) w) words;
  (!p, (base, stack_size))
