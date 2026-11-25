module I=Kernel_image
module R=Ocaml_kernel_image_reference
module Frozen=Kernel_image_adapter.Make(R.Memory)
module Native=Kernel_image
let memory : Native.memory_operations = {
  make_bad = (fun message -> R.Memory.Bad message);
  move = R.Memory.raw_memmove;
  new_space = R.Memory.space_new;
  free_space = R.Memory.space_free;
}
open R
let segments values=List.map(fun(a,n,w)->((a,n),w))values
let effects p={
 Native.lookup=(fun inode->Hashtbl.find_opt fixed_images inode);
 snapshot=(fun f->{I.image_low=fst f.span;image_high=snd f.span;image_segments=segments f.segs;image_refs=f.refs});
 spans=(fun()->Hashtbl.fold(fun _ f acc->f.span::acc)fixed_images[]);
 is_free=Mem.is_free;allocate=Mem.alloc;release=Mem.release;reserve=Mem.reserve_at;holes=Mem.reserve_free_in;
 refs=(fun f n->f.refs<-n);remove=(fun inode->Hashtbl.remove fixed_images inode);
 register=(fun inode lo hi segs->Hashtbl.replace fixed_images inode{span=(lo,hi);segs;refs=1});
 add_fixed=(fun inode->p.fixed<-inode::p.fixed);clear_fixed=(fun()->p.fixed<-[]);
 add_maps=(fun ranges->List.iter(fun(a,n)->add_map p a n)ranges);clear_maps=(fun()->p.maps<-[]);
 space=(fun value->p.space<-value);
 window=(fun lo hi delta->p.gspace<-Some{Guest.lo;hi;delta;page=hvm_page p;cow_lo=0;cow_hi=0});
 clear_window=(fun()->p.gspace<-None);owned=(fun a b c->p.owned_space<-Some(a,b,c));
 clear_owned=(fun()->p.owned_space<-None);clear_high=(fun()->p.hvm<-None);
 log_shared=(fun len priv lo hi->Log.info(fun m->m "[%d] second instance of a fixed-address image: private %d MiB at %#x for %#x-%#x"p.pid(len lsr 20)priv lo hi));
 log_private=(fun lo hi len priv->Log.info(fun m->m "[%d] fixed-address image %#x-%#x overlaps another program: private %d MiB at %#x"p.pid lo hi(len lsr 20)priv)) }
let claim p segs=match Native.perform memory (effects p)(I.claim 1(segments segs))with
 | I.Image_fresh->`Fresh|I.Image_shared false->`Shared None|I.Image_shared true->`Shared p.gspace|I.Image_private->`Private p.gspace
let window=Option.map(fun g->g.Guest.lo,g.hi,g.delta,g.cow_lo,g.cow_hi)
let result=function `Fresh->`Fresh|`Shared g->`Shared(window g)|`Private g->`Private(window g)
let snapshot p=
 let images=Stdlib.Hashtbl.fold(fun ino f acc->(ino,f.span,f.segs,f.refs)::acc)fixed_images[]|>List.sort compare in
 p.maps,p.fixed,Option.map(fun h->h.owner,h.chunks)p.hvm,p.owned_space,p.space,window p.gspace,images
let make owner owned={pid=1;maps=[0x1000,4096;0x3000,8192];fixed=[1;99;1;404];
 hvm=(if owner=0 then None else Some{owner;chunks=[0x700000,0x200000;0x900000,4096]});
 owned_space=(if owned then Some(0x99000,0x800000,8192)else None);space=0x777;
 gspace=Some{Guest.lo=3;hi=9;delta=7;page=Fun.id;cow_lo=0;cow_hi=0}}
let capture ?failure:at mode refs owner owned allocation space free reserve segs f=
 let p=make owner owned in
 events:=[];failure:=at;index:=0;allocated:=allocation;space_reply:=space;free_reply:=free;reserve_reply:=reserve;
 Stdlib.Hashtbl.clear fixed_images;
 if mode=1 || mode=2 then Stdlib.Hashtbl.add fixed_images 1{span=(0x400000,0x410000);segs=(if mode=1 then segs else segs@[1,1,false]);refs};
 if mode=3 then Stdlib.Hashtbl.add fixed_images 99{span=(min_int,max_int);segs=[];refs=1};
 let value=try Ok(f p)with Fault->Error "fault"|Elf.Bad message->Error("bad:"^message)in
 value,List.rev !events,snapshot p
let checked=ref 0
let same label expected actual=incr checked;
 if expected<>actual then begin
  Printf.eprintf "Image mismatch %s #%d\n"label !checked;
  let dump(value,events,_)=Printf.eprintf "result=%s\n"(match value with Ok _->"ok"|Error s->s);
   List.iter(fun(name,values)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map string_of_int values)))events in
  dump expected;dump actual;failwith "image policy differs"
 end
