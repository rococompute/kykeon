open Lwt.Infix
module T=Vfs_content_trace
module A=Vfs_content_adapter
module P=Vfs_content
module Fresh=struct
 include Vfs
 let disk : unit option ref = ref None
 let operations()=let ops=content_operations()in {ops with P.length=T.Bytes.length;text_length=T.string_length;
  make_bytes=T.Bytes.make;of_string=T.Bytes.of_string;substring=T.Bytes.sub_string;
  fill=T.Bytes.fill;blit=T.Bytes.blit;poke=T.Guest.poke_sub;
  disk=(fun () -> !disk);disk_read_string=T.Blk.read_string;disk_read_guest=T.Blk.read_into_guest}
 let size n=P.size(operations())n let s_ifmt n=P.mode(operations())n let dtype n=P.dtype(operations())n
 let to_mem n=P.to_mem(operations())n let read_string n=P.read_string(operations())n
 let pread_guest n p a l=P.pread_guest(operations())n p a l
 let ensure_cap record need=P.ensure_cap(operations())(match record with Mem _->Some record|Disk _->None)need
 let write_bytes n p src off l=P.write_bytes(operations())n p src off l
 let truncate n l=P.truncate(operations())n l
 let new_file ?(mode=Vfs_content.default_file_mode)text=P.new_file(operations())mode text
 let write_file path text=Vfs_content.write_file Vfs.install(fun text->new_file text)path text
end
module Frozen=struct
 include Vfs
 let disk = Fresh.disk
 let frozen_operations ops=
  {A.kind=ops.P.kind;buffer=ops.buffer;size=ops.mem_size;length=ops.length;text_length=ops.text_length;
   make_bytes=ops.make_bytes;of_string=ops.of_string;substring=ops.substring;fill=ops.fill;
   blit=ops.blit;set_buffer=ops.put_buffer;set_size=ops.put_size;store_memory=ops.store_memory;
   make_file=ops.make_file;clock=ops.clock;set_mtime=ops.put_mtime;poke=ops.poke;disk=ops.disk;
   read_string=ops.disk_read_string;read_guest=ops.disk_read_guest;error=ops.error}
 let operations()=frozen_operations(Fresh.operations())
 let size n=A.size(operations())n let s_ifmt n=A.mode(operations())n let dtype n=A.dtype(operations())n
 let to_mem n=A.to_mem(operations())n let read_string n=A.read_string(operations())n
 let pread_guest n p a l=A.pread_guest(operations())n p a l
 let ensure_cap record need=A.ensure_cap(operations())(match record with Mem _->Some record|Disk _->None)need
 let write_bytes n p src off l=A.write_bytes(operations())n p src off l
 let truncate n l=A.truncate(operations())n l
 let new_file ?(mode=Vfs_content.default_file_mode)text=A.new_file(operations())mode text
 let write_file path text=Vfs_content.write_file Vfs.install(fun text->new_file text)path text
end
module type FS=sig
 type data=Disk of{off:int;size:int}|Mem of{mutable b:bytes;mutable size:int}
 type kind=File of{mutable data:data}|Dir of(string,node)Hashtbl.t|Symlink of string|Chr of string|Builtin of string
 and node={ino:int;mutable kind:kind;mutable mode:int;mutable mtime:float;mutable nlink:int}
 val root:node
 val next_ino:int ref val disk:unit option ref val now:(unit->float)ref
 exception Err of int
 val mk:kind->int->node val size:node->int val s_ifmt:node->int val dtype:node->int
 val to_mem:node->bytes Lwt.t val read_string:node->string Lwt.t
 val pread_guest:node->int->int->int->int Lwt.t val ensure_cap:data->int->unit
 val write_bytes:node->int->bytes->int->int->int Lwt.t val truncate:node->int->unit Lwt.t
 val new_file:?mode:int->string->node
 val write_file:string->string->unit
