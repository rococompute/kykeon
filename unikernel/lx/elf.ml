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

type phdr = Elf_segments.phdr = { typ : int; flags : int; off : int; vaddr : int; filesz : int; memsz : int }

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
  Elf_segments_adapter.map_segments_with {
    Elf_segments_adapter.round_down=Mem.round_down;round_up=Mem.round_up;
    allocate=(fun alignment length->Mem.alloc ~align:alignment length);
    inode=(fun node->node.Vfs.ino);
    claim=(fun ino ranges->match claim ~ino ranges with
      |`Fresh->Elf_segments.Claim_fresh|`Shared space->Elf_segments.Claim_shared space
      |`Private space->Elf_segments.Claim_private space);
    reserve=Mem.reserve_at;with_space=(fun space body->Guest.with_space space body);
    pread=Vfs.pread_guest;memset=Guest.memset;
    format_range=(fun start stop->Printf.sprintf "segment 0x%x-0x%x outside guest memory"start stop);
  }(fun message->Bad message)node etype phoff ph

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

(* Initial-stack policy is checked Source; scalar/memory operations stay native. *)
let hwcap = Elf_stack.hwcap
let stack_size = Elf_stack.stack_size
let setup_stack img ~argv ~envp ~execfn =
  Elf_stack_adapter.setup_stack_with {
    Elf_stack_adapter.allocate=(fun length->Mem.alloc length);poke=Guest.poke;
    random=(fun length->Mirage_crypto_rng.generate length);word=Guest.set_u64;length=String.length;
    image=(fun image field->match field with
      |Elf_stack.Image_phdr->image.phdr|Elf_stack.Image_phnum->image.phnum
      |Elf_stack.Image_interp->image.interp_base|Elf_stack.Image_entry->image.prog_entry);
  }(fun message->Bad message)img argv envp execfn
