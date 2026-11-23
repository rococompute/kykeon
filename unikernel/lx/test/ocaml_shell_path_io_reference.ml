(* Frozen public helpers and Builtin_tee from 03facd4. *)
open Lwt.Infix
open Vfs
module State=Shell.State
(* Co-located unchanged public literal provider: separate compilation of only
   read_path would otherwise hide the original same-unit empty-string alias. *)
let raw_closed_channel:Shell.channel={input=(fun _->Lwt.return "");output=(fun _->Lwt.return_unit)}
let raw_read (io:Shell.io) p =
  match Vfs.resolve ~cwd:io.state.State.state_cwd p with
  | { kind = Chr "null"; _ }, _ -> Lwt.return (Ok "")
  | n, _ -> (match n.kind with Dir _ -> Lwt.return (Error "Is a directory") | Builtin b -> Lwt.return (Ok (Cmd.builtin_image b)) | Chr _ -> Lwt.return (Ok "") | _ -> Vfs.read_string n >|= fun s -> Ok s)
  | exception Vfs.Err e -> Lwt.return (Error (Cmd.strerror e))

let raw_write ?(append = false) (io:Shell.io) p data =
  let open Vfs in
  match resolve ~cwd:io.state.State.state_cwd p with
  | { kind = Chr _; _ }, _ -> Lwt.return_unit
  | n, _ ->
      let pos = if append then size n else 0 in
      (if append then Lwt.return_unit else truncate n 0) >>= fun () ->
      write_bytes n pos (Bytes.of_string data) 0 (String.length data) >|= ignore
  | exception Err _ ->
      let dir, name = parent ~cwd:io.state.State.state_cwd p in
      add dir name (new_file data);
      Lwt.return_unit


let raw_tee(io:Shell.io)(out:Shell.out)args stdin=
          stdin () >>= fun s ->
          let append = List.mem "-a" args || List.mem "--append" args in
          Lwt_list.iter_s (fun f -> raw_write ~append io f s) (List.filter (fun a -> a <> "" && a.[0] <> '-') args) >>= fun () ->
          out.o s >|= fun () -> 0

module A=Shell_path_io_adapter
module P=Shell_path_io
(* Only individual native primitives are hooked. These match bodies retain
   the original exception-scrutinee, map and bind scopes. *)
let read effects io path=
 match effects.A.resolve(effects.A.cwd io)path with
 |node when effects.A.kind node=P.Character "null"->Lwt.return(Ok "")
 |node->(match effects.A.kind node with
  |P.Directory->Lwt.return(Error "Is a directory")
  |P.Builtin name->Lwt.return(Ok(effects.A.image name))
  |P.Character _->Lwt.return(Ok "")
  |P.Other->effects.A.read_string node>|=fun text->Ok text)
 |exception Vfs.Err code->Lwt.return(Error(effects.A.strerror code))
let write effects~append io path text=
 match effects.A.resolve(effects.A.cwd io)path with
 |node when(match effects.A.kind node with P.Character _->true|_->false)->Lwt.return_unit
 |node->let position=if append then effects.A.size node else 0 in
  (if append then Lwt.return_unit else effects.A.truncate node 0)>>=fun()->
  effects.A.write_bytes node position(effects.A.bytes text)0(effects.A.length text)>|=ignore
 |exception Vfs.Err _->let directory,name=effects.A.parent(effects.A.cwd io)path in
  effects.A.add directory name(effects.A.new_file text);Lwt.return_unit
let tee effects io output args input=
 effects.A.input input>>=fun text->
 let append=List.mem "-a"args||List.mem "--append"args in
 Lwt_list.iter_s(fun path->write effects~append io path text)(List.filter(fun path->path<>""&&effects.A.first path<>'-')args)>>=fun()->
 effects.A.stdout output text>|=fun()->0