end
module Test(F:FS)=struct
 let exception_text=function F.Err n->"Err:"^string_of_int n|e->Printexc.to_string e
 let observe f=try Ok(f())with e->Error(exception_text e)
 let promise_view promise=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->"fail:"^exception_text e|Lwt.Sleep->"sleep"
 let data_snapshot=function F.Disk{off;size}->Printf.sprintf"disk:%d:%d"off size|F.Mem{b;size}->Printf.sprintf"mem:%d:%d:%s"(T.id b)size(Bytes.to_string b)
 let kind_snapshot=function F.File{data}->"file:"^data_snapshot data|F.Dir h->"dir:"^string_of_int(Hashtbl.length h)|F.Symlink t->"link:"^t|F.Chr t->"chr:"^t|F.Builtin t->"builtin:"^t
 let node_snapshot n=n.F.ino,n.mode,n.mtime,n.nlink,kind_snapshot n.kind
 let run ?fault ?(fault_kind=0) ?(kind=0) ?(mode=0) ?(with_disk=true) ?(pos=1) ?(count=3) ?(soff=0)
  ?(stored_size=4) ?(capacity=8) ?(mutation=0) ?(source_alias=false) ?(cancel=false) ?(payload="disk\000data") ?(file_mode=0o644) operation=
  T.reset();F.root.kind<-F.Dir(Hashtbl.create 16);F.next_ino:=F.root.ino;F.disk:=(if with_disk then Some()else None);
  let initial_buffer=Bytes.init(max 0 capacity)(fun i->Char.chr(65+i mod 26))in ignore(T.id initial_buffer);
  let initial_data=F.Mem{b=initial_buffer;size=stored_size}in
  let chosen=match kind with 0->F.File{data=initial_data}|1->F.File{data=F.Disk{off=17;size=stored_size}}
   |2->F.Dir(Hashtbl.create 1)|3->F.Symlink "target"|4->F.Chr"null"|_->F.Builtin"sh"in
  let node=F.mk chosen file_mode in let captured=node.kind in
  let source=if source_alias then initial_buffer else Bytes.of_string "source\000bytes"in ignore(T.id source);
  let alt=Bytes.of_string "alternate buffer"in ignore(T.id alt);
  let raw_string=ref None and raw_guest=ref None and pending=ref[]and now=ref 0 in
  let perform name compute=
   T.emit(name^".start");
   let finish()=T.emit(name^".finish");compute()in
   let promise=match mode with 0->Lwt.return(finish())|1->Lwt.pause()>|=finish|2->Lwt.fail(Failure(name^" failed"))
    |3->failwith(name^" threw")|4->Lwt.pause()>>=fun()->T.emit(name^".reject");Lwt.fail(Failure(name^" rejected"))|_->fst(Lwt.task())in
   pending:=(name,(fun()->promise_view promise))::!pending;promise in
  T.read_string:=(fun off size->let promise=perform(Printf.sprintf"disk-string:%d:%d"off size)(fun()->payload)in raw_string:=Some promise;promise);
  T.read_guest:=(fun off size addr->let promise=perform(Printf.sprintf"disk-guest:%d:%d:%d"off size addr)(fun()->())in raw_guest:=Some promise;promise);
  F.now:=(fun()->T.emit("clock:"^string_of_int !now);incr now;float_of_int !now);
  let once=ref false in
  T.on_event:=(fun event->
   let starts prefix=String.starts_with ~prefix event in
   if not !once then begin
    let trigger=match mutation with 1|2|3->starts"disk-"&&String.ends_with ~suffix:".finish"event
     |4|5|6->starts"make:"|7->starts"blit:"|8->starts"clock:"|_->false in
    if trigger then begin once:=true;match mutation with
     |1->node.kind<-F.Chr"changed"
     |2->(match captured with F.File file->file.data<-F.Mem{b=alt;size=5}|_->())
     |3->node.kind<-F.File{data=F.Mem{b=alt;size=5}}
     |4->(match initial_data with F.Mem memory->memory.b<-alt|_->())
     |5->(match initial_data with F.Mem memory->memory.size<-2|_->())
     |6->(match initial_data with F.Mem memory->memory.size<-20|_->())
     |7->(match captured with F.File file->file.data<-F.Disk{off=99;size=9}|_->())
     |8->node.kind<-F.Builtin"clock-change"
     |_->()
    end
   end);
  T.fault:=fault;T.inject:=(fun()->match fault_kind with 0->raise T.Fault|1->failwith"content injected"|2->invalid_arg"content injected"|3->raise(F.Err 21)|_->raise T.Allocation_failure);
  let returned=ref None and alias=ref false in
  let call f render=
   match try `Promise(f())with e->`Thrown(exception_text e)with
   |`Thrown e->"throw",Error e
   |`Promise promise->let state=promise_view promise in
    (match !raw_string with Some raw->alias:=Obj.repr promise==Obj.repr raw|_->());
    if cancel||mode=5 then Lwt.cancel promise;
    state,observe(fun()->render(Lwt_main.run promise))in
  let result=Lwt.with_value T.context(Some 12)(fun()->match operation with
   |0->"sync",observe(fun()->string_of_int(F.size node))
   |1->"sync",observe(fun()->string_of_int(F.s_ifmt node))
   |2->"sync",observe(fun()->string_of_int(F.dtype node))
   |3->call(fun()->F.to_mem node)(fun b->returned:=Some b;Printf.sprintf"buffer:%d:%s"(T.id b)(Bytes.to_string b))
   |4->call(fun()->F.read_string node)Fun.id
   |5->call(fun()->F.pread_guest node pos 123 count)string_of_int
   |6->"sync",observe(fun()->F.ensure_cap initial_data count;"capacity")
   |7->call(fun()->F.write_bytes node pos source soff count)string_of_int
   |8->call(fun()->F.truncate node count)(fun()->"truncated")
   |9->"sync",observe(fun()->let n=F.new_file ~mode:file_mode payload in node.kind<-n.kind;node.mtime<-n.mtime;string_of_int n.ino)
   |_->"sync",observe(fun()->F.write_file "/created/file"payload;match F.root.kind with
     |F.Dir h->let dir=Hashtbl.find h "created"in(match dir.kind with F.Dir h->kind_snapshot(Hashtbl.find h "file").kind|_->"not dir")|_->"bad root"))in
  let returned_alias=Option.map(fun b->b==initial_buffer,match node.kind with F.File{data=F.Mem m}->b==m.b|_->false)!returned in
  result,List.rev !(T.events),node_snapshot node,kind_snapshot captured,data_snapshot initial_data,
   Bytes.to_string initial_buffer,Bytes.to_string source,!alias,returned_alias,!(F.next_ino),!now,List.rev_map(fun(name,f)->name,f())!pending
