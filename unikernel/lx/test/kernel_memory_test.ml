module M=Kernel_memory
module R=Ocaml_kernel_memory_reference
module Native=Kernel_memory
let before_zero = ref (fun () -> ())
module Frozen=Kernel_memory_adapter.Make(struct
 include R.Guest
 let raw_memset address value length =
  (!before_zero) ();R.Guest.raw_memset address value length
end)
open R
let effects={
 Native.allocate=(fun alignment length->Mem.alloc ~align:alignment length);
 fault=Guest.Fault;raw_memset=Guest.raw_memset;raw_memmove=Guest.raw_memmove;
 space_map=Guest.space_map;space_unmap=Guest.space_unmap;
 snapshot=(fun h->{M.high_spare=h.spare;high_chunks=h.chunks;high_current=h.cur;high_end=h.cur_end;
   high_cow_low=fst h.cow;high_cow_high=snd h.cow;high_reservations=h.resv;high_parent=h.parent_pages<>None});
 current=(fun h v->h.cur<-v);set_end=(fun h v->h.cur_end<-v);
 spare=(fun h v->h.spare<-v);chunks=(fun h v->h.chunks<-v);
 lookup=(fun h pg->Hashtbl.find_opt h.pages pg);
 parent_lookup=(fun h pg->match h.parent_pages with Some pages->Hashtbl.find_opt pages pg|None->assert false);
 store_page=(fun h pg f->Hashtbl.replace h.pages pg f);remove_page=(fun h pg->Hashtbl.remove h.pages pg);
 count=(fun h->Hashtbl.length h.pages);entries=(fun h->Hashtbl.fold(fun pg f acc->(pg,f)::acc)h.pages[]) }
let table rows=let table=Stdlib.Hashtbl.create 8 in List.iter(fun(k,v)->Stdlib.Hashtbl.replace table k v)rows;table
let make mode cur stop spare =
  let cow=if mode land 1<>0 then min_int,max_int else 0,0 in
  let parent_pages=if mode land 2<>0 then Some(table[0,0x111000;4096,0x112000;8192,0x113000])else None in
  let resv=if mode land 4<>0 then [0,65536;min_int,4096]else[] in
  let rows=if mode land 8<>0 then List.init 8(fun i->i*4096,0x200000+i*4096)else[]in
  {spare;chunks=[0x300000,0x200000];cur;cur_end=stop;pages=table rows;cow;resv;parent_pages}
let snapshot h=h.cur,h.cur_end,h.spare,h.chunks,
  List.sort compare(Stdlib.Hashtbl.fold(fun k v acc->(k,v)::acc)h.pages[])
let capture ?failure:at ~factory ~allocation:alloc ~mapped:map f =
  let h=factory()in events:=[];failure:=at;index:=0;allocation:=alloc;mapped:=map;
  let value=try Ok(f h)with Fault->Error()in value,List.rev !events,snapshot h
let checked=ref 0
let same label expected actual = incr checked;
 if expected<>actual then begin
  Printf.eprintf "Memory mismatch %s #%d\n"label !checked;
  let dump(value,events,(cur,stop,spare,_,pages))=
    Printf.eprintf "result=%s cur=%d stop=%d spare=%d pages=%d\n"(match value with Ok v->string_of_int v|Error()->"fault")cur stop(List.length spare)(List.length pages);
    List.iter(fun event->Printf.eprintf "%s\n"(match event with
      | Allocate(a,n)->Printf.sprintf "alloc %d,%d"a n|Zero(a,v,n)->Printf.sprintf "zero %d,%d,%d"a v n
      | Copy(a,b,n)->Printf.sprintf "copy %d,%d,%d"a b n|Lookup a->"lookup "^string_of_int a
      | Store(a,b)->Printf.sprintf "store %d,%d"a b|Remove a->"remove "^string_of_int a
      | Count->"count"|Entries->"entries"|Map(a,b,c)->Printf.sprintf "map %d,%d,%d"a b c
      | Unmap(a,b)->Printf.sprintf "unmap %d,%d"a b))events in
  dump expected;dump actual;failwith "memory policy differs"
 end
