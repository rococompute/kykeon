(* Frozen kernel I/O branches and shared_mirror_write from 88e808d. Only
   primitive lookup/storage/memory/logging operations are injected; record
   patterns, evaluation order, caches and native Vector adapter are retained. *)
open Lwt.Infix
module P=Kernel_sysio
module A=Ocaml_kernel_sysio_adapter_reference
module Policy=Kernel_policy
module Actual_vfs=Vfs

type pipe={pbuf:Buffer.t;mutable readers:int;mutable writers:int;mutable pgen:int}
type obj={mutable k:okind;mutable fl:int;mutable pos:int;mutable refs:int;mutable opath:string}
and okind=Reg of Actual_vfs.node|Dirh of Actual_vfs.node*(string*Actual_vfs.node)array option ref
 |Null|Zero|Rand|Other|PipeR of pipe|PipeW of pipe
type fd={obj:obj;mutable cloexec:bool}
type proc={mutable pid:int;mutable fds:(int,fd)Hashtbl.t}
type operations=(proc,fd,obj,Actual_vfs.node,(string*Actual_vfs.node)array option ref,
 (string*Actual_vfs.node)array,(string,Actual_vfs.node)Hashtbl.t,pipe,Buffer.t option ref,Buffer.t,Bytes.t)A.effects
let current:operations option ref=ref None
let ops()=Option.get !current
let trace=ref false
let ebadf=9 and espipe=29 and enotdir=20
let o_cloexec=0o2000000 and o_nonblock=0o4000 and o_wronly=1
let ret=Lwt.return
let get_fd p number=(ops()).A.descriptor p number
let shared_ranges inode=(ops()).A.mirror.A.mirror_ranges inode
let shared_member inode=(ops()).A.shared inode
let obj_read _ object_ address length=(ops()).A.read object_ address length
let obj_write _ object_ text=(ops()).A.write object_ text
let install_fd ~cloexec p object_=(ops()).A.install cloexec p object_
let mkobj ~fl=function PipeR pipe->(ops()).A.pipe_object pipe false fl|PipeW pipe->(ops()).A.pipe_object pipe true fl|_->assert false
module String=struct include String
 let length text=(ops()).A.length text
 let sub text offset count=(ops()).A.substring text offset count
end
module Array=struct include Array
 let of_list entries=(ops()).A.array_new entries
 let length entries=(ops()).A.array_length entries
 let get entries position=(ops()).A.array_get entries position
end
module Buffer=struct include Buffer let create size=(ops()).A.pipe_buffer size end
module Bytes=struct include Bytes let of_string text=(ops()).A.bytes text end
module Hashtbl=struct include Hashtbl
 let fold callback table acc=(ops()).A.fold callback table acc
end
module List=struct include List let sort _ entries=(ops()).A.sort entries end
module Vfs=struct include Actual_vfs
 let entries node=(ops()).A.entries node
 let dtype node=(ops()).A.dtype node
 let pread_guest node offset address length=(ops()).A.pread node offset address length
 let write_bytes node offset bytes start count=assert(start=0);(ops()).A.pwrite node offset bytes count
end
module Guest=struct
 let peek address length=(ops()).A.peek address length
 let get_u64 address=(ops()).A.read64 address
 let memset address value length=assert(value=0);(ops()).A.zero address length
 let set_u64 address value=(ops()).A.store64 address value
 let set_u16 address value=(ops()).A.store16 address value
 let set_u32 address value=(ops()).A.store32 address value
 let poke address text=(ops()).A.poke address text
end
module Vector=Kernel_vector
module Vector_runtime=Kernel_vector_adapter.Make(Guest)
module Log=struct
 let info callback=(ops()).A.log(fun()->let result=ref None in
  callback(fun _ pid text->result:=Some(pid,text));Option.get !result)
end
let shared_mirror_write ino pos (data:string)=
 List.iter(fun((address,offset),size)->Guest.poke address(String.sub data offset size))
  (Policy.mirror_plan(shared_ranges ino)pos(String.length data))
type syscall=Read|Write|Vector_io of bool|Positional_io of bool|Getdents|Pipe
let run call p a=
 let th=()in
 match call with
 |Read->(match get_fd p(a 0)with None->ret(-ebadf)|Some f->obj_read th f.obj(a 1)(a 2))
 |Write->(match get_fd p(a 0)with None->ret(-ebadf)|Some f->
  let data=Guest.peek(a 1)(a 2)in
  if !trace&&a 0=2 then Log.info(fun m->m "[%d] stderr: %S" p.pid(String.sub data 0(min 400(String.length data))));
  obj_write th f.obj data)
 |Vector_io write_mode->(match get_fd p(a 0)with None->ret(-ebadf)|Some f->
  Vector_runtime.perform{Vector_runtime.read=(fun base length->obj_read th f.obj base length);
   write=(fun data->obj_write th f.obj data);entry=(fun _->assert false);set_position=(fun _->assert false)}
   (Vector.begin_vector write_mode(a 1)(a 2)))
 |Positional_io read_mode->(match get_fd p(a 0)with
  |Some{obj={k=Reg n;_};_}->if read_mode then Vfs.pread_guest n(a 3)(a 1)(a 2)else begin
    let data=Guest.peek(a 1)(a 2)in
    if shared_member n.ino then shared_mirror_write n.ino(a 3)data;
    Vfs.write_bytes n(a 3)(Bytes.of_string data)0(a 2)
   end
  |Some{obj=({k=(Null|Zero|Rand);_}as o);_}->if read_mode then obj_read th o(a 1)(a 2)else obj_write th o(Guest.peek(a 1)(a 2))
  |Some _->ret(-espipe)|None->ret(-ebadf))
 |Getdents->(match get_fd p(a 0)with
  |Some{obj={k=Dirh(n,snap);_}as o;_}->
   let ents=match !snap with Some e->e|None->let h=Vfs.entries n in
    let e=Array.of_list((".",n)::("..",n)::List.sort compare(Hashtbl.fold(fun k v acc->(k,v)::acc)h[]))in snap:=Some e;e in
   Vector_runtime.perform{Vector_runtime.read=(fun _ _->assert false);write=(fun _->assert false);
    entry=(fun position->let name,node=ents.(position)in name,node.Vfs.ino,Vfs.dtype node);
    set_position=(fun position->(ops()).A.set_position o position)}(Vector.begin_directory(a 1)(a 2)(Array.length ents)o.pos)
  |Some _->ret(-enotdir)|None->ret(-ebadf))
 |Pipe->
  let pp={pbuf=Buffer.create 4096;readers=1;writers=1;pgen=0}in
  let ce=a 1 land o_cloexec<>0 and nb=a 1 land o_nonblock in
  let r=install_fd ~cloexec:ce p(mkobj ~fl:nb(PipeR pp))in
  let w=install_fd ~cloexec:ce p(mkobj ~fl:(o_wronly lor nb)(PipeW pp))in
  Guest.set_u32(a 0)r;Guest.set_u32(a 0+4)w;ret 0