end
module Old=Test(Ocaml_vfs_content_reference)
module New=Test(Fresh)
module Adapter=Test(Frozen)
let checked=ref 0
let check ?fault ?fault_kind ?kind ?mode ?with_disk ?pos ?count ?soff ?stored_size ?capacity ?mutation ?source_alias ?cancel ?payload ?file_mode operation=
 let old=Old.run ?fault ?fault_kind ?kind ?mode ?with_disk ?pos ?count ?soff ?stored_size ?capacity ?mutation ?source_alias ?cancel ?payload ?file_mode operation in
 let frozen=Adapter.run ?fault ?fault_kind ?kind ?mode ?with_disk ?pos ?count ?soff ?stored_size ?capacity ?mutation ?source_alias ?cancel ?payload ?file_mode operation in
 let fresh=New.run ?fault ?fault_kind ?kind ?mode ?with_disk ?pos ?count ?soff ?stored_size ?capacity ?mutation ?source_alias ?cancel ?payload ?file_mode operation in
 if old<>frozen then failwith "independent original and exact frozen adapter disagree";
 incr checked;if old<>fresh then begin
  Printf.eprintf"VFS content mismatch #%d op=%d kind=%d mode=%d pos=%d count=%d fault=%s mutation=%d\n" !checked operation(Option.value kind~default:0)(Option.value mode~default:0)(Option.value pos~default:1)(Option.value count~default:3)(match fault with None->"none"|Some n->string_of_int n)(Option.value mutation~default:0);
  let orv,oe,_,_,_,_,_,_,_,_,_,_=old and nrv,ne,_,_,_,_,_,_,_,_,_,_=fresh in
  let result(a,b)=a^":"^(match b with Ok s->s|Error e->e)in Printf.eprintf"old=%s new=%s\n"(result orv)(result nrv);
  let rec first i l r=match l,r with a::aa,b::bb when a=b->first(i+1)aa bb|a::_,b::_->Printf.eprintf"event %d old=%S new=%S\n"i a b|_->Printf.eprintf"event lengths %d/%d\n"(List.length oe)(List.length ne)in first 0 oe ne;failwith"VFS content differs"end
