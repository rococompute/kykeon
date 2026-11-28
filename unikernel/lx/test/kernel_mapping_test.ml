module Live_vfs = Vfs
module M=Kernel_mapping
module R=Ocaml_kernel_mapping_reference
module Native=Kernel_mapping
let before_zero = ref (fun () -> ())
module Frozen=Kernel_mapping_adapter.Make(struct
 include R.Guest
 let memset address value length = (!before_zero) (); R.Guest.memset address value length
end)
open R
let effects p =
  let high ()=match p.hvm with Some h->h|None->assert false in
  { Native.is_free=Mem.is_free;reserve=Mem.reserve_at;allocate=Mem.alloc;
    file=(fun fd->match get_fd p fd with Some{obj={k=Reg n}}->Some n|_->None);
    shared_lookup=(fun n off len->shared_lookup n.Vfs.ino off len);
    record_shared=(fun n off len addr->Hashtbl.replace shared_maps n.Vfs.ino
      ((off,len,addr)::Option.value(Hashtbl.find_opt shared_maps n.Vfs.ino)~default:[]));
    read_file=Vfs.pread_guest;add_map=add_map p;remove_map=remove_range p;
    memmove=Guest.memmove;memset=Guest.memset;sync_icache=Guest.sync_icache;
    file_add=(fun a l->p.fmaps<-(a,l)::p.fmaps);
    ensure_high=(fun ()->let h=ensure_hvm p in h.next_va,h.resv);
    high_release=(fun a l->hvm_release(high())p.space a l);
    high_add=(fun a l->let h=high()in h.resv<-(a,l)::h.resv);
    high_remove=(fun a l->resv_remove(high())a l);
    high_next=(fun a->(high()).next_va<-a);
    high_log=(fun a stop->if !trace then Log.info(fun m->m "[%d] high reservation %#x-%#x" p.pid a stop));
    store_break=(fun v->p.brk<-v);store_break_upper=(fun v->p.brk_hi<-v) }
let state p={M.map_ranges=p.maps;file_ranges=p.fmaps;break_lower=p.brk_lo;
  break_current=p.brk;break_upper=p.brk_hi;has_high=p.hvm<>None}
let syscall p request args =
  let a i=List.nth args i in
  let plan=match request with
    | Brk->M.brk(state p)(a 0)
    | Mmap->M.mmap Guest.high_base Guest.high_top (a 0)(a 1)(a 2)(a 3)(s32(a 4))(a 5)
    | High_munmap->M.high_munmap(state p)(a 0)(a 1)
    | High_madvise->M.high_madvise(state p)(a 0)(a 1)(a 2)
    | Munmap->let ranges=Hashtbl.fold(fun _ rs acc->List.rev_append(List.map(fun(o,l,a)->((o,l),a))rs)acc)shared_maps []in
      M.munmap ranges(a 0)(a 1)
    | Mremap->M.mremap(state p)(a 0)(a 1)(a 2)(a 3)
    | Dontneed->M.dontneed(state p)(a 0)(a 1)in
  Native.perform(effects p)plan
let make mode =
  {pid=1;maps=[0x4000,0x10000;Guest.high_base,0x10000];fmaps=[0x6000,4096;0x8000,8192];
   brk_lo=0x4000;brk=0x5001;brk_hi=0x6000;space=0x1234;
   hvm=(if mode=1 then Some{next_va=Guest.high_base+17;resv=[Guest.high_base,0x10000]}else None)}
let snapshot p =
  let shared=Hashtbl.fold(fun ino rows acc->(ino,rows)::acc)shared_maps []|>List.sort compare in
  p.maps,p.fmaps,p.brk,p.brk_hi,Option.map(fun h->h.next_va,h.resv)p.hvm,shared
let capture ?failure:at mode free reserves allocation request args factory runner =
  let p=factory mode in
  events:=[];failure:=at;index:=0;free_reply:=free;reserve_replies:=reserves;allocation_reply:=allocation;
  Hashtbl.clear shared_maps;
  if mode=2 then begin Hashtbl.add shared_maps 13 [0,0x10000,0x5000];Hashtbl.add shared_maps 99 [0,8192,0x3000]end;
  after_read:=(fun ()->p.maps<-(0xdead,0xbeef)::p.maps;p.fmaps<-(0xabcd,17)::p.fmaps;p.brk<-p.brk+17);
  let result=try Ok(Lwt_main.run(runner p request args))with Fault->Error "fault"in
  result,List.rev !events,snapshot p,!reserve_replies
(* The frozen implementation accepts signed overflow in page rounding.
   That behavior is deliberately corrected: assert EINVAL and zero effects
   for those requests, while retaining every original differential case. *)
