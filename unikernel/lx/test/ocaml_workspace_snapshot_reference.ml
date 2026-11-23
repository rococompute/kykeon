(* Frozen original Workspace.snapshot from d8c3bb9 with observed storage
   primitives and the same canonical public exclusion list. *)
open Lwt.Infix
module Vfs=Workspace_snapshot_trace.Observed_vfs
module Hashtbl=Workspace_snapshot_trace.Hashtbl
module String=Workspace_snapshot_trace.String
module List=Workspace_snapshot_trace.List
type entry=Workspace_protocol.entry={path:string;mode:int;data:string option}
let guest_only=Workspace.guest_only
let string_of_int=Workspace_snapshot_trace.print
let encode=Workspace_snapshot_trace.encode
let snapshot root =
  let count=ref 0 and total=ref 0 in
  let rec walk rel n =
    incr count;if !count>4097 then Lwt.fail_with "workspace exceeds entry limit" else
    match n.Vfs.kind with
    | Vfs.Dir h ->
      let names=Hashtbl.fold(fun k _ acc->if rel="" && List.mem k guest_only then acc else k::acc) h [] |> List.sort String.compare in
      Lwt_list.map_s (fun name -> walk (if rel="" then name else rel^"/"^name) (Hashtbl.find h name)) names
      >|= fun children -> (if rel="" then [] else [{path=rel;mode=n.mode land 0o777;data=None}])@List.concat children
    | Vfs.File _ ->
      if Vfs.size n>8*1024*1024 then Lwt.fail_with "workspace file exceeds 8 MiB" else
      Vfs.read_string n >|= fun data -> total:=!total+String.length data;
      if !total>48*1024*1024 then failwith "workspace exceeds 48 MiB";
      [{path=rel;mode=n.mode land 0o777;data=Some data}]
    | _ -> Lwt.fail_with "workspace supports regular files and directories only" in
  match Vfs.lookup ~follow:false ~cwd:"/" root with
  | Some ({kind=Vfs.Dir _;_} as n) -> walk "" n >|= fun es ->
      encode ("workspace-v1"::List.concat_map(fun e->[e.path;string_of_int e.mode;(if e.data=None then "directory" else "file");Option.value ~default:"" e.data]) es)
  | _ -> Lwt.fail_with "workspace root must be a directory"