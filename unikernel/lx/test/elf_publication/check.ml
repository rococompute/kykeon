module A(X:module type of Before)=struct end
module B(X:module type of After)=struct end
module AB=A(After)
module BA=B(Before)
let require name value=if not value then failwith name
let[@inline never] allocated make=
 Gc.full_major();let start=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(make()))done;
 Gc.allocated_bytes()-.start
let allocation label old fresh=
 let a=allocated old and b=allocated fresh in
 Printf.printf "%s allocation %.0f/%.0f B\n%!" label a b;require label(a=b)
let memory data=Vfs.mk(Vfs.File{data=Vfs.Mem{b=Bytes.of_string data;size=String.length data}})0o755
let executable()=
 let bytes=Bytes.make 120 '\000'in
 Bytes.blit_string "\127ELF" 0 bytes 0 4;Bytes.set bytes 4 '\002';
 Bytes.set_uint16_le bytes 16 2;Bytes.set_uint16_le bytes 18 183;
 Bytes.set_int64_le bytes 24 0x400000L;Bytes.set_int64_le bytes 32 64L;
 Bytes.set_uint16_le bytes 54 56;Bytes.set_uint16_le bytes 56 1;
 Bytes.set_int32_le bytes 64 1l;Bytes.set_int32_le bytes 68 7l;
 Bytes.set_int64_le bytes 80 0x400000L;Bytes.set_int64_le bytes 104 4096L;
 memory(Bytes.unsafe_to_string bytes)
let root_memory=executable()
let empty=memory ""
let headers=[{Before.typ=Before.pt_load;flags=7;off=0;vaddr=0x400000;filesz=0;memsz=4096}]
let shared=Some{Guest.lo=0x400000;hi=0x401000;delta=0;page=Fun.id;cow_lo=0;cow_hi=0}
let claim ~ino:_ _=`Shared shared
let resolve _=None
let image:Before.image={entry=1;prog_entry=2;phdr=3;phnum=4;interp_base=5;brk=6;maps=[];fixed=[]}
let capture f=try `Value(f())with e->`Error e
let result f=match Lwt.state(f())with Lwt.Return v->v|Lwt.Sleep->failwith"pending memory operation"|Lwt.Fail e->raise e
let weak_partial partial=
 let weak=Weak.create 1 and kept=ref None in
 let[@inline never] create()=
  let owner=Bytes.make 1048576 'x'in Weak.set weak 0(Some owner);
  let claim ~ino:_ _=require"original claim owner"(Bytes.length owner=1048576);`Fresh in
  kept:=Some(partial claim)
 in
 create();Gc.full_major();Gc.full_major();let live=Weak.check weak 0 in
 let[@inline never] invoke()=match !kept with Some f->ignore(f [])|None->assert false in
 invoke();kept:=None;Gc.full_major();Gc.full_major();live,Weak.check weak 0
let ()=
 Guest.elf_with_space:={Guest.run=(fun _ body->body())};Guest.elf_sync_icache:=(fun()->());
 Guest.abi_memset:=(fun _ _ _->());Mem.reserver:=(fun _ _->true);
 Guest.abi_poke:=(fun _ _->());Guest.abi_set_u64:=(fun _ _->());
 let random=Bytes.make 16 'x' |> Bytes.unsafe_to_string in
 Mirage_crypto_rng.provider:=(fun _->random);Mem.allocator:=(fun _ _->Some 0x800000);
 require"scalar original objects"(Before.u16==After.u16 && Before.u32==After.u32 && Before.u64==After.u64);
 require"scalar values"((Before.pt_load,Before.pt_interp,Before.pt_phdr,Before.hwcap,Before.stack_size)=
  (After.pt_load,After.pt_interp,After.pt_phdr,After.hwcap,After.stack_size));
 let old=result(fun()->Before.parse root_memory)and fresh=result(fun()->After.parse root_memory)in
 require"complete parse result"(old=fresh);
 require"complete load result"(result(fun()->Before.load ~resolve root_memory)=result(fun()->After.load ~resolve root_memory));
 let before=weak_partial(fun claim->Before.map_segments ~claim empty 2 0)
 and after=weak_partial(fun claim->After.map_segments ~claim empty 2 0)in
 require"natural partial claim owner windows"(before=after && fst before && not(snd before));
 allocation"u32"(fun()->Before.u32 "abcdefgh" 0)(fun()->After.u32 "abcdefgh" 0);
 allocation"head"(fun()->Before.head root_memory 120)(fun()->After.head root_memory 120);
 allocation"parse"(fun()->Before.parse root_memory)(fun()->After.parse root_memory);
 allocation"map shared"(fun()->Before.map_segments ~claim empty 2 0 headers)(fun()->After.map_segments ~claim empty 2 0 headers);
 allocation"map optional partial"(fun()->Before.map_segments ~claim empty 2 0)(fun()->After.map_segments ~claim empty 2 0);
 allocation"map default"(fun()->Before.map_segments empty 2 0 headers)(fun()->After.map_segments empty 2 0 headers);
 allocation"load"(fun()->Before.load ~resolve root_memory)(fun()->After.load ~resolve root_memory);
 allocation"load optional partial"(fun()->Before.load ~resolve)(fun()->After.load ~resolve);
 allocation"setup stack"(fun()->Before.setup_stack image ~argv:["program"]~envp:[]~execfn:"program")
  (fun()->After.setup_stack image ~argv:["program"]~envp:[]~execfn:"program");
 allocation"Bad"(fun()->Before.Bad "payload")(fun()->After.Bad "payload");
 allocation"failed parse"(fun()->Before.parse empty)(fun()->After.parse empty);
 allocation"facade initialization"(fun()->let module M=Before_build.Make()in M.head)
  (fun()->let module M=After_build.Make()in M.head);
 print_endline"PASS: complete ELF facade API, results, aliases, natural partial owner lifetime and exact allocation."
