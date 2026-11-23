(* Frozen path helpers from 6d66ddd. Only VFS primitive injection wraps
   the original bodies; exception match arms and Lwt expressions are intact. *)
open Lwt.Infix
open Cmd
type operations={resolve:cwd:string->string->Vfs.node*string;read_string:Vfs.node->string Lwt.t;
 size:Vfs.node->int;truncate:Vfs.node->int->unit Lwt.t;
 write_bytes:Vfs.node->int->bytes->int->int->int Lwt.t;
 parent:cwd:string->string->Vfs.node*string;new_file:string->Vfs.node;add:Vfs.node->string->Vfs.node->unit}
let effects:operations option ref=ref None
let ops()=Option.get !effects
module Vfs=struct
 include Vfs
 let resolve ~cwd path=(ops()).resolve ~cwd path
 let read_string node=(ops()).read_string node
 let size node=(ops()).size node
 let truncate node length=(ops()).truncate node length
 let write_bytes node position bytes offset length=(ops()).write_bytes node position bytes offset length
 let parent ~cwd path=(ops()).parent ~cwd path
 let new_file text=(ops()).new_file text
 let add parent name node=(ops()).add parent name node
end
(* errno text, as coreutils prints it *)
let strerror = function
  | 2 -> "No such file or directory" | 13 -> "Permission denied" | 17 -> "File exists" | 20 -> "Not a directory"
  | 21 -> "Is a directory" | 22 -> "Invalid argument" | 39 -> "Directory not empty" | 40 -> "Too many levels of symbolic links"
  | e -> "error " ^ string_of_int e

(* what reading /bin/NAME gives: there is no ELF, the shell runs NAME itself *)
let builtin_image name = "\127ELF\002\001\001\000kykeon builtin " ^ name ^ " (implemented by the dummy shell)\n"

let read_path ctx p =
  if p = "-" then ctx.stdin () >|= fun s -> Ok s
  else
    match Vfs.resolve ~cwd:ctx.cwd p with
    | { kind = Chr "null"; _ }, _ -> Lwt.return (Ok "")
    | { kind = Dir _; _ }, _ -> Lwt.return (Error "Is a directory")
    | { kind = Builtin name; _ }, _ -> Lwt.return (Ok (builtin_image name))
    | { kind = Chr _; _ }, _ -> Lwt.return (Ok "")
    | n, _ -> Vfs.read_string n >|= fun s -> Ok s
    | exception Vfs.Err e -> Lwt.return (Error (strerror e))

let write_path ?(append = false) ctx p data =
  match Vfs.resolve ~cwd:ctx.cwd p with
  | { kind = Chr _; _ }, _ -> Lwt.return (Ok ())
  | { kind = Dir _; _ }, _ -> Lwt.return (Error "Is a directory")
  | n, _ ->
      let pos = if append then Vfs.size n else 0 in
      (if append then Lwt.return_unit else Vfs.truncate n 0) >>= fun () ->
      Vfs.write_bytes n pos (Bytes.of_string data) 0 (String.length data) >|= fun _ -> Ok ()
  | exception Vfs.Err _ -> (
      match Vfs.parent ~cwd:ctx.cwd p with
      | dir, name -> Vfs.add dir name (Vfs.new_file data); Lwt.return (Ok ())
      | exception Vfs.Err _ -> Lwt.return (Error "No such file or directory"))
