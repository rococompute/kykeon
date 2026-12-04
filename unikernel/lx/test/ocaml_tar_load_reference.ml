(* Frozen original TAR algorithms; individually fake native operations. *)
open Lwt.Infix
module F=Ocaml_tar_fields_reference
module String=struct include F.String
 let get s off=F.emit "byte"[off]"";Stdlib.String.get s off
 let make n c=F.emit "make_string"[n;Char.code c]"";Stdlib.String.make n c
end
let int_of_string=F.int_of_string
let float_of_int n=F.emit "float"[n]"";Stdlib.float_of_int n
let fault_is_vfs=ref false
module Actual_vfs=Vfs
module Vfs=struct
 exception Err of int
 type data=Disk of {off:int;size:int}
 type file={data:data}
 type kind=Symlink of string|File of file|Dir
 type node={id:int;kind:kind;mutable mode:int;mutable mtime:float}
 let tree:(string,node)Hashtbl.t=Hashtbl.create 32
 let nodes:(int,node)Hashtbl.t=Hashtbl.create 32
 let next=ref 1
 let emit name args text=try F.emit name args text with F.Fault _ as exn->if !fault_is_vfs then raise(Err 777)else raise exn
 let describe=function Symlink path->"symlink",path,[]|File{data=Disk{off;size}}->"file","",[off;size]|Dir->"directory","",[]
 let mk kind mode=let tag,text,args=describe kind in emit("mk_"^tag)(mode::args)text;
  let node={id= !next;kind;mode;mtime=0.}in incr next;Hashtbl.replace nodes node.id node;emit "made"[node.id]"";node
 let normalize ~cwd path=emit "normalize"[]path;Actual_vfs.normalize ~cwd path
 let mkdir_p path=emit "mkdir"[]path;match Hashtbl.find_opt tree path with Some node->node|None->
  let node=mk Dir 0o755 in Hashtbl.replace tree path node;emit "mkdir_done"[node.id]path;node
 let set_mode node mode=emit "mode"[node.id;mode]"";node.mode<-mode;emit "mode_done"[node.id]""
 let set_time node time=emit "mtime"[node.id](Int64.to_string(Int64.bits_of_float time));node.mtime<-time;emit "mtime_done"[node.id]""
 let install path node=emit "install"[node.id]path;Hashtbl.replace tree path node;emit "installed"[node.id]path
 let lookup ~cwd path=emit "lookup"[]path;Hashtbl.find_opt tree(Actual_vfs.normalize ~cwd path)
end
module Blk=struct
 type t={mutable size:int;mutable bytes:string}
 type mode=Value|Throw|Reject|Later|Later_reject|Pending
 let modes=ref []
 let calls=ref 0
 let wakes:(unit->unit)list ref=ref []
 let resize:(int*int)option ref=ref None
 let on_value:(int->string->unit)ref=ref(fun _ _->())
 let read_string d offset length=
  F.emit "read"[offset;length]"";let index= !calls in incr calls;
  let mode=try List.nth !modes index with _->Value in
  let value()=let text=Stdlib.String.sub d.bytes offset(min length(Stdlib.String.length d.bytes-offset))in
   !on_value offset text;(match !resize with Some(i,size)when i=index->d.size<-size|_->());text in
  match mode with
  |Throw->raise(F.Fault "read-invoke")|Reject->Lwt.fail(F.Fault "read-reject")|Value->Lwt.return(value())
  |Later|Later_reject|Pending->let promise,wake=Lwt.task()in Lwt.on_cancel promise(fun()->F.emit "cancel"[index]"");
   if mode<>Pending then wakes:= !wakes@[fun()->if Lwt.is_sleeping promise then
    if mode=Later then try Lwt.wakeup wake(value())with exn->Lwt.wakeup_exn wake exn
    else Lwt.wakeup_exn wake(F.Fault "read-reject")];promise
end
let device_size d=F.emit "device_size"[d.Blk.size]"";d.Blk.size
let octal s =
  let s = String.trim (String.map (fun c -> if c = '\000' then ' ' else c) s) in
  if s = "" then 0 else int_of_string ("0o" ^ s)

let cstr s = match String.index_opt s '\000' with Some i -> String.sub s 0 i | None -> s

(* pax records: "LEN key=value\n" *)
let pax s =
  let rec go i acc =
    if i >= String.length s then acc
    else
      match String.index_from_opt s i ' ' with
      | None -> acc
      | Some sp ->
          let len = int_of_string (String.sub s i (sp - i)) in
          let rec_ = String.sub s (sp + 1) (len - (sp - i) - 2) in
          let acc =
            match String.index_opt rec_ '=' with
            | Some e -> (String.sub rec_ 0 e, String.sub rec_ (e + 1) (String.length rec_ - e - 1)) :: acc
            | None -> acc
          in
          go (i + len) acc
  in
  go 0 []

let load (d : Blk.t) =
  let count = ref 0 in
  let rec go off pending =
    if off + 512 > (device_size d) then Lwt.return_unit
    else
      Blk.read_string d off 512 >>= fun h ->
      if h = String.make 512 '\000' then Lwt.return_unit
      else
        let name = cstr (String.sub h 0 100) in
        let mode = octal (String.sub h 100 8) in
        let size = octal (String.sub h 124 12) in
        let mtime = float_of_int (octal (String.sub h 136 12)) in
        let typ = h.[156] in
        let link = cstr (String.sub h 157 100) in
        let prefix = if String.sub h 257 5 = "ustar" then cstr (String.sub h 345 155) else "" in
        let data = off + 512 in
        let next = data + ((size + 511) / 512 * 512) in
        match typ with
        | 'x' ->
            Blk.read_string d data size >>= fun s -> go next (pax s)
        | 'g' -> go next pending
        | 'L' ->
            Blk.read_string d data size >>= fun s -> go next [ ("path", cstr s) ]
        | 'K' ->
            Blk.read_string d data size >>= fun s -> go next (("linkpath", cstr s) :: pending)
        | _ ->
            let path =
              match List.assoc_opt "path" pending with
              | Some p -> p
              | None -> if prefix = "" then name else prefix ^ "/" ^ name
            in
            let link = Option.value ~default:link (List.assoc_opt "linkpath" pending) in
            let size = match List.assoc_opt "size" pending with Some s -> int_of_string s | None -> size in
            let next = if List.mem_assoc "size" pending then data + ((size + 511) / 512 * 512) else next in
            let path = Vfs.normalize ~cwd:"/" path in
            incr count;
            (try
               match typ with
               | '5' ->
                   let n = Vfs.mkdir_p path in
                   Vfs.set_mode n (mode land 0o7777);
                   Vfs.set_time n mtime
               | '2' ->
                   let n = Vfs.mk (Symlink link) 0o777 in
                   Vfs.set_time n mtime;
                   Vfs.install path n
               | '1' -> (
                   match Vfs.lookup ~cwd:"/" link with
                   | Some n -> Vfs.install path n
                   | None -> ())
               | '0' | '\000' | '7' ->
                   let n = Vfs.mk (File { data = Disk { off = data; size } }) (mode land 0o7777) in
                   Vfs.set_time n mtime;
                   Vfs.install path n
               | _ -> ()
             with Vfs.Err _ -> ());
            go next []
  in
  go 0 [] >|= fun () -> !count
