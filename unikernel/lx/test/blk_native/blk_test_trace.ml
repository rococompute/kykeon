(* Only primitives are faked. Large impossible allocations in machine-word
   edge tests raise Allocation_model; production has no added bound. *)
exception Injected of int
exception Allocation_model
exception Harness_failure of string
let scope:int Lwt.key=Lwt.new_key()
let enabled=ref false
let events:(string*int list*int option)list ref=ref[]
let count=ref 0 and fault_at=ref None and fault=ref(Injected 0)
let hook=ref(fun (_:string)->())
let identities:(int*Obj.t Weak.t)list ref=ref[]
let next_identity=ref 0
let identity value=
 let value=Obj.repr value in
 match List.find_opt(fun(_,weak)->match Weak.get weak 0 with Some original->original==value|None->false)!identities with
 |Some(id,_)->id|None->let id= !next_identity in incr next_identity;
  let weak=Weak.create 1 in Weak.set weak 0(Some value);identities:=(id,weak)::!identities;id
let view buffer=[identity buffer.Cstruct.buffer;buffer.off;buffer.len]
let emit name values=if !enabled then begin
 events:=(name,values,Lwt.get scope)::!events;let index= !count in incr count;
 if Some index= !fault_at then raise !fault;(!hook)name
end
let reset ?failure ?(exception_=Injected 0)()=
 enabled:=true;events:=[];count:=0;fault_at:=failure;fault:=exception_;
 hook:=(fun _->());identities:=[];next_identity:=0
module Raw_cstruct=Cstruct
module Cstruct=struct
 include Cstruct
 let create size=emit"create"[size];if size>8*1024*1024 then raise Allocation_model;Raw_cstruct.create size
 let sub buffer offset size=emit"sub"(view buffer@[offset;size]);Raw_cstruct.sub buffer offset size
 let blit_to_bytes buffer offset target destination size=
  emit"blit"(view buffer@[offset;identity target;destination;size]);Raw_cstruct.blit_to_bytes buffer offset target destination size
end
module Raw_hashtbl=Hashtbl
module Hashtbl=struct
 include Hashtbl
 let find_opt table key=emit"find"[key];Raw_hashtbl.find_opt table key
 let replace table key value=emit"replace"(key::view value);Raw_hashtbl.replace table key value
 let remove table key=emit"remove"[key];Raw_hashtbl.remove table key
end
module Raw_bytes=Bytes
module Bytes=struct
 include Bytes
 let create size=emit"bytes"[size];if size>8*1024*1024 then raise Allocation_model;Raw_bytes.create size
 let unsafe_to_string buffer=emit"text"[identity buffer;Raw_bytes.length buffer];Raw_bytes.unsafe_to_string buffer
end
let writes:(int*string)list ref=ref[]
let poke_cstruct address buffer=emit"poke"(address::view buffer);writes:=(address,Raw_cstruct.to_string buffer)::!writes
module Guest=struct let poke_cstruct=poke_cstruct end
type delivery=Now|Fail|Throw|Later|Later_fail|Parked
let pending:(unit->unit)list ref=ref[]
let modes:delivery list ref=ref[]
let read_number=ref 0
let promises:unit Lwt.t list ref=ref[]
let read sector buffer=
 emit"read"(sector::view buffer);let ordinal= !read_number in incr read_number;
 let fill()=Raw_cstruct.memset buffer((sector lxor ordinal) land 255)in
 let mode=match !modes with []->Now|head::rest->modes:=rest;head in
 let promise=match mode with
 |Now->fill();Lwt.return_unit|Fail->Lwt.fail(Injected 17)|Throw->raise(Injected 17)
 |Parked->fst(Lwt.wait())
 |Later|Later_fail->let promise,resolver=Lwt.task()in
  Lwt.on_cancel promise(fun()->emit"read.cancel"[ordinal]);
  pending:= !pending@[fun()->emit"driver.wake"[ordinal];if Lwt.is_sleeping promise then
   if mode=Later_fail then Lwt.wakeup_later_exn resolver(Injected 17)else(fill();Lwt.wakeup_later resolver())];promise in
 promises:=promise::!promises;promise
