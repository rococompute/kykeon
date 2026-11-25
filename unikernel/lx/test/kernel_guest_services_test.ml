open Kernel_proc_layout.Layout

let require message passed = if not passed then failwith message

let make_thread () =
  let proc = {process_state=Kernel_process.initial 61 None (Hashtbl.create 4) (Hashtbl.create 4)} in
  {tid=19;proc;ctx=31;clear_tid=0;alive=true;sigmask=0;altstack=(0,0,0);pending=[];interrupt=None}

let scenario build =
  let thread = make_thread () in
  let scope = Lwt.new_key () in
  let seen = ref [] in
  let failed = ref None in
  let pending,_ = Lwt.task () in
  let wait ?deadline owner condition =
    require "original owner and empty predicate are borrowed"
      (owner==thread && condition ()=None);
    seen := (deadline,owner.proc.process_state.Kernel_process.proc_pid,Lwt.get scope) :: !seen;
    match !failed with Some error -> raise error | None -> pending
  in
  let suspend,deadline = build wait in
  let at = deadline thread in
  require "service assembly and owner partial application stay quiet" (!seen=[]);
  thread.proc.process_state <- {thread.proc.process_state with Kernel_process.proc_pid=97};
  Lwt.with_value scope (Some 44) (fun () ->
    require "signal suspension returns the exact wait promise" (suspend thread==pending);
    require "system deadline returns the exact wait promise" (at 57==pending));
  let fault = Failure "raw wait invocation" in
  failed := Some fault;
  let catches call = try ignore (call ()); false with error -> error==fault in
  require "both synchronous wait faults keep exact identity"
    (catches (fun () -> suspend thread) && catches (fun () -> at min_int));
  Lwt.cancel pending;
  require "cancellation sees the original pending promise"
    (match Lwt.state pending with Lwt.Fail Lwt.Canceled -> true | _ -> false);
  List.rev !seen

let checked wait =
  let unused _ = failwith "unused system primitive" in
  let operations = Kernel_guest_services.system unused unused unused unused unused unused
    unused unused unused unused unused wait unused in
  Kernel_guest_services.suspend wait,
  (fun thread -> (operations thread (fun value -> value)).Kernel_system.wait)

let frozen (wait : (thread,unit) Kernel_wait_root.labelled_wait) =
  (fun thread -> wait thread (fun () -> (None : unit option))),
  (fun thread deadline -> wait ~deadline thread (fun () -> (None : unit option)))

let () =
  let expected = [None,97,Some 44; Some 57,97,Some 44; None,97,None; Some min_int,97,None] in
  require "original and checked labels, deadline words and saved context"
    (scenario frozen=expected && scenario checked=expected);
  print_endline "PASS: checked signal/system waits preserve original deadline, owner, faults and raw promise phases."