let exact_scopes () =
 let reason=Failure "storage exception identity" in
 let node=Vfs.mk (Vfs.File {data=Vfs.Disk {off=12;size=8}}) 0o600 in
 let nonfile=Vfs.mk (Vfs.Symlink "target") 0o600 in
 List.iter(fun frozen ->
  let raw,wake=Lwt.task() in
  let ops={ (Vfs.content_operations()) with P.disk=(fun()->Some());
    disk_read_string=(fun _ _ _->raw); disk_read_guest=(fun _ _ _ _->assert false);
    error=(fun _->reason)} in
  let read ops=(if frozen then A.read_string(Frozen.frozen_operations ops) else P.read_string ops) in
  let memory ops=(if frozen then A.to_mem(Frozen.frozen_operations ops) else P.to_mem ops) in
  let write ops=(if frozen then A.write_bytes(Frozen.frozen_operations ops) else P.write_bytes ops) in
  let expect_throw f=
   if not(try ignore(f());false with caught->caught==reason) then
    failwith "storage throw phase or exception identity changed" in
  let expect_rejection promise=match Lwt.state promise with
   |Lwt.Fail caught when caught==reason->()
   |_->failwith "storage rejection phase or exception identity changed" in
  if read ops node!=raw then failwith "direct disk read changed promise identity";
  let mapped=memory ops node in
  Lwt.wakeup_exn wake reason;
  expect_rejection mapped;
  expect_rejection(read ops nonfile);
  expect_throw(fun()->memory ops nonfile);
  let throwing={ops with P.disk_read_string=(fun _ _ _->raise reason)} in
  expect_throw(fun()->read throwing node);
  expect_throw(fun()->memory throwing node);
  expect_throw(fun()->write throwing node 0 (Bytes.of_string "x") 0 1)
 )[true;false];
 Printf.printf "PASS: exact disk promise, synchronous exception and mapped rejection identities\n"

let pending_owners () =
 let scenario frozen finish =
  let key=Lwt.new_key () and events=ref [] in
  let weak_node=Weak.create 1 and weak_source=Weak.create 1 and weak_disk=Weak.create 1 in
  let pending,wake=Lwt.task() in
  let collect stage =
   Gc.full_major();Gc.full_major();
   events:=(stage,Weak.check weak_node 0,Weak.check weak_source 0,Weak.check weak_disk 0,Lwt.get key):: !events in
  let[@inline never] start () =
   let node=Vfs.mk(Vfs.File {data=Vfs.Disk {off=3;size=4}}) 0o600 in
   let source=Bytes.of_string "some borrowed bytes" in
   Weak.set weak_node 0 (Some node);
   Weak.set weak_source 0 (Some source);
   let base=Vfs.content_operations() in
   let ops={base with P.disk=(fun()->
     let disk=Bytes.create 1024 in Weak.set weak_disk 0 (Some disk);Some disk);
     disk_read_string=(fun disk _ _->collect "provider";ignore(Sys.opaque_identity disk);pending);
     disk_read_guest=(fun _ _ _ _->assert false);
     of_string=(fun text->collect "load";Bytes.of_string text);
     clock=(fun()->collect "clock";1.)} in
   Lwt.with_value key (Some 31) (fun ()->
    if frozen then A.write_bytes(Frozen.frozen_operations ops) node 0 source 0 4
    else P.write_bytes ops node 0 source 0 4)
  in
  let mapped=start() in
  collect "pending";
  Lwt.with_value key (Some 78) (fun ()->
   match finish with
   |0->Lwt.wakeup wake "disk"
   |1->Lwt.wakeup_exn wake (Failure "reject")
   |_->Lwt.cancel mapped);
  collect "settled";
  ignore(Sys.opaque_identity mapped);
  List.rev !events
 in
 List.iter(fun finish->
  let frozen=scenario true finish and source=scenario false finish in
  if frozen<>source then begin
   let render label observations=
    List.iter(fun(stage,node,bytes,disk,key)->
     Printf.eprintf "%s finish=%d stage=%s node=%b bytes=%b disk=%b context=%s\n"
      label finish stage node bytes disk (Option.fold~none:"none"~some:string_of_int key)) observations in
   render "frozen" frozen;
   render "source" source;
   failwith "VFS nested update lifetime or saved Lwt context"
  end
 )[0;1;2];
 Printf.printf "PASS: nested update Weak owners and Lwt context through settlement, rejection and cancellation\n"

