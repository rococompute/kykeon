(* Frozen public apply_mode and Builtin_chmod at a688eac. Raw node fields,
   symbolic callback, Hashtbl recursion and native async expressions remain. *)
open Lwt.Infix
module A=Shell_chmod_adapter
module Actual_vfs=Vfs
type effects=(Vfs.node,(string,Vfs.node)Hashtbl.t)A.effects
let current:effects option ref=ref None
let ops()=Option.get !current
let int_of_string_opt text=(ops()).A.modes.A.integer text
let drop index text=(ops()).A.modes.A.drop index text
module String=struct include String
 let length text=(ops()).A.modes.A.length text
 let get text index=(ops()).A.modes.A.get text index
 let split_on_char sep text=(ops()).A.modes.A.split sep text
 let fold_left callback initial text=(ops()).A.modes.A.fold callback initial text
end
module Hashtbl=struct include Hashtbl let iter callback table=(ops()).A.iter callback table end
module Vfs=struct include Actual_vfs
 let resolve ~cwd:_ path=(ops()).A.resolve path,"resolved"
 let mk (_:kind) (_:int)=(ops()).A.dummy()
end
let opt_flags args=(ops()).A.options args;([],[])
(* chmod MODE: octal or symbolic ([ugoa]*[+-=][rwxX]*, comma separated) *)
let apply_mode spec (n : Vfs.node) =
  match int_of_string_opt ("0o" ^ spec) with
  | Some m -> n.mode <- m; true
  | None ->
      List.for_all
        (fun clause ->
          let i = ref 0 and who = ref 0 in
          while !i < String.length clause && String.contains "ugoa" clause.[!i] do
            (who := !who lor match clause.[!i] with 'u' -> 0o4700 | 'g' -> 0o2070 | 'o' -> 0o1007 | _ -> 0o7777);
            incr i
          done;
          let who = if !who = 0 then 0o7777 else !who in
          if !i >= String.length clause || not (String.contains "+-=" clause.[!i]) then false
          else
            let op = clause.[!i] in
            let perms = String.fold_left (fun a c -> a lor match c with 'r' -> 0o444 | 'w' -> 0o222 | 'x' -> 0o111 | 'X' -> (match n.kind with Dir _ -> 0o111 | _ -> if n.mode land 0o111 <> 0 then 0o111 else 0) | 's' -> 0o6000 | 't' -> 0o1000 | _ -> 0) 0 (drop (!i + 1) clause) in
            let bits = perms land who in
            (match op with '+' -> n.mode <- n.mode lor bits | '-' -> n.mode <- n.mode land lnot bits | _ -> n.mode <- (n.mode land lnot (who land 0o7777)) lor bits);
            true)
        (String.split_on_char ',' spec)

module State=struct type state={mutable state_cwd:string}end
type io={state:State.state}
type output=Shell.out={o:string->unit Lwt.t;e:string->unit Lwt.t}
let run_raw effects args (out:Shell.out)=
 current:=Some effects;
 let io={state={State.state_cwd="/"}}in
 let fail text=out.e text>|=fun()->1 in

          let fl, rest = opt_flags (List.filter (fun a -> a <> "-R" && a <> "--recursive" && a <> "-v" && a <> "-f" && a <> "-c") args) in
          ignore fl;
          let mode, files = match args |> List.filter (fun a -> a <> "-R" && a <> "--recursive" && a <> "-v" && a <> "-f" && a <> "-c") with m :: fs -> (m, fs) | [] -> ("", []) in
          ignore rest;
          let recursive = List.mem "-R" args || List.mem "--recursive" args in
          if mode = "" || files = [] then fail "chmod: missing operand\n"
          else
            Lwt_list.fold_left_s
              (fun rc f ->
                match Vfs.resolve ~cwd:io.state.State.state_cwd f with
                | n, _ ->
                    let rec apply (n : Vfs.node) = ignore (apply_mode mode n); if recursive then match n.kind with Dir h -> Hashtbl.iter (fun _ c -> apply c) h | _ -> () in
                    if apply_mode mode (Vfs.mk (File { data = Vfs.Mem { b = Bytes.empty; size = 0 } }) 0) then (apply n; Lwt.return rc)
                    else out.e ("chmod: invalid mode: '" ^ mode ^ "'\n") >|= fun () -> 1
                | exception Vfs.Err _ -> out.e ("chmod: cannot access '" ^ f ^ "': No such file or directory\n") >|= fun () -> 1)
              0 files

let run effects args=run_raw effects args {Shell.o=(fun _->Lwt.return_unit);e=effects.A.stderr}