let check ?failure mode refs owner owned allocation space free reserve segs=
 let capture f=capture ?failure mode refs owner owned allocation space free reserve segs f in
 same "claim"(capture(fun p->result(R.claim_fixed p ~ino:1 segs)))(capture(fun p->result(claim p segs)));
 same "leave"(capture(fun p->R.leave_fixed p))(capture(fun p->Native.perform memory (effects p)(I.leave p.fixed)));
 same "release"(capture(fun p->R.release_all p))(capture(fun p->Native.perform memory (effects p)(I.release_all p.maps)));
 same "drop"(capture(fun p->R.drop_space p))(capture(fun p->
  let high=Option.map(fun h->h.owner,h.chunks)p.hvm in
  let owned=Option.map(fun(a,b,c)->((a,b),c))p.owned_space in
  Native.perform memory (effects p)(I.drop_space p.pid high owned)))
let ()=
 let plans=[[];[0x400000,4096,false];[0x400000,8192,true];
   [0x400000,4096,false;0x401000,8192,true;0x403000,4096,false];
   [min_int,max_int,true;max_int,min_int,false];[0,0,true];[8192,-4096,true]]in
 List.iter(fun mode->List.iter(fun refs->List.iter(fun owner->List.iter(fun owned->List.iter(fun allocation->
  List.iter(fun space->List.iter(fun free->List.iter(fun segs->
    check mode refs owner owned allocation space free false segs;
    List.iter(fun failure->check ~failure mode refs owner owned allocation space free true segs)(List.init 16 Fun.id)
  )plans)[false;true])[0;0x99000])[None;Some 0x800000])[false;true])[0;1;2])[min_int;0;1;2;max_int])[0;1;2;3];
 let rng=Random.State.make[|0x494d4147;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 for _=1 to 8000 do
   let segs=List.init(Random.State.int rng 8)(fun _->word(),word(),Random.State.bool rng)in
   check(Random.State.int rng 4)(word())(Random.State.int rng 3)(Random.State.bool rng)
     (if Random.State.bool rng then Some(word())else None)(if Random.State.bool rng then 0 else word())
     (Random.State.bool rng)(Random.State.bool rng)segs
 done;
 Printf.printf "PASS: %d image claim/ownership/cleanup result and effect/final-state comparisons match original OCaml, including allocation failures, refcount wrapping, overlap, edge-page copies and fault prefixes.\n" !checked

let frozen_effects (e : _ I.effects) = {
  Frozen.lookup = e.lookup;
  snapshot = e.snapshot;
  spans = e.spans;
  is_free = e.is_free;
  allocate = e.allocate;
  release = e.release;
  reserve = e.reserve;
  holes = e.holes;
  refs = e.refs;
  remove = e.remove;
  register = e.register;
  add_fixed = e.add_fixed;
  clear_fixed = e.clear_fixed;
  add_maps = e.add_maps;
  clear_maps = e.clear_maps;
  space = e.space;
  window = e.window;
  clear_window = e.clear_window;
  owned = e.owned;
  clear_owned = e.clear_owned;
  clear_high = e.clear_high;
  log_shared = e.log_shared;
  log_private = e.log_private
}

let plan_for_release result =
  let ranges = List.init 3 (fun index -> index + 10, 1024 * (index + 1)) in
  let weak = Weak.create 1 in
  Weak.set weak 0 (Some ranges);
  I.Image_release_many (ranges, I.Image_clear_fixed (I.Image_done result)), weak

let () =
  let run frozen fail_second =
    let process = make 0 false in
    let result = Bytes.to_string (Bytes.make 8192 'i') in
    let plan, owner = plan_for_release result in
    let reason = Failure "release range" and trace = ref [] in
    let note address size =
      Gc.full_major ();
      Gc.full_major ();
      trace := (address, size, Weak.check owner 0) :: !trace
    in
    let ops = { (effects process) with
      I.release = (fun address size ->
        note address size;
        if address = 11 && fail_second then raise reason);
      clear_fixed = (fun () -> note 99 0)
    } in
    let ok =
      try
        let value = if frozen then Frozen.perform (frozen_effects ops) plan
          else I.perform memory ops plan in
        if value != result then failwith "image provider changed the direct response";
        true
      with raised when raised == reason -> false
    in
    ok, List.rev !trace
  in
  List.iter (fun fail_second ->
    let expected = run true fail_second in
    let actual = run false fail_second in
    if actual <> expected then begin
      let dump label (_, trace) =
        List.iter (fun (address, size, alive) ->
          Printf.eprintf "%s range %d size %d owner %b\n" label address size alive) trace
      in
      dump "frozen" expected;
      dump "Soma" actual;
      failwith "frozen image range lifetime/fault trace differs"
    end
  ) [false; true];
  print_endline "PASS: exact frozen image iteration argument lifetimes, prefix faults, and result/exception identities."

let () =
  let module O = Kernel_proc_layout.Layout in
  let module S = Kernel_process in
  let module P = Kernel_image_provider in
  let module I = Kernel_image in
  let image = Hashtbl.create 4 in
  let proc : O.proc =
    { process_state = S.initial 303 None (Hashtbl.create 4) (Hashtbl.create 4) } in
  let add owner address length =
    let state = owner.O.process_state in
    owner.process_state <- S.with_maps state ((address,length) :: state.S.proc_maps) in
  let effects = P.make image (fun _ _ -> false) (fun _ -> None)
    (fun _ _ -> ()) (fun _ _ -> false) (fun _ _ -> []) add
    (fun owner address -> assert (owner == proc); address + 1)
    (fun _ _ _ _ _ -> ()) (fun _ _ _ _ _ -> ()) proc in
  let segments = [1,4096,true; 4097,8192,false] in
  effects.register 25 1 12289 segments;
  let entry = Option.get (effects.lookup 25) in
  assert (entry == Hashtbl.find image 25 && entry.P.Layout.segs == segments);
  let state = effects.snapshot entry in
  assert (state.image_low = 1 && state.image_high = 12289 && state.image_refs = 1);
  assert (state.image_segments = [((1,4096),true);((4097,8192),false)]);
  effects.refs entry 7;
  assert ((effects.snapshot entry).image_refs = 7 && effects.spans () = [1,12289]);
  effects.add_fixed 25;
  effects.add_maps [4096,20;8192,25];
  effects.space 101;
  effects.window 10 100 5;
  effects.owned 101 200 90;
  let current_images, (current_ranges, drop_state) = P.state in
  assert (current_images proc = [25] && current_ranges proc = [8192,25;4096,20]);
  assert (drop_state proc = (303,(None,Some ((101,200),90))));
  let window = Option.get proc.process_state.S.proc_gspace in
  assert (window.Guest_layout.Layout.page 83 = 84);
  assert (P.claim proc I.Image_fresh = `Fresh && P.claim proc (I.Image_shared false) = `Shared None);
  (match P.claim proc (I.Image_shared true), P.claim proc I.Image_private with
   | `Shared (Some borrowed), `Private (Some also_borrowed) ->
       assert (borrowed == window && also_borrowed == window)
   | _ -> assert false);
  effects.clear_fixed ();
  effects.clear_maps ();
  effects.clear_window ();
  effects.clear_owned ();
  effects.remove 25;
  assert (current_images proc = [] && current_ranges proc = [] &&
    proc.process_state.S.proc_gspace = None && effects.lookup 25 = None);
  Printf.printf "PASS: checked image storage preserves registry, original segment aliases, live maps and ELF window ownership.\n"

let () =
  let module O = Kernel_proc_layout.Layout in
  let module S = Kernel_process in
  let module P = Kernel_image_provider in
  let images = Hashtbl.create 4 in
  let proc : O.proc =
    { process_state = S.initial 303 None (Hashtbl.create 4) (Hashtbl.create 4) } in
  let released = ref [] and freed = ref [] in
  let operations = P.make images (fun _ _ -> true) (fun _ -> None)
    (fun address length -> released := (address,length) :: !released)
    (fun _ _ -> true) (fun _ _ -> []) (fun _ _ _ -> ())
    (fun _ _ -> assert false) (fun _ _ _ _ _ -> ()) (fun _ _ _ _ _ -> ()) in
  let memory = { memory with I.free_space=(fun space -> freed := space :: !freed) } in
  let release, (leave, (drop, claim)) =
    P.process_api memory operations P.state P.segments P.claim in
  let live = operations proc in
  let segments = [4096,8192,true] in
  assert (claim proc ~ino:53 segments = `Fresh);
  assert (Option.is_some (Hashtbl.find_opt images 53));
  proc.process_state <- S.with_maps proc.process_state [512, 1024; 4096, 128];
  release proc;
  assert (proc.process_state.proc_maps = [] && List.rev !released = [512,1024;4096,128]);
  leave proc;
  assert (proc.process_state.proc_fixed = [] && not (Hashtbl.mem images 53));
  live.owned 77 8192 4096;
  drop proc;
  assert (!freed = [77] && List.hd !released = (8192,4096) &&
    proc.process_state.proc_owned_space = None);
  print_endline "PASS: checked Kernel image API preserves labelled claim, release order and current owners."