let ()=
 exact_scopes();
 pending_owners();
 for operation=0 to 10 do for kind=0 to 5 do for mode=0 to 5 do List.iter(fun with_disk->check ~kind ~mode ~with_disk operation)[false;true]done done done;
 for operation=3 to 10 do for mutation=0 to 8 do for kind=0 to 1 do for mode=0 to 1 do check ~kind ~mode ~mutation ~pos:10~count:3 operation done done done done;
 List.iter(fun kind->for operation=0 to 10 do List.iter(fun pos->List.iter(fun count->check ~kind ~pos ~count ~mode:1 operation)
  [min_int;-2;-1;0;1;4;8;9;max_int])[min_int;-2;-1;0;1;4;8;9;max_int]done)[0;1;2;3];
 for operation=3 to 10 do for kind=0 to 1 do for mode=0 to 1 do for mutation=0 to 8 do
  let _,events,_,_,_,_,_,_,_,_,_,_=Old.run ~kind ~mode ~mutation ~pos:10~count:3 operation in
  for fault_kind=0 to 4 do for fault=0 to List.length events do check ~fault ~fault_kind ~kind ~mode ~mutation ~pos:10~count:3 operation done done
 done done done done;
 let random=Random.State.make[|0x434f4e;1729|]in
 for _=1 to 5000 do check ~kind:(Random.State.int random 6)~mode:(Random.State.int random 6)~with_disk:(Random.State.bool random)
  ~pos:(Random.State.int random 30-4)~count:(Random.State.int random 30-4)~soff:(Random.State.int random 15-2)
  ~stored_size:(Random.State.int random 15-2)~capacity:(Random.State.int random 15)
  ~mutation:(Random.State.int random 9)~source_alias:(Random.State.bool random)(Random.State.int random 11)
 done;
 List.iter(fun stored_size->List.iter(fun capacity->for operation=0 to 8 do
  check ~stored_size ~capacity ~count:12 ~pos:10 ~source_alias:true operation done)[0;1;4;8;16])[-3;0;1;4;8;20];
 List.iter(fun payload->List.iter(fun mode->for operation=3 to 4 do check ~kind:1 ~payload ~stored_size:20 ~mode operation done)[0;1])
 ["";"x";"short";String.make(1024*1024)'x'];
 List.iter(fun byte->check ~payload:(String.make 100 byte)9;check ~payload:(String.make 100 byte)10)[Char.chr 0;Char.chr 10;Char.chr 255];
 for i=0 to 255 do let payload=String.make 1(Char.chr i)in check ~payload 9;check ~payload ~kind:1 3 done;
 for mode=0 to 1 do List.iter(fun operation->check ~cancel:true ~kind:1 ~mode operation)[3;4;5;7;8]done;
 Printf.printf"PASS: %d VFS content result/storage/alias/primitive/fault/cancellation/promise-phase cases matched\n" !checked

let frozen_content_kind : Vfs.node -> (Vfs.kind, Vfs.data) Vfs_content.view = (fun node -> let kind=node.kind in match kind with
    |File {data=Disk {off;size}} -> Vfs_content.Disk_file(kind,off,size)
    |File {data=(Mem _ as memory)} -> Vfs_content.Memory_file(kind,memory)
    |Dir _ -> Vfs_content.Directory |Symlink target -> Vfs_content.Symlink target
    |Chr _ -> Vfs_content.Character |Builtin _ -> Vfs_content.Builtin)

let () =
 let view = (Vfs.content_operations ()).Vfs_content.kind in
 let text = Bytes.to_string (Bytes.of_string "borrowed-link") in
 let memory = Vfs.Mem { b = Bytes.of_string "bytes"; size = 5 } in
 let file = Vfs.File { data = memory } in
 let inode = Vfs.mk file 0o644 in
 assert (view inode = frozen_content_kind inode);
 (match view inode with
  | Vfs_content.Memory_file (actual_file, actual_memory) ->
      assert (actual_file == file && actual_memory == memory)
  | _ -> assert false);
 (match file with
  | Vfs.File record -> record.data <- Vfs.Disk { off = min_int; size = max_int }
  | _ -> assert false);
 assert (view inode = frozen_content_kind inode);
 (match view inode with
  | Vfs_content.Disk_file (actual_file, off, size) ->
      assert (actual_file == file && off = min_int && size = max_int)
  | _ -> assert false);
 inode.kind <- Vfs.Symlink text;
 assert (view inode = frozen_content_kind inode);
 (match view inode with
  | Vfs_content.Symlink target -> assert (target == text)
  | _ -> assert false);
 let measure classify =
   Gc.full_major ();
   let before = Gc.allocated_bytes () in
   for _ = 1 to 100000 do ignore (Sys.opaque_identity (classify inode)) done;
   Gc.allocated_bytes () -. before in
 let allocation label kind =
   inode.kind <- kind;
   let frozen = measure frozen_content_kind in
   let generated = measure view in
   Printf.printf "VFS %s projection over 100,000 calls %.0f/%.0f bytes (frozen/generated).\n"
     label frozen generated;
   assert (generated <= frozen +. 1024.) in
 allocation "disk" (Vfs.File {data=Vfs.Disk {off=2; size=4}});
 allocation "memory" (Vfs.File {data=memory});
 allocation "symlink" (Vfs.Symlink text);
 allocation "builtin" (Vfs.Builtin "probe");
 Printf.printf "PASS: VFS content dispatch borrows the live file, data, and symlink handles.\n%!"
