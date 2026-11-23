(* Raw frozen production ln body, with actual Shell/Vfs resources. *)
open Lwt.Infix
open Shell
let run (io:Shell.io) args ~stdin (out:Shell.out)=
 let fail text=out.e text>|=fun()->1 in
(
          let fl, rest = opt_flags args in
          match rest with
          | [ target; link ] | [ target; link; _ ] when List.length rest = 2 ->
              let link = match Vfs.lookup ~cwd:io.state.State.state_cwd link with Some { kind = Dir _; _ } when not (has fl 'n' || has fl 'T') -> Cmd.join link (Filename.basename target) | _ -> link in
              (match Vfs.parent ~cwd:io.state.State.state_cwd link with
              | dir, nm ->
                  if Hashtbl.mem (Vfs.entries dir) nm && not (has fl 'f') then fail ("ln: failed to create " ^ (if has fl 's' then "symbolic " else "hard ") ^ "link '" ^ link ^ "': File exists\n")
                  else if has fl 's' then (Vfs.add dir nm (Vfs.mk (Symlink target) 0o777); Lwt.return 0)
                  else (match Vfs.resolve ~cwd:io.state.State.state_cwd target with n, _ -> n.nlink <- n.nlink + 1; Vfs.add dir nm n; Lwt.return 0 | exception Vfs.Err _ -> fail ("ln: failed to access '" ^ target ^ "': No such file or directory\n"))
              | exception Vfs.Err _ -> fail ("ln: failed to create link '" ^ link ^ "': No such file or directory\n"))
          | [ target ] -> command io ("ln" :: args @ [ "." ]) ~stdin out
          | _ -> fail "ln: missing file operand\n")
