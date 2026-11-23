(* Exact public creation bodies from 00b07c0; only primitives are hooked. *)
open Creation_fixture
let new_proc ?(parent : proc option) () =
  next_pid := Process.next_identifier !next_pid;
  let pid = !next_pid in
  let p = { process_state = Process.initial pid (Option.map (fun p -> p.process_state) parent)
    (Hashtbl.create 8) (Hashtbl.create 8) } in
  Hashtbl.replace procs pid p;
  p

let new_thread ?tid p ctx =
  let tid = match tid with Some t -> t | None -> next_pid := Process.next_identifier !next_pid; !next_pid in
  let th = { tid; proc = p; ctx; clear_tid = 0; alive = true; sigmask = 0; altstack = (0, 2, 0); pending = []; interrupt = None } in
  (let __kykeon_process_value = (th :: (p).process_state.Process.proc_threads) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_threads __kykeon_process_target.process_state __kykeon_process_value);
  th
