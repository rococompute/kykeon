(* Frozen helper at 03facd4; private selector is also pinned for alias tests. *)
let jj_for_git args =
  let rec sub = function
    | ("-C" | "-c" | "--git-dir" | "--work-tree") :: _ :: r -> sub r
    | a :: r when a <> "" && a.[0] = '-' -> sub r
    | a :: _ -> Some a
    | [] -> None
  in
  let instead = match sub args with
    | Some "status" -> "run `jj st`"
    | Some "diff" -> "run `jj diff --git`"
    | Some "log" -> "run `jj log`"
    | Some "show" -> "run `jj show --git`"
    | Some "ls-files" -> "run `jj file list`"
    | Some "rev-parse" -> "the commit the run began from is `jj log -r @- --no-graph -T commit_id`"
    | Some ("add" | "rm" | "mv" | "stage") -> "there is nothing to stage: jj tracks new, changed and deleted files by itself (see `jj st`)"
    | Some "commit" -> "run `jj commit -m MESSAGE`"
    | Some ("restore" | "checkout") -> "run `jj restore PATH` to undo changes to a file"
    | Some "blame" -> "run `jj file annotate PATH`"
    | Some "grep" -> "run `grep -rn PATTERN .`"
    | _ -> "run `jj st` to see what changed"
  in
  "Use `jj` not `git`: " ^ instead ^ ".\n"
  ^ "jj equivalents: jj st (status), jj diff --git (diff), jj log, jj show --git, jj file list (ls-files); no staging.\n"


let rec sub = function
    | ("-C" | "-c" | "--git-dir" | "--work-tree") :: _ :: r -> sub r
    | a :: r when a <> "" && a.[0] = '-' -> sub r
    | a :: _ -> Some a
    | [] -> None


(* Exact Builtin_git fail expansion; receives the real output record. *)
let builtin args(out:Shell.out)=Lwt.map(fun()->1)(out.e(jj_for_git args))
