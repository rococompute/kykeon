(* Independent direct composition from the previous public facade. This keeps
   the producer call sites visible to the native compiler as the original did. *)
module Before = struct
  let snapshot = Workspace_root_runtime.snapshot
  let apply = Workspace_root_runtime.apply
  let exchange = Workspace_root_runtime.exchange
  let control_operations = Workspace_public_runtime.assemble_operations exchange apply snapshot
  let create = Workspace_root_runtime.create_for control_operations
  let call = Workspace_root_runtime.call_for control_operations
  let fetch = Workspace_root_runtime.fetch_for control_operations
  let checkpoint = Workspace_root_runtime.checkpoint_for control_operations
end
let require label condition = if not condition then failwith label
let collect () = Gc.full_major (); Gc.full_major ()
let measure f =
  collect ();
  let before = Gc.allocated_bytes () in
  for _ = 1 to 1000 do
    (try ignore (Sys.opaque_identity (f ())) with _ -> ())
  done;
  Gc.allocated_bytes () -. before
let same label old fresh =
  let before = measure old and after = measure fresh in
  Printf.printf "%s %.0f/%.0f B\n%!" label before after;
  require label (before = after)
let () =
  let host = Bytes.to_string (Bytes.of_string "host") in
  let token = Bytes.to_string (Bytes.of_string "token") in
  let create () = Before.create ~host ~port:8173 ~token ~root:"/workspace" in
  let current () = Workspace.create ~host ~port:8173 ~token ~root:"/workspace" in
  let old = create () and fresh = current () in
  require "original host and token objects" (old.host == host && fresh.host == host && old.token == token && fresh.token == token);
  same "workspace public create" create current;
  let stack = !(Net.stack) in
  Fun.protect ~finally:(fun () -> Net.stack := stack) (fun () ->
    Net.stack := None;
    let fields = ["CHECKPOINT"] in
    same "workspace public call with no stack" (fun () -> Before.call old fields) (fun () -> Workspace.call fresh fields);
    same "workspace public fetch with no stack" (fun () -> Before.fetch old) (fun () -> Workspace.fetch fresh);
    same "workspace public checkpoint with absent root" (fun () -> Before.checkpoint old) (fun () -> Workspace.checkpoint fresh));
  print_endline "PASS: compiler-owned Workspace publication preserves direct provider composition, original objects and exact public allocation."
