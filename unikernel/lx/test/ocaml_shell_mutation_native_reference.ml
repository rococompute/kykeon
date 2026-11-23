(* Exact a688eac command branches, in their original native runtime. *)
open Shell
open Lwt.Infix
module Vfs=Shell_mutation_native_probe.Vfs
let run io out mutation name args=
 let fail message=out.e message >|= fun ()->1 in
 match mutation with
      | Command.Builtin_mkdir ->
          let fl, paths = opt_flags (let rec strip = function "-m" :: _ :: r -> strip r | a :: r when starts_with "--mode=" a -> strip r | a :: r -> a :: strip r | [] -> [] in strip args) in
          if paths = [] then fail "mkdir: missing operand\n"
          else
          Lwt_list.fold_left_s
            (fun rc p ->
              if has fl 'p' then
                match Vfs.mkdir_p (abs io p) with
                | _ -> Lwt.return rc
                | exception Vfs.Err _ -> out.e ("mkdir: cannot create directory '" ^ p ^ "': Not a directory\n") >|= fun () -> 1
              else
                match Vfs.lookup ~cwd:io.state.State.state_cwd p with
                | Some _ -> out.e ("mkdir: cannot create directory '" ^ p ^ "': File exists\n") >|= fun () -> 1
                | None -> (
                    match Vfs.parent ~cwd:io.state.State.state_cwd p with
                    | dir, nm -> let d = Vfs.mk (Dir (Hashtbl.create 8)) 0o755 in d.mtime <- !Vfs.now (); Vfs.add dir nm d; Lwt.return rc
                    | exception Vfs.Err _ -> out.e ("mkdir: cannot create directory '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1))
            0 paths
      | Command.Builtin_rm ->
          let fl, paths = opt_flags args in
          if paths = [] && not (has fl 'f') then fail (name ^ ": missing operand\n")
          else
          Lwt_list.fold_left_s
            (fun rc p ->
              match Vfs.parent ~cwd:io.state.State.state_cwd p with
              | dir, nm when Hashtbl.mem (Vfs.entries dir) nm ->
                  let n = Hashtbl.find (Vfs.entries dir) nm in
                  (match n.kind with
                  | Dir h when name = "rm" && not (has fl 'r' || has fl 'R' || (has fl 'd' && Hashtbl.length h = 0)) -> out.e ("rm: cannot remove '" ^ p ^ "': Is a directory\n") >|= fun () -> 1
                  | Dir h when name = "rmdir" && Hashtbl.length h > 0 -> out.e ("rmdir: failed to remove '" ^ p ^ "': Directory not empty\n") >|= fun () -> 1
                  | Dir _ -> Hashtbl.remove (Vfs.entries dir) nm; Lwt.return rc
                  | _ when name = "rmdir" -> out.e ("rmdir: failed to remove '" ^ p ^ "': Not a directory\n") >|= fun () -> 1
                  | _ -> Hashtbl.remove (Vfs.entries dir) nm; Lwt.return rc)
              | _ -> if has fl 'f' then Lwt.return rc else out.e (name ^ ": cannot remove '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1
              | exception Vfs.Err _ -> if has fl 'f' then Lwt.return rc else out.e (name ^ ": cannot remove '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1)
            0 paths
      | Command.Builtin_touch ->
          let rec strip = function ("-d" | "-t" | "-r") :: _ :: r -> strip r | a :: r -> a :: strip r | [] -> [] in
          let fl, files = opt_flags (strip args) in
          Lwt_list.fold_left_s
            (fun rc p ->
              match Vfs.lookup ~cwd:io.state.State.state_cwd p with
              | Some n -> n.mtime <- !Vfs.now (); Lwt.return rc
              | None ->
                  if has fl 'c' then Lwt.return rc
                  else match Vfs.parent ~cwd:io.state.State.state_cwd p with
                    | _ -> write_path io p "" >|= fun () -> rc
                    | exception Vfs.Err _ -> out.e ("touch: cannot touch '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1)
            0 files
      | _ -> invalid_arg "mutation reference category"
