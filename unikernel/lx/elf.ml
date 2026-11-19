(* Load a Linux/aarch64 ELF (ET_EXEC or ET_DYN, optionally with a PT_INTERP)
   into guest memory and build the initial process stack. *)

open Lwt.Infix

type image = {
  entry : int; (* where to start: the interpreter's entry if any *)
  prog_entry : int; (* AT_ENTRY *)
  phdr : int;
  phnum : int;
  interp_base : int;
  brk : int; (* end of the highest segment *)
  maps : (int * int) list; (* relocatable mappings, owned by the process *)
  fixed : (int * int * bool) list; (* an ET_EXEC's segments: start, len, writable *)
}

(* Where a fixed-address (ET_EXEC) image goes, decided by the kernel:
   `Fresh: the ranges are free, map it normally; `Shared: another process
   runs the same file at these addresses and the current process has a
   private address space for the writable segments (Guest.with_space), so
   only those are (re)loaded; the read-only ones are shared as they are.
   `Private: the whole image is in the process's private address space
   (another program occupies its addresses), so every segment is loaded. *)
type claim =
  ino:int -> (int * int * bool) list -> [ `Fresh | `Shared of Guest.space option | `Private of Guest.space option ]

exception Bad of string

let u16 s o = String.get_uint16_le s o
let u32 s o = Int32.to_int (String.get_int32_le s o) land 0xffffffff
let u64 s o = Int64.to_int (String.get_int64_le s o)

let head node len =
  match node.Vfs.kind with
  | File { data = Disk { off; size } } -> (
      match !Vfs.disk with
      | Some d -> Blk.read_string d off (min len size)
      | None -> Lwt.fail (Bad "no disk"))
  | File { data = Mem { b; size } } -> Lwt.return (Bytes.sub_string b 0 (min len size))
  | _ -> Lwt.fail (Bad "not a file")

type phdr = { typ : int; flags : int; off : int; vaddr : int; filesz : int; memsz : int }

let parse node =
  head node 4096 >>= fun h ->
  if String.length h < 64 || String.sub h 0 4 <> "\127ELF" then Lwt.fail (Bad "not an ELF file")
  else if h.[4] <> '\002' || u16 h 18 <> 183 then Lwt.fail (Bad "not ELF64 aarch64")
  else
    let etype = u16 h 16 and entry = u64 h 24 and phoff = u64 h 32 in
    let phentsize = u16 h 54 and phnum = u16 h 56 in
    (if phoff + (phnum * phentsize) <= String.length h then Lwt.return h
     else head node (phoff + (phnum * phentsize)))
    >|= fun h ->
    let ph =
      List.init phnum (fun i ->
          let o = phoff + (i * phentsize) in
          { typ = u32 h o; flags = u32 h (o + 4); off = u64 h (o + 8); vaddr = u64 h (o + 16);
            filesz = u64 h (o + 32); memsz = u64 h (o + 40) })
    in
    (etype, entry, phoff, phnum, ph)

let pt_load = 1 and pt_interp = 3 and pt_phdr = 6

(* Map the PT_LOAD segments; returns (bias, phdr address, maps, brk). *)
let map_segments ?(claim : claim = fun ~ino:_ _ -> `Fresh) node etype phoff ph =
  let loads = List.filter (fun p -> p.typ = pt_load) ph in
  if loads = [] then Lwt.fail (Bad "no PT_LOAD")
  else
    let lo = List.fold_left (fun a p -> min a (Mem.round_down p.vaddr)) max_int loads in
    let hi = List.fold_left (fun a p -> max a (Mem.round_up (p.vaddr + p.memsz))) 0 loads in
    let bias =
      if etype = 3 (* ET_DYN *) then
        match Mem.alloc ~align:0x10000 (hi - lo) with
        | Some base -> base - lo
        | None -> raise (Bad "out of memory for ET_DYN image")
      else 0
    in
    let ranges =
      List.map (fun p -> (Mem.round_down (p.vaddr + bias), Mem.round_up (p.vaddr + bias + p.memsz), p)) loads
    in
    let how =
      if etype = 3 then `Fresh
      else claim ~ino:node.Vfs.ino (List.map (fun (s, e, p) -> (s, e - s, p.flags land 2 <> 0)) ranges)
    in
    (* reserve everything before copying, so that a page shared by two
       segments is not zeroed after the first one is copied *)
    let fresh, all, space =
      match how with `Fresh -> (true, true, None) | `Shared sp -> (false, false, sp) | `Private sp -> (false, true, sp)
    in
    if etype <> 3 && fresh then
      List.iter
        (fun (s, e, _) ->
          if not (Mem.reserve_at s (e - s)) then
            raise (Bad (Printf.sprintf "segment 0x%x-0x%x outside guest memory" s e)))
        ranges;
    let maps = List.map (fun (s, e, _) -> (s, e - s)) ranges in
    Guest.with_space space (fun () ->
        Lwt_list.iter_s
          (fun p ->
            if (not all) && p.flags land 2 = 0 then Lwt.return_unit
            else
              Vfs.pread_guest node p.off (p.vaddr + bias) p.filesz >|= fun _ ->
              if (not fresh) && p.memsz > p.filesz then Guest.memset (p.vaddr + bias + p.filesz) 0 (p.memsz - p.filesz))
          loads)
    >|= fun () ->
    let phdr =
      match List.find_opt (fun p -> p.typ = pt_phdr) ph with
      | Some p -> p.vaddr + bias
      | None -> (
          match List.find_opt (fun p -> p.off <= phoff && phoff < p.off + p.filesz) loads with
          | Some p -> p.vaddr + bias + (phoff - p.off)
          | None -> 0)
    in
    (bias, phdr, maps, hi + bias)

let load ?claim ~resolve node =
  parse node >>= fun (etype, entry, phoff, phnum, ph) ->
  map_segments ?claim node etype phoff ph >>= fun (bias, phdr, maps, brk) ->
  let fixed, maps =
    if etype = 3 then ([], maps)
    else
      let loads = List.filter (fun p -> p.typ = pt_load) ph in
      (List.map2 (fun (s, l) p -> (s, l, p.flags land 2 <> 0)) maps loads, [])
  in
  match List.find_opt (fun p -> p.typ = pt_interp) ph with
  | None ->
      Guest.sync_icache ();
      Lwt.return
        { entry = entry + bias; prog_entry = entry + bias; phdr; phnum; interp_base = 0; brk; maps; fixed }
  | Some ip ->
      head node (ip.off + ip.filesz) >>= fun h ->
      let path = String.sub h ip.off (ip.filesz - 1) in
      (match resolve path with
      | Some n -> Lwt.return n
      | None -> Lwt.fail (Bad ("interpreter not found: " ^ path)))
      >>= fun inode ->
      parse inode >>= fun (_, ientry, iphoff, _, iph) ->
      map_segments inode 3 iphoff iph >|= fun (ibias, _, imaps, _) ->
      Guest.sync_icache ();
      { entry = ientry + ibias; prog_entry = entry + bias; phdr; phnum;
        interp_base = ibias; brk; maps = maps @ imaps; fixed }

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
  let argv_a = List.map push_str argv in
  let envp_a = List.map push_str envp in
  let auxv =
    [ (3, img.phdr); (4, 56); (5, img.phnum); (6, 4096); (7, img.interp_base); (8, 0);
      (9, img.prog_entry); (11, 1000); (12, 1000); (13, 1000); (14, 1000); (16, hwcap);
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
