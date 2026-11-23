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

let head node length =
  Elf_header_adapter.head_with {
    Elf_header_adapter.inspect=(fun node->match node.Vfs.kind with
      |File{data=Disk{off;size}}->Elf_header.Back_disk(off,size)
      |File{data=Mem{b;size}}->Elf_header.Back_memory(b,size)
      |_->Elf_header.Back_other);
    disk=(fun()-> !Vfs.disk);read=Blk.read_string;memory=Bytes.sub_string;
  }(fun message->Bad message)node length

type phdr = Elf_segments.phdr = { typ : int; flags : int; off : int; vaddr : int; filesz : int; memsz : int }

let parse node =
  Elf_header_adapter.parse_with {
    Elf_header_adapter.head;length=String.length;sub=String.sub;
    byte=(fun text offset->Char.code text.[offset]);u16;u32;u64;
    header=(fun typ flags off vaddr filesz memsz->{typ;flags;off;vaddr;filesz;memsz});
  }(fun message->Bad message)node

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
  Elf_load_adapter.load_with {
    Elf_load_adapter.parse;
    map_main=(fun node etype offset headers->map_segments ?claim node etype offset headers);
    map_interpreter=(fun node etype offset headers->map_segments node etype offset headers);
    field=(fun header field->match field with
      |Elf_load.Header_type->header.typ|Elf_load.Header_flags->header.flags
      |Elf_load.Header_offset->header.off|Elf_load.Header_filesz->header.filesz);
    range=(fun start length writable->start,length,writable);
    head;sub=String.sub;resolve;sync=Guest.sync_icache;
    image=(fun image->{entry=image.Elf_load.image_entry;prog_entry=image.image_prog_entry;
      phdr=image.image_phdr;phnum=image.image_phnum;interp_base=image.image_interp_base;
      brk=image.image_break;maps=image.image_maps;fixed=image.image_fixed});
  }(fun message->Bad message)node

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
