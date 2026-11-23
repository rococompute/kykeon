(* Raw frozen production file branch, with actual Shell/Vfs resources. *)
open Lwt.Infix
open Shell
let run (io:Shell.io) args (out:Shell.out)=
Lwt_list.iter_s
            (fun f ->
              match Vfs.resolve ~cwd:io.state.State.state_cwd f with
              | { kind = Dir _; _ }, _ -> out.o (f ^ ": directory\n")
              | { kind = Builtin _; _ }, _ -> out.o (f ^ ": ELF 64-bit LSB executable, ARM aarch64 (kykeon builtin)\n")
              | { kind = Chr _; _ }, _ -> out.o (f ^ ": character special\n")
              | n, _ ->
                  Vfs.read_string n >>= fun s ->
                  let kind =
                    if String.length s >= 4 && String.sub s 0 4 = "\127ELF" then "ELF 64-bit LSB executable, ARM aarch64"
                    else if s = "" then "empty"
                    else if starts_with "#!" s then (let l = List.hd (String.split_on_char '\n' s) in let interp = Filename.basename (List.hd (List.rev (String.split_on_char ' ' (String.trim (drop 2 l))))) in interp ^ " script, ASCII text executable")
                    else if String.exists (fun c -> Char.code c < 9 || (Char.code c > 13 && Char.code c < 32)) (String.sub s 0 (min 512 (String.length s))) then "data"
                    else "ASCII text"
                  in
                  out.o (f ^ ": " ^ kind ^ "\n")
              | exception Vfs.Err _ -> out.o (f ^ ": cannot open `" ^ f ^ "' (No such file or directory)\n"))
            (List.filter (fun a -> a <> "" && a.[0] <> '-') args)
          >|= fun () -> 0

(* Raw per-file callback, without an operations facade. *)
let file (io:Shell.io) f (out:Shell.out)=
match Vfs.resolve ~cwd:io.state.State.state_cwd f with
              | { kind = Dir _; _ }, _ -> out.o (f ^ ": directory\n")
              | { kind = Builtin _; _ }, _ -> out.o (f ^ ": ELF 64-bit LSB executable, ARM aarch64 (kykeon builtin)\n")
              | { kind = Chr _; _ }, _ -> out.o (f ^ ": character special\n")
              | n, _ ->
                  Vfs.read_string n >>= fun s ->
                  let kind =
                    if String.length s >= 4 && String.sub s 0 4 = "\127ELF" then "ELF 64-bit LSB executable, ARM aarch64"
                    else if s = "" then "empty"
                    else if starts_with "#!" s then (let l = List.hd (String.split_on_char '\n' s) in let interp = Filename.basename (List.hd (List.rev (String.split_on_char ' ' (String.trim (drop 2 l))))) in interp ^ " script, ASCII text executable")
                    else if String.exists (fun c -> Char.code c < 9 || (Char.code c > 13 && Char.code c < 32)) (String.sub s 0 (min 512 (String.length s))) then "data"
                    else "ASCII text"
                  in
                  out.o (f ^ ": " ^ kind ^ "\n")
              | exception Vfs.Err _ -> out.o (f ^ ": cannot open `" ^ f ^ "' (No such file or directory)\n")

let classify s=
if String.length s >= 4 && String.sub s 0 4 = "\127ELF" then "ELF 64-bit LSB executable, ARM aarch64"
                    else if s = "" then "empty"
                    else if starts_with "#!" s then (let l = List.hd (String.split_on_char '\n' s) in let interp = Filename.basename (List.hd (List.rev (String.split_on_char ' ' (String.trim (drop 2 l))))) in interp ^ " script, ASCII text executable")
                    else if String.exists (fun c -> Char.code c < 9 || (Char.code c > 13 && Char.code c < 32)) (String.sub s 0 (min 512 (String.length s))) then "data"
                    else "ASCII text"
