(* Frozen a688eac branches with individual primitive calls parameterized.
   Exact unparameterized source accompanies this file in original.txt. *)
module P=Shell_mutation
module A=Shell_mutation_adapter
open Lwt.Infix
let run effects operation name args =
 let opt_flags=Shell_output.opt_flags in
 let has flags c=List.mem c flags in
 let starts_with=Cmd.starts_with in
 let fail message=effects.A.report message>|=fun()->1 in
 match operation with
      | P.Make_directory ->
          let fl, paths = opt_flags (let rec strip = function "-m" :: _ :: r -> strip r | a :: r when starts_with "--mode=" a -> strip r | a :: r -> a :: strip r | [] -> [] in strip args) in
          if paths = [] then fail "mkdir: missing operand\n"
          else
          Lwt_list.fold_left_s
            (fun rc p ->
              if has fl 'p' then
                match effects.A.mkdir_p (effects.A.absolute p) with
                | _ -> Lwt.return rc
                | exception error when effects.A.is_vfs_error error -> effects.A.report ("mkdir: cannot create directory '" ^ p ^ "': Not a directory\n") >|= fun () -> 1
              else
                match effects.A.lookup p with
                | Some _ -> effects.A.report ("mkdir: cannot create directory '" ^ p ^ "': File exists\n") >|= fun () -> 1
                | None -> (
                    match effects.A.parent p with
                    | dir, nm -> let d = effects.A.make_node (effects.A.create_table 8) 0o755 in effects.A.mtime d (effects.A.now ()); effects.A.add dir nm d; Lwt.return rc
                    | exception error when effects.A.is_vfs_error error -> effects.A.report ("mkdir: cannot create directory '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1))
            0 paths
      | P.Remove ->
          let fl, paths = opt_flags args in
          if paths = [] && not (has fl 'f') then fail (name ^ ": missing operand\n")
          else
          Lwt_list.fold_left_s
            (fun rc p ->
              match effects.A.parent p with
              | dir, nm when effects.A.member (effects.A.entries dir) nm ->
                  let n = effects.A.find (effects.A.entries dir) nm in
                  (match effects.A.kind n with
                  | P.Directory h when name = "rm" && not (has fl 'r' || has fl 'R' || (has fl 'd' && (effects.A.length h = 0))) -> effects.A.report ("rm: cannot remove '" ^ p ^ "': Is a directory\n") >|= fun () -> 1
                  | P.Directory h when name = "rmdir" && effects.A.length h > 0 -> effects.A.report ("rmdir: failed to remove '" ^ p ^ "': Directory not empty\n") >|= fun () -> 1
                  | P.Directory _ -> effects.A.remove (effects.A.entries dir) nm; Lwt.return rc
                  | _ when name = "rmdir" -> effects.A.report ("rmdir: failed to remove '" ^ p ^ "': Not a directory\n") >|= fun () -> 1
                  | _ -> effects.A.remove (effects.A.entries dir) nm; Lwt.return rc)
              | _ -> if has fl 'f' then Lwt.return rc else effects.A.report (name ^ ": cannot remove '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1
              | exception error when effects.A.is_vfs_error error -> if has fl 'f' then Lwt.return rc else effects.A.report (name ^ ": cannot remove '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1)
            0 paths
      | P.Touch ->
          let rec strip = function ("-d" | "-t" | "-r") :: _ :: r -> strip r | a :: r -> a :: strip r | [] -> [] in
          let fl, files = opt_flags (strip args) in
          Lwt_list.fold_left_s
            (fun rc p ->
              match effects.A.lookup p with
              | Some n -> effects.A.mtime n (effects.A.now ()); Lwt.return rc
              | None ->
                  if has fl 'c' then Lwt.return rc
                  else match effects.A.parent p with
                    | _ -> effects.A.write p "" >|= fun () -> rc
                    | exception error when effects.A.is_vfs_error error -> effects.A.report ("touch: cannot touch '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1)
            0 files