let overflow_rejections = ref 0
let checked=ref 0
let check ?failure ?(factory=make) mode free reserves allocation request args =
  let capture=capture ?failure mode free reserves allocation request args factory in
  let expected =
    if request = Mmap && List.nth args 1 > 0 &&
       M.map_up (List.nth args 1) < List.nth args 1 then begin
      incr overflow_rejections;
      capture (fun _ _ _ -> Lwt.return (-22))
    end else capture R.syscall
  and actual=capture syscall in
  incr checked;
  if expected<>actual then begin
    Printf.eprintf "Mapping mismatch #%d mode=%d free=%b args=%s\n" !checked mode free (String.concat ","(List.map string_of_int args));
    let dump(result,events,_,_)=
      Printf.eprintf "result=%s\n"(match result with Ok n->string_of_int n|Error s->s);
      List.iter(fun(name,values)->Printf.eprintf "%s %s\n" name(String.concat ","(List.map string_of_int values)))events in
    dump expected;dump actual;failwith "mapping policy differs"
  end
let () =
  let edges=[min_int;min_int+1;-1;0;1;4095;4096;4097;0x4000;0x10000;67108864;1073741824;
    Guest.high_base;Guest.high_top-4096;max_int] in
  List.iter(fun address->List.iter(fun length->List.iter(fun mode->List.iter(fun free->
    List.iter(fun reserves->List.iter(fun allocation->
      List.iter(fun request->let args=match request with Brk->[address]|High_madvise->[address;length;4]
        | Mremap->[address;length;length+4096;1]|_->[address;length]in
        check mode free reserves allocation request args;
        List.iter(fun failure->check ~failure mode free reserves allocation request args)[0;1;2;3;4;5]
      )[Brk;High_munmap;High_madvise;Munmap;Mremap;Dontneed]
    )[None;Some 0x9000])[[false];[true;false];[true;true]])[false;true]) [0;1;2]) edges) edges;
  List.iter(fun address->List.iter(fun length->List.iter(fun flags->List.iter(fun fd->List.iter(fun protection->
    let args=[address;length;protection;flags;fd;0] in
    List.iter(fun mode->check mode true [true;false] (Some 0x9000) Mmap args;
      List.iter(fun failure->check ~failure mode false [true] None Mmap args)[0;1;2;3;4;5]) [0;1;2]
  )[0;3])[-1;3;4]) [0;1;2;0x20;0x21;0x22;0x32;0x4022;0x100022]) [0;-1;4097;67108864;1073741824;max_int])
    [0;1;4096;Guest.high_base;Guest.high_top-4096;max_int];
  let rng=Random.State.make[|0x4d415050;0x534f4d41|] in
  let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
  for _=1 to 12000 do
    let words=List.init 6(fun _->word())in
    let maps=List.init 8(fun _->word(),word()) and files=List.init 8(fun _->word(),word()) in
    let lower=word() and current=word() and upper=word() in
    let factory mode=let p=make mode in
      p.maps<-maps;p.fmaps<-files;p.brk_lo<-lower;p.brk<-current;p.brk_hi<-upper;p in
    let request=match Random.State.int rng 7 with 0->Brk|1->Mmap|2->High_munmap|3->High_madvise|4->Munmap|5->Mremap|_->Dontneed in
    check ~factory (Random.State.int rng 3)(Random.State.bool rng)[Random.State.bool rng;Random.State.bool rng]
      (if Random.State.bool rng then Some(word())else None)request words
  done;
  Printf.printf "PASS: %d overflowing mmap requests rejected with EINVAL and no effects.\n" !overflow_rejections;
  Printf.printf "PASS: %d mapping result/ordered-effect/final-state comparisons match original OCaml outside the explicitly checked overflow correction, including shared reuse, high reservations, remap decisions, signed wraparound and post-read state changes.\n" !checked

let () =
 let source = effects (make 0) in
 let frozen = {
  Frozen.is_free=source.is_free;reserve=source.reserve;allocate=source.allocate;
  file=source.file;shared_lookup=source.shared_lookup;record_shared=source.record_shared;
  read_file=source.read_file;add=source.add_map;remove=source.remove_map;
  file_add=source.file_add;ensure_high=source.ensure_high;high_release=source.high_release;
  high_add=source.high_add;high_remove=source.high_remove;high_next=source.high_next;
  high_log=source.high_log;set_break=source.store_break;set_break_upper=source.store_break_upper
 } in
 let key = Lwt.new_key () in
 let marker = Failure "mapping file continuation" in
 let trace perform =
  let raw, wake = Lwt.task () in
  let owner = Weak.create 1 in
  let checkpoints = ref [] in
  let inspect () =
   Gc.full_major (); Gc.full_major ();
   checkpoints := (Lwt.get key, Weak.check owner 0) :: !checkpoints
  in
  let[@inline never] start () =
   let node = Vfs.{ino=29} in
   Weak.set owner 0 (Some node);
   let provider actual offset address length =
    if offset <> 4 || address <> 4096 || length <> 14 ||
       (match Weak.get owner 0 with Some expected -> actual != expected | None -> true) then
     failwith "mapping copied the original file or changed its callback arguments";
    inspect (); raw
   in
   perform provider (M.Mapping_read_file (node,4,4096,14,fun _ -> inspect (); raise marker))
  in
  let mapped = Lwt.with_value key (Some 13) start in
  inspect ();
  Lwt.with_value key (Some 88) (fun () -> Lwt.wakeup wake 8);
  inspect ();
  let same_error = match Lwt.state mapped with Lwt.Fail error -> error == marker | _ -> false in
  same_error, List.rev !checkpoints
 in
 let old = trace (fun read_file -> Frozen.perform {frozen with read_file})
 and fresh = trace (fun read_file -> Native.perform {source with read_file}) in
 if not (fst old) || old <> fresh then failwith "mapping changed file Weak phases or exception context";
 let zero_trace perform =
  let owner = Weak.create 1 and stages = ref [] in
  let watch () =
   Gc.full_major (); Gc.full_major ();
   stages := Weak.check owner 0 :: !stages
  in
  let[@inline never] start () =
   let pieces = List.init 13 (fun index -> 4096 * index, 24) in
   Weak.set owner 0 (Some pieces);
   perform watch (M.Mapping_zeroes pieces)
  in
  let outcome = start () in
  watch ();
  Lwt.state outcome, List.rev !stages
 in
 let old = zero_trace (fun watch plan ->
  Fun.protect ~finally:(fun () -> before_zero := (fun () -> ())) (fun () ->
   before_zero := watch; Frozen.perform frozen plan))
 and fresh = zero_trace (fun watch ->
  Native.perform {source with memset=(fun address value length ->
   watch (); Guest.memset address value length)}) in
 if old <> fresh then begin
  let show (_,stages) = String.concat "," (List.map string_of_bool stages) in
  Printf.eprintf "Mapping zero-list Weak phases frozen=%s source=%s\n" (show old) (show fresh);
  failwith "mapping changed the zero-list spine lifetime"
 end;
 print_endline "PASS: exact frozen mapping file identity, zero-list lifetime, and exception context."

