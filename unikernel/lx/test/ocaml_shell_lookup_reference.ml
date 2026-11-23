(* Frozen Builtin_type/Builtin_which from f0563e0. Raw output record is the
   actual public Shell.out; only storage/list/byte/path primitives are hooked. *)
open Lwt.Infix
exception Fault of int
exception Harness_failure of string
let scope:string Lwt.key=Lwt.new_key()
let events=ref[]and ordinal=ref 0 and fault=ref None
let injected:exn ref=ref(Fault 0)
let hook=ref(fun (_:string)->())
let emit name text=
 events:=(name,Stdlib.List.map(fun s->Bytes.to_string(Bytes.of_string s))text,Lwt.get scope)::!events;
 let n= !ordinal in incr ordinal;if Some n= !fault then raise !injected;(!hook)name
module State=struct type state={state_funcs:(string*int)list;paths:(string*string)list}end
type io={mutable state:State.state}
let functions io=emit"functions"[];io.state.State.state_funcs
let shell_builtins=["echo";"same";"function_builtin"]
module String=struct include String
 let get value index=emit"byte"[value;string_of_int index];String.get value index
end
module List=struct include List
 let filter predicate values=emit"filter"[];List.filter predicate values
 let mem_assoc name values=emit"has_function"[name];List.mem_assoc name values
end
let builtin name=emit"builtin"[name];Stdlib.List.mem name shell_builtins
let lookup io name=emit"lookup"[name];Stdlib.List.assoc_opt name io.state.State.paths

let type_command io args (out:Shell.out) path_lookup =
          let names = List.filter (fun a -> a <> "" && a.[0] <> '-') args in
          let tflag = List.mem "-t" args and pflag = List.mem "-p" args || List.mem "-P" args in
          Lwt_list.fold_left_s
            (fun rc n ->
              if List.mem_assoc n (functions io) && not pflag then out.o (if tflag then "function\n" else n ^ " is a function\n") >|= fun () -> rc
              else if builtin n && not pflag then out.o (if tflag then "builtin\n" else n ^ " is a shell builtin\n") >|= fun () -> rc
              else match path_lookup n with
                | Some p -> out.o (if tflag then "file\n" else if pflag then p ^ "\n" else n ^ " is " ^ p ^ "\n") >|= fun () -> rc
                | None -> (if tflag || pflag then Lwt.return_unit else out.e ("sh: type: " ^ n ^ ": not found\n")) >|= fun () -> 1)
            0 names

let which_command io name args (out:Shell.out) path_lookup =
          let names = List.filter (fun a -> a <> "" && a.[0] <> '-') args in
          let verbose = List.mem "-V" args in
          Lwt_list.fold_left_s
            (fun rc n ->
              if name = "command" && (List.mem_assoc n (functions io) || builtin n) then out.o (if verbose then n ^ " is a shell builtin\n" else n ^ "\n") >|= fun () -> rc
              else match path_lookup n with
                | Some p -> out.o ((if verbose then n ^ " is " ^ p else p) ^ "\n") >|= fun () -> rc
                | None -> Lwt.return 1)
            0 names

(* Exact public-record boundary, without an effects facade. *)
let actual_type (io:Shell.io) args (out:Shell.out) path_lookup =
 let module State=Shell_state in let module List=Stdlib.List in let module String=Stdlib.String in
 let shell_builtins=Shell.shell_builtins in

          let names = List.filter (fun a -> a <> "" && a.[0] <> '-') args in
          let tflag = List.mem "-t" args and pflag = List.mem "-p" args || List.mem "-P" args in
          Lwt_list.fold_left_s
            (fun rc n ->
              if List.mem_assoc n io.state.State.state_funcs && not pflag then out.o (if tflag then "function\n" else n ^ " is a function\n") >|= fun () -> rc
              else if List.mem n shell_builtins && not pflag then out.o (if tflag then "builtin\n" else n ^ " is a shell builtin\n") >|= fun () -> rc
              else match path_lookup n with
                | Some p -> out.o (if tflag then "file\n" else if pflag then p ^ "\n" else n ^ " is " ^ p ^ "\n") >|= fun () -> rc
                | None -> (if tflag || pflag then Lwt.return_unit else out.e ("sh: type: " ^ n ^ ": not found\n")) >|= fun () -> 1)
            0 names

(* Exact public-record boundary, without an effects facade. *)
let actual_which (io:Shell.io) name args (out:Shell.out) path_lookup =
 let module State=Shell_state in let module List=Stdlib.List in let module String=Stdlib.String in
 let shell_builtins=Shell.shell_builtins in

          let names = List.filter (fun a -> a <> "" && a.[0] <> '-') args in
          let verbose = List.mem "-V" args in
          Lwt_list.fold_left_s
            (fun rc n ->
              if name = "command" && (List.mem_assoc n io.state.State.state_funcs || List.mem n shell_builtins) then out.o (if verbose then n ^ " is a shell builtin\n" else n ^ "\n") >|= fun () -> rc
              else match path_lookup n with
                | Some p -> out.o ((if verbose then n ^ " is " ^ p else p) ^ "\n") >|= fun () -> rc
                | None -> Lwt.return 1)
            0 names

let actual_lookup (io:Shell.io) n =
 let module State=Shell_state in let module List=Stdlib.List in let module String=Stdlib.String in

    let path = try List.assoc "PATH" io.state.State.state_env with Not_found -> "/usr/bin:/bin" in
    List.find_map (fun d -> let p = (if d = "" then "." else d) ^ "/" ^ n in if Vfs.lookup ~cwd:io.state.State.state_cwd p <> None then Some p else None) (String.split_on_char ':' path)

