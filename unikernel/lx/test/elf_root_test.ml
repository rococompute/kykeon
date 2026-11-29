module Frozen = Ocaml_elf_root_reference

let expect label expected actual =
  if expected <> actual then failwith ("ELF root: " ^ label)

let error = function
  | Elf.Bad message as error ->
      let slot = Printexc.exn_slot_name error in
      if slot <> "Elf.Bad" then failwith ("ELF root: unexpected exception slot " ^ slot);
      "Bad:" ^ message
  | Frozen.Bad message -> "Bad:" ^ message
  | error -> Printexc.to_string error

let state value =
  match Lwt.state value with
  | Lwt.Return value -> `Return value
  | Lwt.Fail fault -> `Fail (error fault)
  | Lwt.Sleep -> `Sleep

let promise invoke =
  match invoke () with
  | value -> `Promise (state value)
  | exception fault -> `Throw (error fault)

let memory contents =
  Vfs.mk (Vfs.File {data=Vfs.Mem {b=Bytes.of_string contents; size=String.length contents}}) 0o755

let disk_head head should_cancel =
  let events = ref [] in
  let ready, wake = Lwt.task () in
  Lwt.on_cancel ready (fun () -> events := (0,0) :: !events);
  Vfs.disk := Some {Blk.size=8192; read=(fun offset length ->
    events := (offset,length) :: !events; ready)};
  let node = Vfs.mk (Vfs.File {data=Vfs.Disk {off=123; size=5}}) 0o755 in
  let result = head node 30 in
  let initial = state result and prefix = !events in
  let payload = Bytes.to_string (Bytes.of_string "entry") in
  if should_cancel then Lwt.cancel result else Lwt.wakeup wake payload;
  let alias = match Lwt.state result with Lwt.Return text -> text == payload | _ -> false in
  Vfs.disk := None;
  initial,prefix,state result,!events,alias,result == ready

let map map_segments shared =
  let events = ref [] in
  let trace event = events := event :: !events in
  Mem.allocator := (fun _ _ -> failwith "unexpected allocation");
  Mem.reserver := (fun lo length -> trace ("reserve",lo,length); true);
  Guest.abi_memset := (fun address value bytes -> trace ("memset",address,value + bytes));
  let space = Some {Guest.lo=0x400000; hi=0x401000; delta=0; page=Fun.id; cow_lo=0; cow_hi=0} in
  Guest.elf_with_space := {Guest.run=(fun actual body ->
    trace ("space",(if actual == space then 1 else 0),0);
    body ())};
  let node = memory "" in
  let headers = [{Elf.typ=Elf.pt_load; flags=7; off=0; vaddr=0x400000; filesz=0; memsz=4096}] in
  let claim ~ino ranges =
    expect "claim inode" node.ino ino;
    List.iter (fun (start,length,_) -> trace ("claim",start,length)) ranges;
    if shared then `Shared space else `Fresh in
  let before = !events in
  let pending = map_segments ~claim node 2 0 in
  expect "no call before final argument" before !events;
  let observed = promise (fun () -> pending headers) in
  observed,List.rev !events

let executable () =
  let bytes = Bytes.make 120 '\000' in
  Bytes.blit_string "\127ELF" 0 bytes 0 4;
  Bytes.set bytes 4 '\002';
  Bytes.set_uint16_le bytes 16 2;
  Bytes.set_uint16_le bytes 18 183;
  Bytes.set_int64_le bytes 24 0x400000L;
  Bytes.set_int64_le bytes 32 64L;
  Bytes.set_uint16_le bytes 54 56;
  Bytes.set_uint16_le bytes 56 1;
  Bytes.set_int32_le bytes 64 1l;
  Bytes.set_int32_le bytes 68 7l;
  Bytes.set_int64_le bytes 80 0x400000L;
  Bytes.set_int64_le bytes 104 4096L;
  memory (Bytes.unsafe_to_string bytes)

let load route =
  let events = ref [] in
  let record event = events := event :: !events in
  Mem.allocator := (fun _ _ -> failwith "unexpected allocation");
  Mem.reserver := (fun start length -> record ("reserve",start,length); true);
  Guest.abi_memset := (fun start data length -> record ("zero",start,data + length));
  Guest.elf_sync_icache := (fun () -> record ("sync",0,0));
  let observed = promise (fun () -> route ~resolve:(fun _ -> failwith "unexpected interpreter") (executable ())) in
  begin match observed with
  | `Promise (`Return (image : Elf.image)) -> expect "loaded entry" 0x400000 image.entry
  | `Promise `Sleep -> failwith "ELF root: in-memory load stayed pending"
  | `Promise (`Fail fault) | `Throw fault -> failwith ("ELF root: live image failed: " ^ fault)
  end;
  observed,List.rev !events

let stack setup image =
  let events = ref [] in
  let record event = events := event :: !events in
  let randomness = Bytes.to_string (Bytes.make 16 'x') in
  Mem.allocator := (fun align length ->
    expect "stack allocator default alignment" None align;
    record (`Allocate length);
    Some 0x800000);
  Mirage_crypto_rng.provider := (fun count -> record (`Random count); randomness);
  Guest.abi_poke := (fun address text -> record (`Poke (address,text,text == randomness)));
  Guest.abi_set_u64 := (fun address word -> record (`Word (address,word)));
  let result = setup image ~argv:["program";"argument"] ~envp:["NAME=value"] ~execfn:"program" in
  result,List.rev !events

let () =
  expect "scalar reader pointers" (true,true,true)
    (Elf.u16 == Elf_layout.u16,Elf.u32 == Elf_layout.u32,Elf.u64 == Elf_layout.u64);
  List.iter (fun cancel ->
    expect "disk phases, bytes and pointer" (disk_head Frozen.head cancel) (disk_head Elf.head cancel))
    [false;true];
  let short = memory "not an ELF" in
  expect "root ELF parse faults" (promise (fun () -> Frozen.parse short)) (promise (fun () -> Elf.parse short));
  expect "root load faults" (promise (fun () -> Frozen.load ~resolve:(fun _ -> None) short))
    (promise (fun () -> Elf.load ~resolve:(fun _ -> None) short));
  List.iter (fun shared ->
    expect "claim, range write, borrowed space and reservation trace"
      (map (fun ~claim -> Frozen.map_segments ~claim) shared)
      (map (fun ~claim -> Elf.map_segments ~claim) shared)) [false;true];
  expect "actual load result and host callback order"
    (load (fun ~resolve node -> Frozen.load ~resolve node))
    (load (fun ~resolve node -> Elf.load ~resolve node));
  let image : Elf.image = { entry=1; prog_entry=2; phdr=3; phnum=4; interp_base=5; brk=6; maps=[]; fixed=[] } in
  expect "actual stack bytes, word writes and random alias"
    (stack Frozen.setup_stack image) (stack Elf.setup_stack image);
  Mem.allocator := (fun align _ -> expect "stack allocator default alignment" None align; None);
  let stack invoke = try ignore (invoke ()); "success" with fault -> error fault in
  expect "root stack fault" (stack (fun () -> Frozen.setup_stack image ~argv:[] ~envp:[] ~execfn:"program"))
    (stack (fun () -> Elf.setup_stack image ~argv:[] ~envp:[] ~execfn:"program"));
  print_endline "ELF root: public exception, exact optional claim, borrowed disk bytes and Lwt phases passed"
