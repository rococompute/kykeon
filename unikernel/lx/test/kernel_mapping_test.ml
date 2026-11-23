module M=Kernel_mapping
module R=Ocaml_kernel_mapping_reference
module Native=Kernel_mapping_adapter.Make(R.Guest)
open R
let effects p =
  let high ()=match p.hvm with Some h->h|None->assert false in
  { Native.is_free=Mem.is_free;reserve=Mem.reserve_at;allocate=Mem.alloc;
    file=(fun fd->match get_fd p fd with Some{obj={k=Reg n}}->Some n|_->None);
    shared_lookup=(fun n off len->shared_lookup n.Vfs.ino off len);
    record_shared=(fun n off len addr->Hashtbl.replace shared_maps n.Vfs.ino
      ((off,len,addr)::Option.value(Hashtbl.find_opt shared_maps n.Vfs.ino)~default:[]));
    read_file=Vfs.pread_guest;add=add_map p;remove=remove_range p;
    file_add=(fun a l->p.fmaps<-(a,l)::p.fmaps);
    ensure_high=(fun ()->let h=ensure_hvm p in h.next_va,h.resv);
    high_release=(fun a l->hvm_release(high())p.space a l);
    high_add=(fun a l->let h=high()in h.resv<-(a,l)::h.resv);
    high_remove=(fun a l->resv_remove(high())a l);
    high_next=(fun a->(high()).next_va<-a);
    high_log=(fun a stop->if !trace then Log.info(fun m->m "[%d] high reservation %#x-%#x" p.pid a stop));
    set_break=(fun v->p.brk<-v);set_break_upper=(fun v->p.brk_hi<-v) }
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
let checked=ref 0
let check ?failure ?(factory=make) mode free reserves allocation request args =
  let capture=capture ?failure mode free reserves allocation request args factory in
  let expected=capture R.syscall and actual=capture syscall in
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
  )[0;3])[-1;3;4]) [0;1;2;0x20;0x21;0x22;0x32;0x100022]) [0;-1;4097;67108864;1073741824;max_int])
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
  Printf.printf "PASS: %d mapping result/ordered-effect/final-state comparisons match original OCaml, including shared reuse, high reservations, remap decisions, signed wraparound and post-read state changes.\n" !checked
