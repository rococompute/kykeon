module O=Ocaml_blk_reference
module A=Blk_policy_adapter
module P=Blk_policy
module T=Blk_test_trace
let checked=ref 0
let key:int Lwt.key=T.scope
let error=function T.Harness_failure _ as e->raise e|e->Printexc.to_string e
type operation=Load of int|Iter of int*int|Text of int*int|Guest of int*int*int|Pair of int
type case={operation:operation;sector:int;size:int;order:int list;cached:int list;
 modes:T.delivery list;mutation:int;cancel:int option;pending:bool;production:bool}
let base={operation=Load 0;sector=512;size=128*P.chunk;order=[];cached=[];modes=[];
 mutation=0;cancel=None;pending=false;production=false}
type implementation=Original|Frozen|Source
type device=Old of O.t|Adapter of A.t|New of Blk.t
let cache=function Old t->t.O.cache|Adapter t->t.A.cache|New t->t.Blk.cache
let order=function Old t->t.O.order|Adapter t->t.A.order|New t->t.Blk.order
let set_order device value=match device with Old t->t.O.order<-value|Adapter t->t.A.order<-value|New t->t.Blk.order<-value
let frozen_ops={A.native with
 A.find=(fun device index->T.Hashtbl.find_opt device.A.cache index);
 make=T.Cstruct.create;replace=(fun device index value->T.Hashtbl.replace device.A.cache index value);
 remove=(fun device index->T.Hashtbl.remove device.A.cache index);
 sub=T.Cstruct.sub;poke=T.poke_cstruct;bytes=T.Bytes.create;blit=T.Cstruct.blit_to_bytes;text=T.Bytes.unsafe_to_string}
let ops={P.Storage.native with
 P.op_find=(fun device index->T.Hashtbl.find_opt device.Blk.cache index);
 op_make=T.Cstruct.create;op_replace=(fun device index value->T.Hashtbl.replace device.Blk.cache index value);
 op_remove=(fun device index->T.Hashtbl.remove device.Blk.cache index);
 op_sub_block=T.Cstruct.sub;op_poke=T.poke_cstruct;op_bytes=T.Bytes.create;op_blit=T.Cstruct.blit_to_bytes;op_text=T.Bytes.unsafe_to_string}
