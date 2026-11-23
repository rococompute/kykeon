module Shell_runtime_adapter=Ocaml_shell_runtime_adapter_reference
(* Frozen a688eac external_ body. Only the timer module is passed through a
   test-selectable primitive; production comparisons use the real host fake. *)
open Lwt.Infix
module State=Shell.State
module Native_sleep=Mirage_sleep
let sleep=ref Native_sleep.ns
module Mirage_sleep=struct let ns duration=(!sleep)duration end
let external_ (io:Shell.io) argv ~stdin (out:Shell.out) =
  (* The hook may read all of stdin before it runs the command (the
     workspace hook sends it to the host with the request).  Unless stdin is
     a pipe, file or here-document, it is the agent's own: a terminal, or the
     pipe a coding agent's tool keeps open, whose end never comes.  Then the
     command gets only input that arrives promptly, as with a real program
     that does not read stdin at all (python3 -m json.tool FILE). *)
  let stdin =
    if io.piped then stdin
    else fun () ->
      let p = stdin () in
      match Lwt.state p with
      | Lwt.Return _ | Lwt.Fail _ -> p
      | Lwt.Sleep -> Lwt.pick [ p; (Mirage_sleep.ns 200_000_000L >|= fun () -> "") ]
  in
  let spawned =
    match io.spawn with
    | Some spawn -> spawn ~cwd:io.state.State.state_cwd ~env:io.state.State.state_env argv ~stdin:(if io.piped then Some stdin else None) ~out:out.o ~err:out.e
    | None -> Lwt.return_none
  in
  spawned >>= function
  | Some rc -> Lwt.return rc
  | None -> (
      io.action ~cwd:io.state.State.state_cwd argv ~stdin >>= function
      | Some (rc, o, e) -> out.o o >>= fun () -> out.e e >|= fun () -> rc
      | None ->
          out.e ("sh: " ^ List.hd argv ^ ": command not found\n") >|= fun () -> 127)


(* Same frozen prompt-input branch exposed for promise-identity probes. *)
let prompt_input stdin () =
 let p=stdin()in match Lwt.state p with
 |Lwt.Return _|Lwt.Fail _->p
 |Lwt.Sleep->Lwt.pick[p;(Mirage_sleep.ns 200_000_000L >|=fun()->"")]

(* Frozen scope and entrypoint wrappers, using the same public IO/state ABI. *)
exception Exit_shell=Shell.Exit_shell
exception Return=Shell.Return
exception Break=Shell.Break
exception Continue=Shell.Continue
let read_fd=Shell.read_fd
let write_fd=Shell.write_fd
let command=Shell.command
let script_exit f = Lwt.catch f (function Exit_shell rc -> Lwt.return rc | Return rc -> Lwt.return rc | Break _ | Continue _ -> Lwt.return 0 | e -> Lwt.fail e)

(* run [f] with the shell state it may change restored afterwards *)
let subshell (io:Shell.io) f =
  let saved = io.state and channels = io.channels and piped = io.piped in
  Lwt.finalize (fun () -> script_exit f) (fun () ->
      io.state <- State.restore_scope saved io.state;
      io.channels <- channels; io.piped <- piped;
      Lwt.return_unit)

let run (io:Shell.io) argv =
  (* like bash, PWD names the working directory from the start *)
  (io.state <- State.with_env io.state (("PWD", io.state.State.state_cwd) :: List.remove_assoc "PWD" io.state.State.state_env));
  let stdin () =
    let b = Buffer.create 256 in
    let rec go () = read_fd io 0 65536 >>= fun s -> if s = "" then Lwt.return (Buffer.contents b) else (Buffer.add_string b s; go ()) in
    go ()
  in
  Lwt.catch
    (fun () -> script_exit (fun () -> command io argv ~stdin { o = write_fd io 1; e = write_fd io 2 }))
    (fun e -> write_fd io 2 ("sh: internal error: " ^ Printexc.to_string e ^ "\n") >|= fun () -> 2)

(* Identical snapshot/finalizer and publication bodies with storage and checked
   state operations made explicit solely for primitive-fault/order observation. *)
let subshell_with (e:(_,_,_)Shell_runtime_adapter.scope_effects) protect io f=
 let saved=e.scope_state io and channels=e.scope_channels io and piped=e.scope_piped io in
 Lwt.finalize(fun()->protect f)(fun()->
  e.scope_put_state io(e.scope_combine saved(e.scope_state io));
  e.scope_put_channels io channels;e.scope_put_piped io piped;Lwt.return_unit)
let prepare_with (e:(_,_,_,_)Shell_runtime_adapter.top_effects) io pwd=
 e.top_put io(e.top_with_env(e.top_state io)((pwd,e.top_cwd io)::e.top_remove pwd(e.top_env io)))
