(* Frozen original head/parse policy with individual read tracing only. *)
open Lwt.Infix
exception Bad of string
exception Fault of string
module Vfs=struct
 type memory={b:bytes;size:int}
 type data=Disk of {off:int;size:int}|Mem of memory
 type file={data:data}
 type kind=File of file|Other
 type node={kind:kind}
 let disk:int option ref=ref(Some 7)
end
let events=ref []
let serial=ref 0
let fault=ref None
let emit name args=events:=(name,args)::!events;let n= !serial in incr serial;if !fault=Some n then raise(Fault name)
type mode=Value|Throw|Reject|Later|Later_reject|Pending
let modes=ref []
let reads=ref 0
let content=ref ""
let wakes:(unit->unit) list ref=ref []
module Blk=struct
 let read_string disk offset length=
  emit "read"[disk;offset;length];let index= !reads in incr reads;
  let mode=try List.nth !modes index with _->Value in
  let value()=String.sub !content 0 (min length(String.length !content))in
  match mode with
  |Throw->raise(Fault "read-invoke")|Reject->Lwt.fail(Fault "read-reject")
  |Value->Lwt.return(value())
  |Later|Later_reject|Pending->
    let promise,wake=Lwt.task()in
    Lwt.on_cancel promise(fun()->emit "cancel"[index]);
    if mode<>Pending then wakes:= !wakes@[fun()->if Lwt.is_sleeping promise then
       if mode=Later then try Lwt.wakeup wake(value())with exn->Lwt.wakeup_exn wake exn
       else Lwt.wakeup_exn wake(Fault "read-reject")];promise
end
module String=struct include String
 let length s=emit "length"[Stdlib.String.length s];Stdlib.String.length s
 let sub s off len=emit "sub"[off;len];Stdlib.String.sub s off len
 let get s off=emit "byte"[off];Stdlib.String.get s off
 let get_uint16_le s off=emit "u16"[off];Stdlib.String.get_uint16_le s off
 let get_int32_le s off=emit "u32"[off];Stdlib.String.get_int32_le s off
 let get_int64_le s off=emit "u64"[off];Stdlib.String.get_int64_le s off
end
module Bytes=struct include Bytes
 let sub_string b off len=emit "memory"[off;len];Stdlib.Bytes.sub_string b off len
end
let u16 s o = String.get_uint16_le s o
let u32 s o = Int32.to_int (String.get_int32_le s o) land 0xffffffff
let u64 s o = Int64.to_int (String.get_int64_le s o)

let head node len =
  match node.Vfs.kind with
  | File { data = Disk { off; size } } -> (
      match !Vfs.disk with
      | Some d -> Blk.read_string d off (min len size)
      | None -> Lwt.fail (Bad "no disk"))
  | File { data = Mem { b; size } } -> Lwt.return (Bytes.sub_string b 0 (min len size))
  | _ -> Lwt.fail (Bad "not a file")

type phdr = { typ : int; flags : int; off : int; vaddr : int; filesz : int; memsz : int }

let parse node =
  head node 4096 >>= fun h ->
  if String.length h < 64 || String.sub h 0 4 <> "\127ELF" then Lwt.fail (Bad "not an ELF file")
  else if h.[4] <> '\002' || u16 h 18 <> 183 then Lwt.fail (Bad "not ELF64 aarch64")
  else
    let etype = u16 h 16 and entry = u64 h 24 and phoff = u64 h 32 in
    let phentsize = u16 h 54 and phnum = u16 h 56 in
    (if phoff + (phnum * phentsize) <= String.length h then Lwt.return h
     else head node (phoff + (phnum * phentsize)))
    >|= fun h ->
    let ph =
      List.init phnum (fun i ->
          let o = phoff + (i * phentsize) in
          { typ = u32 h o; flags = u32 h (o + 4); off = u64 h (o + 8); vaddr = u64 h (o + 16);
            filesz = u64 h (o + 32); memsz = u64 h (o + 40) })
    in
    (etype, entry, phoff, phnum, ph)

