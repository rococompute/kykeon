open Lwt.Infix
module P=Elf_segments
module A=Elf_segments
module Frozen=Elf_segments_adapter
module O=Ocaml_elf_segments_reference
let checked=ref 0
let show=function O.Bad message->"bad:"^message|O.Fault message->"fault:"^message|Lwt.Canceled->"canceled"|exn->Printexc.to_string exn
let header ?(typ=1) ?(flags=2) ?(off=0) ?(vaddr=0x4000) ?(filesz=8) ?(memsz=32)() : P.phdr={typ;flags;off;vaddr;filesz;memsz}
let run ?fault ?(mode=O.Return) ?allocation ?reserve ?(mutate=false) ?(count=8) ?(cancel=false) ?(after=false) ?(frozen=false)
 original etype phoff how headers=
 O.reset ?at:fault ~mode ?allocation ?reserve ~mutate ~count();
 let outer:O.space={tag=7;delta=0x700000;epoch=ref 0}in
 let target:O.space={tag=3;delta=0x300000;epoch=ref 0}in
 let choose=match how with 0->`Fresh|1->`Shared None|2->`Shared(Some target)|3->`Private None|_->`Private(Some target)in
 let claim ~ino ranges=O.emit "claim"(ino::List.concat_map(fun(a,n,w)->[a;n;if w then 1 else 0])ranges);choose in
 let ops:(O.Vfs.node,O.space)A.operations={
  A.round_down=O.Mem.round_down;round_up=O.Mem.round_up;allocate=(fun align length->O.Mem.alloc ~align length);
  inode=(fun node->node.O.Vfs.ino);
  claim_space=(fun ino ranges->match claim ~ino ranges with `Fresh->P.Claim_fresh|`Shared s->P.Claim_shared s|`Private s->P.Claim_private s);
  reserve=O.Mem.reserve_at;
  with_space=(fun space body->(match space with Some value when value!=target->failwith "space identity changed"|_->());O.Guest.with_space space body);
  pread=O.Vfs.pread_guest;memset=O.Guest.memset;
  format_range=(fun start stop->Printf.sprintf "segment 0x%x-0x%x outside guest memory"start stop);
 }in
 let old = {
  Frozen.round_down=ops.round_down;round_up=ops.round_up;allocate=ops.allocate;
  inode=ops.inode;claim=ops.claim_space;reserve=ops.reserve;with_space=ops.with_space;
  pread=ops.pread;memset=ops.memset;format_range=ops.format_range
 } in
 let node:O.Vfs.node={ino=19}in
 let action()=
  let mapped=(if original then O.map_segments ~claim node etype phoff headers else if frozen then Frozen.map_segments_with old (fun message -> O.Bad message) node etype phoff headers else A.map_segments_with ops(fun message->O.Bad message)node etype phoff headers)in
  Lwt.bind mapped(fun result->if after then(O.emit "after"[];raise(O.Fault "after"))else(O.emit "result"[];Lwt.return result))in
 let invoked=try `Promise(Lwt.with_value O.key(Some outer)action)with exn->`Throw(show exn)in
 let result=match invoked with `Throw error->`Throw error|`Promise promise->
  if cancel then begin if not(Lwt.is_sleeping promise)then failwith "copy cancellation barrier not pending";
   O.events:=("cancel outer",O.current(),[])::!(O.events);Lwt.cancel promise end;
  `Promise(try `Value(Lwt_main.run promise)with exn->`Error(show exn))in
 let memory=List.sort compare(Hashtbl.fold(fun a v acc->(a,v)::acc)O.memory[])in
 let pending=match !(O.pending)with None->"none"|Some p->match Lwt.state p with Lwt.Sleep->"pending"|Lwt.Fail Lwt.Canceled->"canceled"|Lwt.Fail _->"failed"|Lwt.Return _->"returned"in
 let observed=result,List.rev !(O.events),memory,List.rev !(O.reservations),!(target.epoch),pending in
 (* Injected with_space-return failures can leave a started body pending.
    Capture that state first, then cancel only for test-case isolation. *)
 O.active:=false;List.iter Lwt.cancel !(O.in_flight);observed
