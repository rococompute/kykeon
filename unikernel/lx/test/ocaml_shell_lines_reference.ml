(* Exact original7932da6 nl/yes arms in shared offline native boundaries. *)
open Shell_lines_native
let run io stdin out category args=
 let fail text=out.e text >|= fun ()->1 in
 let lines=Cmd.lines in
 match category with
      | Command.Builtin_nl -> (
          let files = List.filter (fun a -> a <> "" && a.[0] <> '-') args in
          (match files with [] -> stdin () >|= fun s -> Ok s | f :: _ -> read_path io f) >>= function
          | Ok s -> out.o (String.concat "" (List.mapi (fun i l -> Printf.sprintf "%6d\t%s\n" (i + 1) l) (lines s))) >|= fun () -> 0
          | Error e -> fail ("nl: " ^ e ^ "\n"))
      | Command.Builtin_yes ->
          (* a pipe here holds a command's whole output, so stop at 1000 lines *)
          let w = match args with [] -> "y" | l -> String.concat " " l in
          out.o (String.concat "" (List.init 1000 (fun _ -> w ^ "\n"))) >|= fun () -> 0
 |_->invalid_arg "lines category"
