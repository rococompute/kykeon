(* Optional, storage-neutral workspace/action transport. The default runtime
   still uses Stubs.run. No storage implementation or shell is selected here.
   See docs/WORKSPACE-PROTOCOL.md. *)
open Lwt.Infix
let limit = 64 * 1024 * 1024
let put_int b n = List.iter (fun k -> Buffer.add_char b (Char.chr ((n lsr k) land 255))) [24;16;8;0]
let encode fields =
  let b=Buffer.create 256 in put_int b (List.length fields);
  List.iter (fun s -> put_int b (String.length s); Buffer.add_string b s) fields;
  if Buffer.length b > limit then failwith "workspace frame too large";
  Buffer.contents b
let decode s =
  let off=ref 0 in
  let number () =
    if !off+4 > String.length s then failwith "truncated workspace frame";
    let n=ref 0 in for _=1 to 4 do n:=(!n lsl 8) lor Char.code s.[!off]; incr off done;
    if !n<0 || !n>limit then failwith "invalid workspace length"; !n in
  let count=number () in if count>32768 then failwith "too many workspace fields";
  let fields=List.init count (fun _ -> let n=number () in
    if n > String.length s - !off then failwith "truncated workspace value";
    let v=String.sub s !off n in off:=!off+n;v) in
  if !off<>String.length s then failwith "trailing workspace bytes"; fields
let parts p =
  let xs=String.split_on_char '/' p in
  if p="" || String.contains p '\000' || List.exists (fun x->x=""||x="."||x="..") xs
  then failwith "invalid workspace path";xs
type entry = { path:string; mode:int; data:string option }
let entries bytes =
  let rec go seen total = function
    | [] -> []
    | path::mode::kind::data::rest ->
      ignore(parts path);
      if List.mem path seen || List.length seen>=4096 || String.length data>8*1024*1024 || total+String.length data>48*1024*1024
      then failwith "invalid or oversized workspace";
      let mode=int_of_string mode in if mode<0 || mode land (lnot 0o777)<>0 then failwith "invalid workspace mode";
      let data=match kind with "file"->Some data|"directory" when data=""->None|_->failwith "unsupported workspace entry" in
      {path;mode;data}::go (path::seen) (total+Option.fold ~none:0 ~some:String.length data) rest
    | _ -> failwith "malformed workspace" in
  match decode bytes with "workspace-v1"::xs -> go [] 0 xs | _ -> failwith "unknown workspace version"
(* Version-control state at the top of the workspace (the guest's jj repo,
   colocated with git) stays in the guest: snapshots leave it out and
   applying the host's tree keeps it. *)
let guest_only = [".jj"; ".git"]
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
let apply root bytes =
  let es=entries bytes in
  (* Construct and validate the complete tree before changing the live VFS. *)
  let tree=Vfs.mk (Vfs.Dir (Hashtbl.create 16)) 0o755 in
  let directory xs = List.fold_left(fun n name ->
    let h=Vfs.entries n in match Hashtbl.find_opt h name with
    | Some ({kind=Vfs.Dir _;_} as d)->d
    | Some _->failwith "workspace file used as directory"
    | None->let d=Vfs.mk(Vfs.Dir(Hashtbl.create 8)) 0o755 in Hashtbl.add h name d;d) tree xs in
  List.iter(fun e -> let xs=parts e.path in match e.data with
    | None -> (directory xs).mode<-e.mode
    | Some data -> let rev=List.rev xs in let dir=directory(List.rev(List.tl rev)) in
      let name=List.hd rev in if Hashtbl.mem (Vfs.entries dir) name then failwith "duplicate or conflicting workspace entry";
      Vfs.add dir name (Vfs.new_file ~mode:e.mode data)) es;
  let rec update ?(top=false) current fresh = match current.Vfs.kind,fresh.Vfs.kind with
    | Vfs.Dir h,Vfs.Dir h2 ->
      let removed=Hashtbl.fold(fun k _ acc->if Hashtbl.mem h2 k || (top && List.mem k guest_only) then acc else k::acc) h [] in
      List.iter(Hashtbl.remove h) removed;
      Hashtbl.iter(fun k n -> if top && List.mem k guest_only then () else match Hashtbl.find_opt h k with
        | Some old -> update old n | None -> Hashtbl.add h k n) h2;
      current.mode<-fresh.mode
    | _ -> current.kind<-fresh.kind;current.mode<-fresh.mode;current.mtime<- !Vfs.now () in
  match Vfs.lookup ~follow:false ~cwd:"/" root with
  | Some ({kind=Vfs.Dir _;_} as current) -> update ~top:true current tree
  | None -> Vfs.install root tree
  | _ -> failwith "workspace root is not a directory"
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
let action t ~cwd argv ~stdin =
  let cwd=Vfs.normalize ~cwd:"/" cwd in
  if cwd<>t.root && not (String.starts_with ~prefix:(t.root^"/") cwd) then Lwt.return_none else
  Lwt_mutex.with_lock t.lock(fun () ->
    (* Shell's thunk returns the complete input, not one stream chunk. *)
    stdin() >>= fun input ->
    if String.length input>2*1024*1024 then Lwt.fail_with "action stdin too large" else
    snapshot t.root >>= fun bytes ->
    call t (["exec";t.token;cwd;bytes;input]@argv) >|= function
    | [code;out;err;bytes] -> apply t.root bytes;Some(int_of_string code,out,err)
    | _ -> failwith "invalid action result")