let compare ?fault ?mode ?allocation ?reserve ?mutate ?count ?cancel ?after etype phoff how headers=
 let expected=run ?fault ?mode ?allocation ?reserve ?mutate ?count ?cancel ?after true etype phoff how headers in
 let actual=run ?fault ?mode ?allocation ?reserve ?mutate ?count ?cancel ?after false etype phoff how headers in
 incr checked;if expected<>actual then begin
  Printf.eprintf "ELF segment mismatch #%d type=%d phoff=%d how=%d\n" !checked etype phoff how;
  let dump(result,events,_,_,_,_)=Printf.eprintf "phase %s\n"(match result with `Throw e->"throw:"^e|`Promise(`Error e)->"promise:"^e|`Promise(`Value(b,p,m,h))->Printf.sprintf "%d,%d,%d maps,%d"b p(List.length m)h);
   List.iter(fun(name,scope,args)->Printf.eprintf "%s [%s] %s\n"name scope(String.concat ","(List.map string_of_int args)))events in
  dump expected;dump actual;failwith "ELF segment policy differs"end
let inspect ?allocation ?reserve ?mutate ?count etype phoff how headers=
 List.iter(fun mode->List.iter(fun after->
  compare ~mode ~after ?allocation ?reserve ?mutate ?count etype phoff how headers;
  let _,events,_,_,_,_=run ~mode ~after ?allocation ?reserve ?mutate ?count true etype phoff how headers in
  for fault=0 to List.length events do compare ~fault ~mode ~after ?allocation ?reserve ?mutate ?count etype phoff how headers done
 )[false;true])[O.Return;O.Throw;O.Fail;O.Delay;O.Partial_throw;O.Partial_fail]
let ()=
 let ph=[header ~off:0 ~vaddr:0x4010 ~filesz:32 ~memsz:80();header ~flags:0 ~off:32 ~vaddr:0x4020 ~filesz:8 ~memsz:16()]in
 List.iter(fun etype->List.iter(fun how->inspect etype 4 how ph)[0;1;2;3;4])[0;2;3;42];
 List.iter(fun headers->inspect 2 4 0 headers)
 [[];[header ~typ:6()];[header ~typ:6 ~vaddr:0x1234();header()];[header ~off:20()];[header ~flags:0()]];
 inspect ~allocation:None 3 0 0 ph;inspect ~reserve:0 2 0 0 ph;inspect ~reserve:1 2 0 0 ph;
 inspect ~mutate:true 2 0 2 ph;inspect ~mutate:true 2 0 4 ph;
 List.iter(fun count->compare ~count 2 0 4 ph)[min_int;-1;0;1;8;max_int];
 let words=[min_int;min_int+1;-4097;-4096;-1;0;1;4095;4096;max_int-4095;max_int]in
 List.iter(fun address->List.iter(fun memsz->List.iter(fun etype->List.iter(fun how->
  compare etype address how[header ~vaddr:address ~off:address ~filesz:memsz ~memsz()]
 )[0;2;4])[2;3])words)words;
 let rng=Random.State.make[|0x454c46;0x534547|]in
 let word()=if Random.State.int rng 4=0 then List.nth words(Random.State.int rng(List.length words))else Random.State.int rng 65536-16384 in
 for _=1 to 2000 do
  let headers=List.init(Random.State.int rng 8)(fun _->header ~typ:(List.nth[0;1;1;1;3;6](Random.State.int rng 6))
    ~flags:(word())~off:(word())~vaddr:(word())~filesz:(word())~memsz:(word())())in
  compare (List.nth[0;2;3;42](Random.State.int rng 4))(word())(Random.State.int rng 5)headers
 done;
 List.iter(fun base->compare ~allocation:(Some base)3 4 0 ph)[min_int;-1;0;1;max_int];
 compare ~reserve:0 2 0 0[header ~vaddr:min_int()];
 compare 2 0 2(List.init 20000(fun _->header ~flags:0()));
 List.iter(fun how->compare ~mode:O.Pending ~cancel:true 2 0 how ph)[0;2;4];
 List.iter(fun original->
  (match run original 2 0 0 []with `Promise(`Error _),_,_,_,_,_->()|_->failwith "empty loads no longer fail as promise");
  (match run ~allocation:None original 3 0 0 ph with `Throw _,_,_,_,_,_->()|_->failwith "allocation failure newly protected");
  (match run ~reserve:0 original 2 0 0 ph with `Throw _,_,_,_,_,_->()|_->failwith "reservation failure newly protected");
  (match run ~mode:O.Throw original 2 0 0 ph with `Promise(`Error _),_,_,_,_,_->()|_->failwith "iter callback invocation unprotected")
 )[true;false];
 Printf.printf "PASS: %d ELF segment result/memory/reservation/space/effect/fault/unwrapped phase comparisons match original OCaml.\n" !checked

let () =
 let headers=[header ~off:4 (); header ~flags:0 ~off:16 ()] in
 List.iter (fun mode ->
  List.iter (fun how ->
   for fault = 0 to 20 do
    let old = run ~mode ~fault ~frozen:true false 2 4 how headers in
    let fresh = run ~mode ~fault false 2 4 how headers in
    incr checked;
    if old <> fresh then failwith "native segment adapter failure or Lwt context changed"
   done
  ) [0;2;4]
 ) [O.Return;O.Throw;O.Fail;O.Delay;O.Partial_throw;O.Partial_fail];
 Printf.printf "PASS: %d segment comparisons including frozen adapter failure and context traces.\n" !checked
