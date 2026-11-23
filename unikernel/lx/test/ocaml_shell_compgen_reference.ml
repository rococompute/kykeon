(* Frozen Builtin_compgen body from a688eac; primitive observations only. *)
open Lwt.Infix
exception Fault of int
exception Harness_failure of string
let scope:string Lwt.key=Lwt.new_key()
let events=ref[]and ordinal=ref 0 and fault=ref None
let hook=ref(fun (_:string)->())
let emit name text=events:=(name,text,Lwt.get scope)::!events;let n= !ordinal in incr ordinal;
 if Some n= !fault then raise(Fault n);(!hook)name
module State=struct type state={state_env:(string*string)list;state_funcs:(string*int)list}end
type io={mutable state:State.state}
type out={o:string->unit Lwt.t}
module String=struct include String
 let get text index=emit "byte"[text;string_of_int index];String.get text index
end
module List=struct include List
 let map f values=emit "map"[];List.map f values
 let concat_map f values=emit "collect"[];List.concat_map f values
 let filter f values=emit "filter"values;List.filter f values
 let sort_uniq compare values=emit "sort"values;List.sort_uniq compare values
end
let(@)left right=emit "append"left;Stdlib.(@)left right
let starts_with prefix text=emit "prefix"[prefix;text];Cmd.starts_with prefix text
let unlines values=emit "render"values;Cmd.unlines values
let shell_builtins=["alpha";"same";"echo"]and builtins=["cat";"same";"find"]
let run io args out=
 (* the completion lists scripts read: Claude Code's snapshot runs
    compgen -e to save the exported variables *)
 let rec go acc prefix = function
   | ("-e" | "-v") :: r -> go (`Vars :: acc) prefix r
   | "-A" :: ("variable" | "export") :: r -> go (`Vars :: acc) prefix r
   | "-A" :: "function" :: r -> go (`Funcs :: acc) prefix r
   | "-A" :: ("builtin" | "command") :: r | ("-b" | "-c") :: r -> go (`Cmds :: acc) prefix r
   | "-k" :: r | "-A" :: "keyword" :: r -> go (`Keywords :: acc) prefix r
   | "-A" :: _ :: r -> go acc prefix r
   | "--" :: w :: _ -> (acc, w)
   | a :: r when a <> "" && a.[0] = '-' -> go acc prefix r
   | w :: _ -> (acc, w)
   | [] -> (acc, prefix)
 in
 let kinds, prefix = go [] "" args in
 let names = function
   | `Vars -> List.map fst io.state.State.state_env
   | `Funcs -> List.map fst io.state.State.state_funcs
   | `Cmds -> shell_builtins @ builtins @ List.map fst io.state.State.state_funcs
   | `Keywords -> [ "if"; "then"; "else"; "elif"; "fi"; "case"; "esac"; "for"; "select"; "while"; "until"; "do"; "done"; "in"; "function"; "time"; "{"; "}"; "!"; "[["; "]]" ]
 in
 let all = List.sort_uniq compare (List.filter (starts_with prefix) (List.concat_map names kinds)) in
 if all = [] then Lwt.return 1 else out.o (unlines all) >|= fun () -> 0