let capture ?failure ?(fault=T.Injected 0)c implementation=
 let error e=
  if (e=fault && e!=fault) || (e=Division_by_zero && e!=Division_by_zero)
  then raise(T.Harness_failure"primitive exception identity changed");
  error e in
 T.enabled:=false;T.pending:=[];T.promises:=[];T.writes:=[];T.modes:=c.modes;T.read_number:=0;
 let device=match implementation with
 |Original->Old(O.v ~sector:c.sector ~size:c.size T.read)
 |Frozen->Adapter(A.create ~sector:c.sector ~size:c.size T.read)
 |Source->New(Blk.v ~sector:c.sector ~size:c.size T.read)in
 set_order device c.order;
 List.iter(fun index->let buffer=Cstruct.create 32 in Cstruct.memset buffer(index land 255);Hashtbl.replace(cache device)index buffer)c.cached;
 T.reset ?failure ~exception_:fault();
 let once=ref false in
 T.hook:=(fun name->match c.mutation,name with
 |1,"replace" when not !once->once:=true;set_order device(List.init 67 Fun.id)
 |2,"remove"->set_order device[-99]
 |3,"read"->set_order device(List.init 65(fun i->100+i))
 |4,"find" when not !once->once:=true;Hashtbl.clear(cache device)
 |6,"driver.wake"->set_order device(List.init 65(fun i->100+i))
 |_->());
 let load index=match device with Old t->O.load t index|Adapter t->if c.production then A.load t index else A.load_with frozen_ops t index
  |New t->if c.production then Blk.load t index else P.load_with ops t index in
 let iter offset size callback=match device with Old t->O.iter t offset size callback|Adapter t->if c.production then A.iter t offset size callback else A.iter_with frozen_ops t offset size callback
  |New t->if c.production then Blk.iter t offset size callback else P.iter_with ops t offset size callback in
 let text offset size=match device with Old t->O.read_string t offset size|Adapter t->if c.production then A.read_string t offset size else A.string_with frozen_ops t offset size
  |New t->if c.production then Blk.read_string t offset size else P.string_with ops t offset size in
 let guest offset size address=match device with Old t->O.read_into_guest t offset size address|Adapter t->if c.production then A.read_into_guest t offset size address else A.guest_with frozen_ops t offset size address
  |New t->if c.production then Blk.read_into_guest t offset size address else P.guest_with ops t offset size address in
 let stages=ref[]and observed=ref false in
 let drive render invoke=
  try
   let promise=Lwt.with_value key(Some 700)invoke in
   let rec go advances cancelled=
    match Lwt.state promise with
    |Lwt.Return value->stages:="return"::!stages;`Returned(render value)
    |Lwt.Fail e->stages:=("fail:"^error e)::!stages;`Failed(error e)
    |Lwt.Sleep->stages:="sleep"::!stages;
     if c.cancel=Some advances&&not cancelled then begin
      Lwt.with_value key(Some 999)(fun()->T.emit"driver.cancel"[];Lwt.cancel promise);go advances true
     end else if c.pending then(observed:=true;`Pending)
     else if advances>10000 then raise(T.Harness_failure"Blk driver exceeded scripted progress")
     else match !(T.pending)with []->raise(T.Harness_failure"Blk stalled without a scripted resolver")
      |wake::rest->let wake,rest=if c.mutation=5 then
        match List.rev !(T.pending)with last::earlier->last,List.rev earlier|[]->assert false
        else wake,rest in
       T.pending:=rest;Lwt.with_value key(Some 999)wake;go(advances+1)cancelled in
   go 0 false
  with T.Harness_failure _ as e->raise e|e->`Thrown(error e)in
 let result=match c.operation with
 |Load index->drive(fun buffer->
   let alias=match Hashtbl.find_opt(cache device)index with Some cached->buffer==cached|None->false in
   [string_of_bool alias;Cstruct.to_string buffer])(fun()->load index)
 |Iter(offset,size)->drive(fun()->[])(fun()->iter offset size(fun buffer start count destination->T.emit"callback"(T.view buffer@[start;count;destination])))
 |Text(offset,size)->drive(fun text->[text])(fun()->text offset size)
 |Guest(offset,size,address)->drive(fun()->[])(fun()->guest offset size address)
 |Pair index->drive(fun(a,b)->[string_of_bool(a==b);Cstruct.to_string a;Cstruct.to_string b])
   (fun()->let a=load index in let b=load index in Lwt.both a b)in
 T.enabled:=false;T.hook:=(fun _->());
 let entries=Hashtbl.fold(fun index buffer acc->(index,buffer.Cstruct.off,Cstruct.to_string buffer)::acc)(cache device)[]|>List.sort compare in
 let promises=List.map(fun promise->match Lwt.state promise with Lwt.Return()->"return"|Lwt.Fail e->"fail:"^error e|Lwt.Sleep->"sleep")!(T.promises)in
 let events=if c.production then[]else List.rev !(T.events)in
 (result,List.rev !stages,!observed),events,(entries,order device,List.rev !(T.writes),promises,!(T.read_number))
let check ?failure ?fault c=
 let old=capture ?failure ?fault c Original in
 let frozen=capture ?failure ?fault c Frozen and fresh=capture ?failure ?fault c Source in
 incr checked;if old<>fresh || frozen<>fresh then begin
  Printf.eprintf"Blk mismatch #%d sector=%d size=%d mutation=%d failure=%s\n" !checked c.sector c.size c.mutation(match failure with None->"none"|Some n->string_of_int n);
  let dump((result,stages,_),events,(_,order,_,_,_))=
   Printf.eprintf" result=%s stages=%s order=%s\n"(match result with `Returned _->"return"|`Failed e->"fail:"^e|`Thrown e->"throw:"^e|`Pending->"pending")
   (String.concat","stages)(String.concat","(List.map string_of_int order));
   List.iter(fun(name,values,scope)->Printf.eprintf" %s [%s] scope=%s\n"name(String.concat","(List.map string_of_int values))(match scope with None->"none"|Some n->string_of_int n))events in
  dump old;dump frozen;dump fresh;failwith"Blk differs from frozen original"end;old
let contract label value=incr checked;if not value then failwith("Blk contract: "^label)
(* Compile witnesses cover the original polymorphic ignored callback result
   and the public record ABI, not just string-returning command clients. *)
let _old_iter:O.t->int->int->(Cstruct.t->int->int->int->bool)->unit Lwt.t=O.iter
let _new_iter:Blk.t->int->int->(Cstruct.t->int->int->int->bool)->unit Lwt.t=Blk.iter
let contracts()=
 let((result,stages,_),events,(_,order,_,_,reads))=check{base with sector=0;operation=Load 0;cached=[0];order=[0]}in
 contract"cache hit skips invalid sector, allocation and recency update"
  (stages=["return"]&&List.map(fun(n,_,_)->n)events=["find"]&&order=[0]&&reads=0&&match result with `Returned("true"::_)->true|_->false);
 let((_,_,_),_,(cache,order,_,_,_))=check{base with order=List.init 64(fun _->0)}in
 contract"duplicate dropped key evicts the freshly inserted cache entry"(cache=[]&&List.length order=64&&List.for_all((=)0)order);
 List.iter(fun reverse->let((result,_,_),_,(cache,order,_,_,reads))=check{base with operation=Pair 0;modes=[T.Later;T.Later];mutation=(if reverse then 5 else 0)}in
  contract"concurrent misses remain independent and completion order wins"
   (reads=2&&order=[0;0]&&(match result with `Returned["false";_;_]->true|_->false)&&
    match cache with [(0,0,text)]->String.get text 0=(if reverse then '\000'else '\001')|_->false)
 )[false;true];
 let(_,_,(_,live_order,_,_,_))=check{base with operation=Load 99;modes=[T.Later];mutation=6}in
 contract"read completion uses order mutated during its wait"(live_order=99::List.init 63(fun i->100+i));
 let((_,_,_),events,(cache,order,_,_,_))=check{base with operation=Guest(0,P.big,4096);cached=[0];order=[0]}in
 contract"aligned large read bypasses cache without touching its order"
  (order=[0]&&List.map(fun(k,_,_)->k)cache=[0]&&not(List.exists(fun(n,_,_)->n="find"||n="replace")events));
 let((_,_,_),events,(_,_,_,_,reads))=check{base with operation=Text(0,0)}in
 contract"zero text still allocates then maps contents"(reads=0&&List.map(fun(n,_,_)->n)events=["bytes";"text"]);
 let((_,_,_),events,_)=check{base with sector=0;operation=Guest(0,0,7)}in
 contract"nonpositive guest read skips zero-sector failure"(events=[]);
 let((result,_,_),events,_)=check{base with sector=0;operation=Guest(0,1,7)}in
 contract"positive guest read fails zero modulo before cache access"(events=[]&&result=`Thrown"Division_by_zero");
 let targeted={base with operation=Text(P.chunk-1,4)}in
 let(_,events,_)=check targeted in
 let rec locate ordinal wanted=function []->raise(T.Harness_failure("missing "^wanted))|(name,_,_)::rest->if name=wanted then ordinal else locate(ordinal+1)wanted rest in
 let failure=locate 0 "blit"events in
 let((result,stages,_),_,_)=check ~failure targeted in
 contract"immediate blit fault escapes before string map installation"(stages=[]&&match result with `Thrown _->true|_->false);
 let delayed={targeted with modes=[T.Later]}in let(_,events,_)=check delayed in
 let failure=locate 0 "blit"events in let((result,stages,_),_,_)=check ~failure delayed in
 contract"delayed blit fault rejects the original bind"(List.hd stages="sleep"&&match result with `Failed _->true|_->false);
 let eviction={base with order=List.init 67 Fun.id;cached=List.init 70 Fun.id;operation=Load 99}in
 let(_,events,_)=check eviction in
 let rec remove_fault ordinal=function []->raise(T.Harness_failure("missing eviction: "^String.concat ";"(List.map(fun(n,v,_)->n^":"^String.concat ","(List.map string_of_int v))events)))|(name,values,_)::rest->
  if name="remove"&&values=[65]then ordinal else remove_fault(ordinal+1)rest in
 let failure=remove_fault 0 events in let(_,_,(cache,order,_,_,_))=check ~failure eviction in
 contract"eviction fault preserves prior removals and untrimmed order"
  (order=99::List.init 67 Fun.id&&not(List.exists(fun(k,_,_)->k=63)cache)&&not(List.exists(fun(k,_,_)->k=64)cache)&&List.exists(fun(k,_,_)->k=65)cache);
 List.iter(fun operation->ignore(check{base with operation;modes=[T.Later;T.Later];cancel=Some 1}))
  [Iter(P.chunk-1,4);Text(P.chunk-1,4);Guest(0,2*P.big,7)];
 List.iter(fun old->let escaped=try ignore(capture{base with modes=[T.Parked]}old);false with T.Harness_failure _->true in
  contract"unscripted stalls escape program observations"escaped)[Original;Frozen;Source]
let alias_contracts()=
 let reader _ _=raise(T.Harness_failure"cached read called the driver")in
 let frozen=A.create ~size:P.chunk ~sector:512 reader in
 let current=Blk.v ~size:P.chunk ~sector:512 reader in
 contract"the labelled factory keeps the exact reader and a fresh cache"
  (frozen.A.read_sectors==reader&&current.Blk.read_sectors==reader&&
   Hashtbl.length frozen.A.cache=0&&Hashtbl.length current.Blk.cache=0);
 let buffer=Cstruct.of_string "abc"in
 Hashtbl.replace frozen.A.cache 0 buffer;
 Hashtbl.replace current.Blk.cache 0 buffer;
 let bytes=Bytes.create 3 in
 let frozen_ops={A.native with A.bytes=(fun _->bytes)}in
 let source_ops={P.Storage.native with P.op_bytes=(fun _->bytes)}in
 let text=function
 |Lwt.Return text->text
 |_->raise(T.Harness_failure"cached byte read did not settle")in
 let frozen_text=text(Lwt.state(A.string_with frozen_ops frozen 0 3))in
 let source_text=text(Lwt.state(P.string_with source_ops current 0 3))in
 contract"converted Cstruct bytes preserve the output string alias"
  (frozen_text==source_text&&frozen_text="abc");
 Bytes.set bytes 1 'z';
 contract"mutating the output bytes is visible through both returned strings"
  (frozen_text="azc"&&source_text="azc");
 let skipped _ _ _ _=raise(T.Harness_failure"empty iteration called the callback")in
 contract"empty iterations and guest reads return the original ready unit promise"
  (A.iter frozen 0 0 skipped==Lwt.return_unit&&Blk.iter current 0 0 skipped==Lwt.return_unit&&
   A.read_into_guest frozen 0 0 7==Lwt.return_unit&&Blk.read_into_guest current 0 0 7==Lwt.return_unit)
let root_buffer_lifetime () =
  let waiting = Queue.create () in
  let read sector buffer =
    let promise, wake = Lwt.task () in
    Queue.add (sector, buffer, wake) waiting;
    promise
  in
  let disk = Blk.root_device ~sector:512 ~size:(4 * P.big) read in
  let first = Blk.read_root_into_guest disk 0 (2 * P.big) 0 in
  let second = Blk.read_root_into_guest disk (2 * P.big) (2 * P.big) 0 in
  let next expected_sector =
    let sector, buffer, wake = Queue.take waiting in
    contract "root reads the next full block" (sector = expected_sector);
    buffer, wake
  in
  let first_buf, wake_first = next 0 in
  let second_buf, wake_second = next (2 * P.big / 512) in
  contract "concurrent root reads have independent scratch" (first_buf != second_buf);
  let finish original wake sector =
    Cstruct.memset original 1;
    Lwt.wakeup wake ();
    let reused, wake = next sector in
    contract "sequential root reads reuse their own scratch" (reused == original);
    Cstruct.memset reused 2;
    Lwt.wakeup wake ()
  in
  finish first_buf wake_first (P.big / 512);
  finish second_buf wake_second (3 * P.big / 512);
  contract "both root reads finish" (Lwt.state first = Lwt.Return () && Lwt.state second = Lwt.Return ())

let readonly_root_view () =
  let size = 2 * P.chunk in
  let image = Cstruct.create size in
  Cstruct.memset image 65;
  let reads = ref 0 in
  let reader _ buf = incr reads; Cstruct.memset buf 66; Lwt.return_unit in
  let mounted = Blk.root_device ~sector:512 ~size reader in
  let other = Blk.v ~sector:512 ~size reader in
  let text disk pos = match Lwt.state (Blk.read_string disk pos 2) with
    | Lwt.Return s -> s | _ -> failwith "expected an immediate root read" in
  Blk.register_root_view mounted (Some image);
  let copied = text mounted (size - 2) in
  Cstruct.set_uint8 image (size - 1) 90;
  contract "returned text owns its bytes" (copied = "AA" && text mounted (size - 2) = "AZ");
  contract "mapped text skips the block reader" (!reads = 0);
  contract "separate device of the same size reads its own bytes" (text other 0 = "BB" && !reads = 1);
  T.writes := [];
  let p = Blk.read_root_into_guest mounted (P.chunk - 1) 3 7 in
  contract "guest copy uses bounded chunks across a block boundary"
    (Lwt.state p = Lwt.Return () && List.rev !T.writes = [7,"A"; 8,"AA"]);
  Blk.register_root_view mounted (Some (Cstruct.sub image 0 3));
  contract "mismatched mapping size falls back" (text mounted 0 = "BB" && !reads = 2);
  Blk.register_root_view mounted None;
  contract "clearing the mapping restores disk reads" (text mounted (size - 2) = "BB" && !reads = 3)

let gc()=Gc.full_major();Gc.full_major()
let[@inline never] suspended_guest implementation=
 T.enabled:=false;T.pending:=[];T.promises:=[];T.writes:=[];T.read_number:=0;T.modes:=[T.Later;T.Later];
 T.hook:=(fun _->());T.fault_at:=None;
 let first=Weak.create 1 and second=Weak.create 1 and device_weak=Weak.create 1 and calls=ref 0 in
 let reader sector buffer=let weak=if !calls=0 then first else second in incr calls;
  Weak.set weak 0(Some buffer);T.read sector buffer in
 let promise=match implementation with
  |Original->let device=O.v ~sector:512 ~size:(2*P.big)reader in
   Weak.set device_weak 0(Some(Obj.repr device));O.read_into_guest device 0(2*P.big)7
  |Frozen->let device=A.create ~sector:512 ~size:(2*P.big)reader in
   Weak.set device_weak 0(Some(Obj.repr device));A.read_into_guest device 0(2*P.big)7
  |Source->let device=Blk.v ~sector:512 ~size:(2*P.big)reader in
   Weak.set device_weak 0(Some(Obj.repr device));Blk.read_into_guest device 0(2*P.big)7 in
 first,second,device_weak,promise
let[@inline never] wake_first()=match !(T.pending)with wake::rest->T.pending:=rest;wake()|[]->raise(T.Harness_failure"missing first weak wake")
let weak_contracts()=List.iter(fun old->
 let first,second,device,promise=suspended_guest old in gc();
 contract"active bypass buffer survives its device wait"(Weak.check first 0);
 wake_first();T.promises:=[];gc();
 contract"consumed bypass buffer is released during following wait"(not(Weak.check first 0)&&Weak.check second 0&&Weak.check device 0);
 Lwt.cancel promise;T.pending:=[];T.promises:=[];gc();
 contract"cancellation releases the remaining bypass buffer"(not(Weak.check second 0)&&not(Weak.check device 0)&&match Lwt.state promise with Lwt.Fail Lwt.Canceled->true|_->false)
 )[Original;Frozen;Source]
let[@inline never] suspended_text frozen=
 let bytes_weak=Weak.create 1 in
 let bytes size=let buffer=Bytes.create size in Weak.set bytes_weak 0(Some buffer);buffer in
 let pending,_=Lwt.task()in
 let read _ _=pending in
 let result=if frozen then
   A.string_with {A.native with A.bytes=bytes} (A.create ~sector:512 ~size:P.chunk read) 0 1
  else
   P.string_with {P.Storage.native with P.op_bytes=bytes} (Blk.v ~sector:512 ~size:P.chunk read) 0 1 in
 bytes_weak,result
let text_lifetimes()=List.iter(fun frozen->
 let bytes,promise=suspended_text frozen in
 gc();
 contract"the string output buffer stays live while primitive reads are pending"
  (Weak.check bytes 0&&Lwt.state promise=Lwt.Sleep);
 Lwt.cancel promise;gc();
 contract"cancelling the read releases the output bytes and rejects with Canceled"
  (not(Weak.check bytes 0)&&match Lwt.state promise with Lwt.Fail Lwt.Canceled->true|_->false)
 )[true;false]
let resource_contracts()=
 List.iter(fun old->T.enabled:=false;T.hook:=(fun _->());T.pending:=[];T.promises:=[];T.modes:=[];
  let items=List.init 1000000 Fun.id in
  let promise,order=if old then let device=O.v ~sector:512 ~size:P.chunk T.read in device.order<-items;
    O.load device(-1),(fun()->device.O.order)
   else let device=Blk.v ~sector:512 ~size:P.chunk T.read in device.order<-items;
    Blk.load device(-1),(fun()->device.Blk.order)in
  contract"million-entry public cache order traverses and prunes without stack growth"
   (List.length(order())=64&&match Lwt.state promise with Lwt.Return _->true|_->false)
 )[true;false]
let ()=
 ignore(check base);
 List.iter(fun operation->List.iter(fun modes->ignore(check{base with operation;modes}))
 [[];[T.Fail];[T.Throw];[T.Later];[T.Later_fail]])
 [Load 0;Load 1;Iter(0,32);Iter(P.chunk-1,3);Text(0,0);Text(17,33);Guest(0,P.big,4096);Guest(1,513,4096);Pair 0];
 List.iter(fun sector->List.iter(fun size->List.iter(fun index->ignore(check{base with sector;size;operation=Load index}))
 [min_int;max_int;-1;0;1;63;64;65])[-1;0;1;P.chunk-1;P.chunk;max_int])
 [min_int;max_int;-512;-1;0;1;3;512;4096];
 List.iter(fun count->List.iter(fun mutation->List.iter(fun modes->ignore(check{base with order=List.init count Fun.id;cached=List.init 70 Fun.id;operation=Load 99;mutation;modes}))
 [[];[T.Later]])[0;1;2;3;6])[0;1;63;64;65;128];
 List.iter(fun operation->List.iter(fun size->List.iter(fun offset->ignore(check{base with operation=operation offset size}))
 [min_int;max_int;-P.chunk;-1;0;1;P.chunk-1;P.chunk;P.chunk+1])[-1;0;1;513;P.chunk+1])
 [(fun offset size->Iter(offset,size));(fun offset size->Text(offset,size));(fun offset size->Guest(offset,size,max_int))];
 List.iter(fun operation->List.iter(fun sector->ignore(check{base with sector;operation;cached=[0]}))
 [0;1;512;4096])[Load 0;Iter(0,1);Text(0,1);Guest(0,1,7)];
 List.iter(fun operation->ignore(check{base with operation;modes=[T.Later;T.Later];cancel=Some 0});
  ignore(check{base with operation;modes=[T.Parked];pending=true});
  ignore(check{base with operation;modes=[T.Parked];pending=true;cancel=Some 0}))
 [Load 0;Iter(0,P.chunk+1);Text(0,P.chunk+1);Guest(0,P.big+1,7);Pair 0];
 let targeted=[base;{base with modes=[T.Later]};{base with operation=Iter(P.chunk-1,4)};
  {base with operation=Text(P.chunk-1,4);modes=[T.Later;T.Now]};
  {base with operation=Guest(0,P.big+P.chunk+1,4096);modes=[T.Later;T.Later]};
  {base with order=List.init 67 Fun.id;cached=List.init 70 Fun.id;operation=Load 99};
  {base with operation=Pair 0;modes=[T.Later;T.Later]}]in
 List.iter(fun c->let(_,events,_)=check c in List.iteri(fun failure(name,_,_)->
  if not(String.starts_with ~prefix:"driver."name)then List.iter(fun fault->ignore(check ~failure ~fault c))
   [T.Injected 77;Invalid_argument"Blk primitive fault"])events)targeted;
 let rng=Random.State.make[|0x424c4b;1729|]in
 for _=1 to 1500 do
  let offset=Random.State.int rng(2*P.chunk)-1024 and size=Random.State.int rng 2048-1 in
  let operation=match Random.State.int rng 4 with 0->Load(Random.State.int rng 8-1)|1->Iter(offset,size)|2->Text(offset,size)|_->Guest(offset,size,Random.State.bits rng)in
  ignore(check{base with operation;sector=List.nth[0;1;3;512;4096](Random.State.int rng 5);
   modes=List.nth[[];[T.Later];[T.Fail];[T.Throw];[T.Later_fail]](Random.State.int rng 5)})
 done;
 List.iter(fun operation->List.iter(fun modes->ignore(check{base with operation;modes;production=true}))
 [[];[T.Fail];[T.Throw];[T.Later];[T.Later_fail]])
 [Load 0;Iter(P.chunk-1,3);Text(17,33);Guest(0,P.big+1,4096);Guest(1,513,4096);Pair 0];
 contracts();alias_contracts();weak_contracts();text_lifetimes();resource_contracts();root_buffer_lifetime();readonly_root_view();
 Printf.printf"PASS: %d Blk cache/read/partial-fault/promise/cancellation/production comparisons\n" !checked
