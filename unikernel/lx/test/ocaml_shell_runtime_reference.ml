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
