(* Frozen file branch from38ee781; native primitive observations only. *)
open Lwt.Infix
exception Harness_failure of string
let scope:string Lwt.key=Lwt.new_key()
let events=ref[]and ordinal=ref 0 and fail_at=ref None
let error:exn ref=ref(Failure"injected")
let hook=ref(fun (_:string)->())
let emit name args=events:=(name,args,Lwt.get scope)::!events;let n= !ordinal in incr ordinal;
 if Some n= !fail_at then raise !error;(!hook)name
module State=struct type state={state_cwd:string}end
type io={mutable state:State.state}
type out={o:string->unit Lwt.t}
type node={id:int;mutable kind:kind;data:string ref}
and kind=Dir of unit|Builtin of string|Chr of string|File
let pending:(unit->unit)list ref=ref[]
let read_mode=ref 0
module Vfs=struct
 exception Err=Vfs.Err
 let nodes:(string,node)Hashtbl.t=Hashtbl.create 8
 let resolve~cwd path=emit "resolve"[cwd;path];match Hashtbl.find_opt nodes path with Some node->node,path|None->raise(Err 2)
 let read_string node=emit "read"[string_of_int node.id];match !read_mode with
 |0->Lwt.return !(node.data)|1->Lwt.fail(Failure"read reject")|2->raise(Failure"read throw")
 |_->let promise,wake=Lwt.task()in pending:= !pending@[fun()->if Lwt.is_sleeping promise then Lwt.wakeup wake !(node.data)];promise
end
module String=struct include String
 let length text=emit "length"[text];String.length text
 let sub text offset size=emit "sub"[text;string_of_int offset;string_of_int size];String.sub text offset size
 let get text offset=emit "first"[text;string_of_int offset];String.get text offset
 let split_on_char char text=emit "split"[String.make 1 char;text];String.split_on_char char text
 let trim text=emit "trim"[text];String.trim text
 let exists predicate text=emit "exists"[text];String.exists predicate text
end
module Char=struct include Char let code char=emit "code"[String.make 1 char];Char.code char end
module List=struct include List
 let hd values=emit "head"values;List.hd values
 let rev values=emit "reverse"values;List.rev values
 let filter predicate values=emit "filter"values;List.filter predicate values
end
module Filename=struct include Filename let basename text=emit "basename"[text];Filename.basename text end
let starts_with prefix text=emit "starts"[prefix;text];Cmd.starts_with prefix text
let drop n text=emit "drop"[string_of_int n;text];Cmd.drop n text
let run io args out=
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
let file io f out=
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
