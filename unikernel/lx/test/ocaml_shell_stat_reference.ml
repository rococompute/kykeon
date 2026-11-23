(* Frozen Builtin_stat from 89b8c0c. Only existing primitive names are
   injected; raw Vfs fields, expressions and the original formatter remain. *)
open Lwt.Infix
module A=Shell_stat_adapter
module Actual_vfs=Vfs
type effects=(Vfs.node,Buffer.t,float) A.effects
let current:effects option ref=ref None
let ops()=Option.get !current
module Vfs=struct include Actual_vfs
 let resolve ~follow ~cwd:_ path=(ops()).A.resolve~follow path,"resolved"
 let size node=(ops()).A.size node
end
module Buffer=struct include Buffer
 let create size=(ops()).A.buffer size
 let add_string buffer text=(ops()).A.add buffer text
 let add_char buffer char=(ops()).A.char buffer char
 let contents buffer=(ops()).A.contents buffer
end
module String=struct include String
 let length text=(ops()).A.length text
 let get text index=(ops()).A.strings.Shell_stat.get text index
end
module Textutil=struct let strftime format time=(ops()).A.time format time end
let perm_bits node=(ops()).A.permissions node
let starts_with prefix text=(ops()).A.strings.Shell_stat.starts prefix text
let drop length text=(ops()).A.strings.Shell_stat.drop length text
module State=struct type state={mutable state_cwd:string} end
type io={state:State.state}
type output=Shell.out={o:string->unit Lwt.t;e:string->unit Lwt.t}
let run_raw effects args (out:Shell.out)=
 current:=Some effects;
 let io={state={State.state_cwd="/"}}in

          let fmt = let rec g = function ("-c" | "--format" | "--printf") :: f :: _ -> Some f | a :: r when starts_with "--format=" a -> Some (drop 9 a) | a :: r when starts_with "--printf=" a -> Some (drop 9 a) | _ :: r -> g r | [] -> None in g args in
          let rec files = function ("-c" | "--format" | "--printf") :: _ :: r -> files r | a :: r when a <> "" && a.[0] = '-' -> files r | a :: r -> a :: files r | [] -> [] in
          let follow = List.mem "-L" args in
          Lwt_list.fold_left_s
            (fun rc f ->
              match Vfs.resolve ~follow ~cwd:io.state.State.state_cwd f with
              | n, _ ->
                  let ty = match n.kind with Dir _ -> "directory" | Symlink _ -> "symbolic link" | Chr _ -> "character special file" | _ -> if Vfs.size n = 0 then "regular empty file" else "regular file" in
                  let t = Textutil.strftime "%Y-%m-%d %H:%M:%S.000000000 +0000" n.mtime in
                  let line =
                    match fmt with
                    | Some fmt_s ->
                        let b = Buffer.create 32 and k = String.length fmt_s in
                        let rec go i =
                          if i < k then
                            if fmt_s.[i] = '%' && i + 1 < k then begin
                              (match fmt_s.[i + 1] with
                              | 's' -> Buffer.add_string b (string_of_int (Vfs.size n)) | 'n' -> Buffer.add_string b f | 'N' -> Buffer.add_string b ("'" ^ f ^ "'")
                              | 'F' -> Buffer.add_string b ty | 'a' -> Buffer.add_string b (Printf.sprintf "%o" (n.mode land 0o7777))
                              | 'A' -> Buffer.add_string b ((match n.kind with Dir _ -> "d" | Symlink _ -> "l" | _ -> "-") ^ perm_bits n)
                              | 'Y' | 'X' | 'Z' | 'W' -> Buffer.add_string b (Printf.sprintf "%.0f" n.mtime)
                              | 'y' | 'x' | 'z' | 'w' -> Buffer.add_string b t
                              | 'U' | 'G' -> Buffer.add_string b "agent" | 'u' | 'g' -> Buffer.add_string b "1000"
                              | 'h' -> Buffer.add_string b (string_of_int n.nlink) | 'i' -> Buffer.add_string b (string_of_int n.ino)
                              | 'b' -> Buffer.add_string b (string_of_int ((Vfs.size n + 511) / 512)) | 'B' -> Buffer.add_string b "512"
                              | 'o' -> Buffer.add_string b "4096" | 'd' | 'D' -> Buffer.add_string b "0" | 't' | 'T' -> Buffer.add_string b "0"
                              | '%' -> Buffer.add_char b '%' | c -> Buffer.add_char b '%'; Buffer.add_char b c);
                              go (i + 2)
                            end
                            else if fmt_s.[i] = '\\' && i + 1 < k then (Buffer.add_char b (match fmt_s.[i + 1] with 'n' -> '\n' | 't' -> '\t' | c -> c); go (i + 2))
                            else (Buffer.add_char b fmt_s.[i]; go (i + 1))
                        in
                        go 0;
                        Buffer.contents b ^ if List.exists (fun a -> starts_with "--printf" a) args then "" else "\n"
                    | None ->
                        Printf.sprintf "  File: %s\n  Size: %d\tBlocks: %d\tIO Block: 4096   %s\nDevice: 0,0\tInode: %d\tLinks: %d\nAccess: (%04o/%s%s)  Uid: ( 1000/   agent)   Gid: ( 1000/   agent)\nAccess: %s\nModify: %s\nChange: %s\n Birth: -\n"
                          f (Vfs.size n) ((Vfs.size n + 511) / 512) ty n.ino n.nlink (n.mode land 0o7777) (match n.kind with Dir _ -> "d" | Symlink _ -> "l" | _ -> "-") (perm_bits n) t t t
                  in
                  out.o line >|= fun () -> rc
              | exception Vfs.Err _ -> out.e ("stat: cannot statx '" ^ f ^ "': No such file or directory\n") >|= fun () -> 1)
            0 (files args)

(* The facade remains useful for primitive fault tests; raw lifetime tests pass
   the actual public Shell.out directly to the frozen branch above. *)
let run effects args=run_raw effects args {Shell.o=effects.A.stdout;e=effects.A.stderr}
