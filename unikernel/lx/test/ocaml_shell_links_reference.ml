(* Frozen ln branch from38ee781; only native primitive observation/fakes. *)
open Lwt.Infix
exception Harness_failure of string
let scope:string Lwt.key=Lwt.new_key()
let events=ref[]and serial=ref 0 and ordinal=ref 0 and fail_at=ref None
let error:exn ref=ref(Failure"injected")
let hook=ref(fun (_:string)->())
let emit name args=events:=(name,args,Lwt.get scope)::!events;let n= !ordinal in incr ordinal;
 if Some n= !fail_at then raise !error;(!hook)name
module State=struct type state={state_cwd:string}end
type io={mutable state:State.state}
module Hashtbl=struct include Hashtbl
 let mem table key=emit "mem"[key];Hashtbl.mem table key
end
type node={id:int;mutable kind:kind;mutable nlink:int;mode:int}
and kind=Dir of(string,node)Hashtbl.t|Symlink of string|File
module Vfs=struct
 type nonrec node=node
 exception Err=Vfs.Err
 let nodes:(string,node)Hashtbl.t=Hashtbl.create 8
 let root:node option ref=ref None
 let lookup~cwd path=emit "lookup"[cwd;path];Hashtbl.find_opt nodes path
 let parent~cwd path=emit "parent"[cwd;path];Option.get !root,Filename.basename path
 let resolve~cwd path=emit "resolve"[cwd;path];match Hashtbl.find_opt nodes path with Some n->n,path|None->raise(Err 2)
 let entries node=emit "entries"[string_of_int node.id];match node.kind with Dir table->table|_->raise(Err 20)
 let mk kind mode=emit "new"[string_of_int mode];incr serial;{id= !serial;kind;nlink=1;mode}
 let add dir name node=emit "add"[string_of_int dir.id;name;string_of_int node.id;string_of_int node.nlink];match dir.kind with Dir table->Hashtbl.replace table name node|_->raise(Err 20)
end
let opt_flags args=emit "parse"args;Shell_output.opt_flags args
let has flags char=emit "has"[String.make 1 char];List.mem char flags
module Filename=struct include Filename let basename text=emit "basename"[text];Filename.basename text end
module Cmd=struct let join path name=emit "join"[path;name];Cmd.join path name end
module List=struct include List let length values=emit "length"[];List.length values end
let fail_write:(string->unit Lwt.t)ref=ref(fun _->Lwt.return_unit)
let recurse:(string list->int Lwt.t)ref=ref(fun _->Lwt.return 29)
let command _ argv~stdin:_ _=emit "recurse"argv;(!recurse)argv
let run io args stdin out=
 let fail text=(!fail_write)text>|=fun()->1 in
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
