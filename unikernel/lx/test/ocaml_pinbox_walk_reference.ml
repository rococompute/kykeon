(* Original walk body; individual VFS/sort operations are traced/faultable. *)
open Lwt.Infix
exception Failed of string
exception Primitive_fault of string
type entry={path:string;mode:int;data:string}
let skipped=[".git";".jj"]
let failf fmt=Printf.ksprintf(fun message->raise(Failed message))fmt
let events=ref []
let serial=ref 0
let fault=ref None
type timing=Return|Throw|Fail|Delay|Delay_fail|Pending
let pending_read : string Lwt.t option ref=ref None
let timing=ref Return
let on_read=ref(fun(_ : Vfs.node)->())
let reset ?at ?(mode=Return) ?(mutate=(fun(_ : Vfs.node)->())) ()=events:=[];serial:=0;fault:=at;timing:=mode;on_read:=mutate;pending_read:=None
let emit name args=events:=(name,args)::!events;let i= !serial in incr serial;
 if !fault=Some i then raise(Primitive_fault name)
module List=struct include List
 let sort compare values=emit "sort"values;List.sort compare values
end
module Vfs=struct include Vfs
 let lookup ?(follow=true) ~cwd path=emit "lookup"[string_of_bool follow;cwd;path];Vfs.lookup ~follow ~cwd path
 let read_string node=emit "read"[string_of_int node.Vfs.ino];match !timing with
  |Throw->raise(Primitive_fault "read throw")|Fail->Lwt.fail(Primitive_fault "read fail")
  |Return->let response=Vfs.read_string node in !on_read node;response
  |Delay->let response=Vfs.read_string node in Lwt.pause()>>=fun()->emit "read completion"[]; !on_read node;response
  |Delay_fail->Lwt.pause()>>=fun()->emit "read completion"[];Lwt.fail(Primitive_fault "read fail")
  |Pending->let promise,_=Lwt.task()in pending_read:=Some promise;
    Lwt.on_cancel promise(fun()->events:=("read canceled",[])::!events);promise
end
let rec walk dir rel acc =
  match Vfs.lookup ~follow:false ~cwd:"/" (if rel = "" then dir else dir ^ "/" ^ rel) with
  | Some ({ kind = Dir h; _ }) ->
      let names = List.sort compare (Hashtbl.fold (fun k _ l -> if rel = "" && List.mem k skipped then l else k :: l) h []) in
      Lwt_list.fold_left_s (fun acc nm -> walk dir (if rel = "" then nm else rel ^ "/" ^ nm) acc) acc names
  | Some ({ kind = File _; mode; _ } as node) -> Vfs.read_string node >|= fun data -> { path = rel; mode; data } :: acc
  | Some _ -> failf "%s/%s is not a regular file: bids carry regular files only" dir rel
  | None -> Lwt.return acc