let () =
  let module O = Kernel_proc_layout.Layout in
  let module S = Kernel_process in
  let module F = Kernel_objects.Layout in
  let mappings = Stdlib.Hashtbl.create 4 and files = Stdlib.Hashtbl.create 4 in
  let trace = ref false and logs = ref [] and release = ref None in
  let pages = Stdlib.Hashtbl.create 4 in
  let hvm : O.hvm = { high_state = Kernel_memory.space_initial 16384 95 pages } in
  let proc : O.proc =
    { process_state = S.initial 95 None files (Stdlib.Hashtbl.create 4) } in
  let root = proc.process_state in
  let borrowed = [11,22] and borrowed_files = [30,40] in
  let initial =
    root |> fun value -> S.with_space value 125 |> fun value -> S.with_maps value borrowed
    |> fun value -> S.with_fmaps value borrowed_files |> fun value -> S.with_hvm value (Some hvm) in
  proc.process_state <- initial;
  let get (proc : O.proc) fd = Stdlib.Hashtbl.find_opt proc.process_state.S.proc_fds fd in
  let effects = Kernel_mapping_provider.make mappings trace
    (fun _ _ -> false) (fun _ _ -> false) (fun _ -> None)
    get (fun _ _ _ -> Some 190)
    (fun _ _ _ -> ()) (fun _ _ _ -> ()) (fun _ -> hvm)
    (fun high space address length -> release := Some (high,space,address,length))
    (fun _ _ _ -> ()) (fun owner address stop -> logs := (owner,address,stop) :: !logs)
    (fun _ _ _ -> ()) (fun _ _ _ -> ()) (fun () -> ()) (fun () -> raise Exit) proc in
  let state = Kernel_mapping_provider.snapshot proc in
  assert (state.map_ranges == borrowed && state.file_ranges == borrowed_files && state.has_high);
  let node = Live_vfs.new_file "map" in
  let file : F.obj = { k=Reg node; fl=0; pos=0; refs=1; opath="" } in
  let null : F.obj = { k=Null; fl=0; pos=0; refs=1; opath="" } in
  Stdlib.Hashtbl.add files 3 { F.obj=file; cloexec=false };
  Stdlib.Hashtbl.add files 4 { F.obj=null; cloexec=false };
  assert (Option.get (effects.file 3) == node && effects.file 4 = None && effects.file 5 = None);
  effects.record_shared node 5 6 7;
  assert (Stdlib.Hashtbl.find mappings node.Live_vfs.ino = [5,6,7]);
  effects.file_add 50 60;
  (match proc.process_state.S.proc_fmaps with
  | (50,60) :: tail -> assert (tail == borrowed_files) | _ -> assert false);
  effects.high_add 8192 4096;
  effects.high_next 32768;
  assert (effects.ensure_high () = (32768,[8192,4096]));
  effects.high_release 11 12;
  (match !release with Some (actual,125,11,12) -> assert (actual == hvm) | _ -> assert false);
  effects.store_break 1000;
  effects.store_break_upper 2000;
  let state = Kernel_mapping_provider.snapshot proc in
  assert (state.break_current = 1000 && state.break_upper = 2000);
  effects.high_log 1 2;
  assert (!logs = []);
  trace := true;
  effects.high_log 1 2;
  (match !logs with [(owner,1,2)] -> assert (owner == proc) | _ -> assert false);
  Printf.printf "PASS: checked mapping providers mutate original process, maps, fd and high-page storage.\n"
