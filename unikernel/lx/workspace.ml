(* Optional, storage-neutral workspace transport: fetch the files at boot,
   checkpoint them at exit. It never runs commands; every command stays in the
   unikernel. No storage implementation is selected here.
   See docs/WORKSPACE-PROTOCOL.md. *)
open Lwt.Infix
let limit = Workspace_protocol.frame_limit
let put_int = Workspace_protocol_adapter.put_int
let encode = Workspace_protocol_adapter.encode
let decode = Workspace_protocol_adapter.decode
let parts = Workspace_protocol_adapter.parts
type entry = Workspace_protocol.entry = {path:string;mode:int;data:string option}
let entries = Workspace_protocol_adapter.entries
(* Version-control state at the top of the workspace (the guest's jj repo,
   colocated with git) stays in the guest: snapshots leave it out and
   applying the host's tree keeps it. *)
let guest_only = Workspace_apply.guest_only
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
let apply root bytes = Workspace_apply_adapter.apply {
  parse=entries;parts;entry_path=(fun entry -> entry.path);entry_mode=(fun entry -> entry.mode);entry_data=(fun entry -> entry.data);
  allocate=Hashtbl.create;make_directory=(fun table mode -> Vfs.mk (Vfs.Dir table) mode);
  kind=(fun node -> let kind=node.Vfs.kind in kind,(match kind with Vfs.Dir table -> Workspace_apply.Directory table |_->Workspace_apply.Other));
  mode=(fun node -> node.Vfs.mode);set_mode=(fun node mode -> node.Vfs.mode <- mode);
  set_kind=(fun node kind -> node.Vfs.kind <- kind);now=(fun () -> !Vfs.now ());set_time=(fun node time -> node.Vfs.mtime <- time);
  entries=Vfs.entries;find=Hashtbl.find_opt;member=Hashtbl.mem;add=Hashtbl.add;
  add_file=Vfs.add;remove=Hashtbl.remove;new_file=(fun mode data -> Vfs.new_file ~mode data);
  lookup=Vfs.lookup ~follow:false ~cwd:"/";install=Vfs.install;
  fold=(fun table callback before -> Hashtbl.fold (fun name _ acc -> callback name acc) table before);
  iter=(fun table callback -> Hashtbl.iter callback table);
} root bytes

type t={host:string;port:int;token:string;root:string;lock:Lwt_mutex.t}
let create ~host ~port ~token ~root =
  if token="" || root="/" || root="" then failwith "workspace requires a capability and a non-root directory";
  {host;port;token;root=Vfs.normalize ~cwd:"/" root;lock=Lwt_mutex.create()}
let exchange t fields =
  if not (!Net.allowed t.host t.port) then Lwt.fail_with "workspace endpoint is outside egress policy" else
  let stack=match !Net.stack with Some s->s|None->failwith "no network stack" in
  stack.connect t.host t.port >>= function
  | Error e->Lwt.fail_with e
  | Ok flow -> Lwt.finalize(fun () ->
      let request=encode fields in let h=Buffer.create 4 in put_int h (String.length request);
      flow.write (Buffer.contents h^request) >>= function
      | Error e->Lwt.fail_with e
      | Ok () ->
        let pending=ref "" in
        let rec exactly n =
          if String.length !pending>=n then (let x=String.sub !pending 0 n in pending:=String.sub !pending n (String.length !pending-n);Lwt.return x)
          else flow.read() >>= function
            | `Data s when String.length !pending+String.length s<=limit+4 -> pending:= !pending^s;exactly n
            | _ -> Lwt.fail_with "workspace transport ended or exceeded limit" in
        exactly 4 >>= fun h -> let n=ref 0 in String.iter(fun c->n:=(!n lsl 8) lor Char.code c) h;
        if !n<0 || !n>limit then Lwt.fail_with "workspace frame exceeds limit" else
        exactly !n >|= fun s -> match decode s with
        | "ok"::result->result | "error"::why::_->failwith ("workspace backend: "^why)
        | _->failwith "invalid workspace response") flow.close
let call t fields = Lwt.pick [exchange t fields;
  (Mirage_sleep.ns 150_000_000_000L >>= fun () -> Lwt.fail_with "workspace backend timeout")]
let fetch t = call t ["fetch";t.token] >|= function [bytes]->apply t.root bytes|_->failwith "invalid workspace fetch"
let checkpoint t = Lwt_mutex.with_lock t.lock(fun () -> snapshot t.root >>= fun bytes ->
  call t ["checkpoint";t.token;bytes] >|= fun _ -> ())