let frame ?failure factory alloc map =
 let capture=capture ?failure ~factory ~allocation:alloc ~mapped:map in
 same "frame"(capture R.hvm_frame)(capture(fun h->Native.perform effects(M.frame h(effects.snapshot h)(fun v->M.Memory_done v))))
let page ?failure factory alloc map address present =
 let capture=capture ?failure ~factory ~allocation:alloc ~mapped:map in
 same "page"(capture(fun h->R.hvm_page{hvm=(if present then Some h else None);space=0x987}address))
   (capture(fun h->Native.perform effects(M.page(if present then Some h else None)0x987 address)))
let release ?failure factory address length =
 let capture=capture ?failure ~factory ~allocation:None ~mapped:true in
 same "release"(capture(fun h->R.hvm_release h 0x987 address length;0))
   (capture(fun h->Native.perform effects(M.release h 0x987 address length);0))
let () =
 let edges=[min_int;min_int+1;-1;0;1;4095;4096;8192;max_int-4096;max_int]in
 List.iter(fun mode->List.iter(fun cur->List.iter(fun stop->List.iter(fun spare->
   List.iter(fun allocation->let factory()=make mode cur stop spare in
     frame factory allocation true;
     List.iter(fun failure->frame ~failure factory allocation true)(List.init 7 Fun.id)
   )[None;Some min_int;Some 0x400000;Some max_int]
 )[[];[0x8000;0x9000]])edges)edges)[0;15];
 List.iter(fun mode->List.iter(fun address->List.iter(fun map->List.iter(fun allocation->
   List.iter(fun spare->let factory()=make mode 0 0 spare in
     page factory allocation map address true;
     page factory allocation map address false;
     List.iter(fun failure->page ~failure factory allocation map address true)(List.init 14 Fun.id)
   )[[];[0x8000;0x9000]])[None;Some 0x400000])[false;true])edges)(List.init 16 Fun.id);
 List.iter(fun mode->List.iter(fun address->List.iter(fun length->
   let factory()=make mode 0 0 [0x9000]in
   release factory address length;
   List.iter(fun failure->release ~failure factory address length)(List.init 24 Fun.id)
 )[0;1;4095;4096;4097;8192;16384;65536;-1])[0;1;4095;4096;8192]) [0;8;15];
 List.iter(fun address->List.iter(fun length->List.iter(fun failure->
   release ~failure(fun()->make 8 0 0 [])address length
 )(List.init 16 Fun.id))edges)edges;
 let rng=Random.State.make[|0x50414745;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 for _=1 to 10000 do
   let mode=Random.State.int rng 16 and cur=word()and stop=word()and address=word()in
   let spare=if Random.State.bool rng then [word();word()]else[]in
   let alloc=if Random.State.bool rng then Some(word())else None in
   let factory()=make mode cur stop spare in
   frame factory alloc true;
   page factory alloc(Random.State.bool rng)address true;
   release(fun()->make mode cur stop spare)(Random.State.int rng 16384)(Random.State.int rng 65536-4096)
 done;
 Printf.printf "PASS: %d frame/page/release result and effect/final-state comparisons match original OCaml, including both release paths, inherited/COW copies, map failure and partial faults.\n" !checked

let () =
 let frozen = {
  Frozen.allocate=effects.allocate;snapshot=effects.snapshot;current=effects.current;set_end=effects.set_end;
  spare=effects.spare;chunks=effects.chunks;lookup=effects.lookup;parent_lookup=effects.parent_lookup;
  store_page=effects.store_page;remove_page=effects.remove_page;count=effects.count;entries=effects.entries
 } in
 let exact_fault perform =
  try ignore (perform M.Memory_fault); false with error -> error == Guest.Fault in
 if not (exact_fault (Frozen.perform frozen) && exact_fault (Native.perform effects)) then
  failwith "memory changed the supplied fault identity";
 let trace perform =
  events := [];failure := None;
  let watched = Weak.create 1 and phases = ref [] in
  let inspect () =
   Gc.full_major ();Gc.full_major ();
   phases := Weak.check watched 0 :: !phases
  in
  let snapshot high =
   inspect ();effects.snapshot high
  in
  let payload=Bytes.to_string (Bytes.make 420 'd') in
  let[@inline never] start () =
   let high = make 1 0 0 [] in
   Weak.set watched 0 (Some high);
   perform snapshot inspect (M.Memory_snapshot (high,fun _ ->
    M.Memory_zero (4096,37,M.Memory_done payload)))
  in
  let returned = start () in
  inspect ();
  (returned == payload),List.rev !phases
 in
 let old = trace (fun snapshot inspect action ->
  Fun.protect ~finally:(fun () -> before_zero := (fun () -> ())) (fun () ->
   before_zero := inspect;Frozen.perform {frozen with snapshot} action))
 and fresh = trace (fun snapshot inspect ->
  Native.perform {effects with snapshot;raw_memset=(fun address value length ->
   inspect ();Guest.raw_memset address value length)}) in
 let show (identity, phases) =
  Printf.sprintf "%b [%s]" identity (String.concat ";" (List.map string_of_bool phases)) in
 if old <> fresh || not (fst fresh) then
  failwith (Printf.sprintf "memory scope or terminal payload identity: frozen %s; checked %s"
    (show old) (show fresh));
 print_endline "PASS: exact frozen memory fault/result identities and high-state Weak phases."

let () =
  let module Layout = Kernel_proc_layout.Layout in
  let module Memory = Kernel_memory in
  let module Source = Kernel_memory_provider in
  let pages = Hashtbl.create 4 in
  let initial = Memory.space_initial 4096 91 pages in
  let owner : Layout.hvm = { high_state = initial } in
  let missing = Failure "missing borrowed parent table" in
  let ops = Source.operations (fun _ _ -> None) (fun () -> raise missing)
      Exit (fun _ _ _ -> ()) (fun _ _ _ -> ()) (fun _ _ _ -> false) (fun _ _ -> ()) in
  assert (ops.lookup owner 9 = None);
  ops.store_page owner 9 1024;
  assert (Hashtbl.find pages 9 = 1024 && ops.lookup owner 9 = Some 1024);
  assert (ops.count owner = 1 && ops.entries owner = [9, 1024]);
  assert (try ignore (ops.parent_lookup owner 9); false with error -> error == missing);
  let sibling_pages = Hashtbl.create 1 in
  let sibling = Memory.space_fork 4096 92 8192 16384 sibling_pages (Some owner.high_state) in
  owner.high_state <- sibling;
  Hashtbl.replace pages 9 8192;
  assert (ops.parent_lookup owner 9 = Some 8192 && ops.lookup owner 9 = None);
  let chunks = [0x8000, 0x3000] and spare = [0x9000; 0xa000] in
  ops.chunks owner chunks;
  ops.spare owner spare;
  ops.set_end owner 0xd000;
  assert (owner.high_state.space_chunks == chunks && owner.high_state.space_spare == spare);
  assert (Memory.live_pages owner.high_state == sibling_pages);
  assert (Memory.live_pages initial == pages && initial.space_chunks <> chunks);
  ops.store_page owner 2 8192;
  ops.remove_page owner 2;
  assert (Hashtbl.length sibling_pages = 0 && Hashtbl.find pages 9 = 8192);
  let frozen (owner : Layout.hvm) value = owner.high_state <- Memory.space_with_cur owner.high_state value in
  let allocated update =
    let before = Gc.allocated_bytes () in
    for step = 1 to 50_000 do update owner step done;
    Gc.allocated_bytes () -. before in
  let original = allocated frozen and generated = allocated ops.current in
  assert (original = generated && owner.high_state.space_cur = 50_000);
  Printf.printf "PASS: live high-memory owners, page table aliases, faults and allocation (%g B).\n" generated
