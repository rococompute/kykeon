module Frozen = Ocaml_workspace_root_reference

module type Root = sig
  type entry = Workspace_protocol.entry =
    { path : string; mode : int; data : string option }
  type t = Workspace_public_runtime.Layout.t =
    { host : string; port : int; token : string; root : string; lock : Lwt_mutex.t }
  val create : host:string -> port:int -> token:string -> root:string -> t
  val exchange : t -> string list -> string list Lwt.t
  val exchange_operations : unit -> (t, Net.t, Net.flow, Buffer.t) Workspace_exchange.operations
  val control_operations : unit -> (t, Lwt_mutex.t) Workspace_control.operations
end

let weak value =
  let slot = Weak.create 1 in
  Weak.set slot 0 (Some value);
  fun () -> Weak.check slot 0

let collect () = Gc.full_major (); Gc.full_major ()

let wire fields =
  let text = Workspace_protocol.encode_wire fields in
  let buffer = Buffer.create 16 in
  Workspace_protocol.put_wire_int buffer (String.length text);
  Buffer.add_string buffer text;
  Buffer.contents buffer

let stack connect : Net.t =
  { connect; udp_send = (fun ~src_port:_ _ _ _ -> Lwt.return_unit);
    udp_listen = (fun _ _ -> ()); local_ip = (fun () -> "") }

let with_network test =
  let allow = !Net.allowed and stack = !Net.stack in
  Fun.protect ~finally:(fun () -> Net.allowed := allow; Net.stack := stack) test

let operation_aliases (module X : Root) =
  let host = Bytes.unsafe_to_string (Bytes.of_string "borrowed host") in
  let token = Bytes.unsafe_to_string (Bytes.of_string "borrowed token") in
  let create = X.create ~port:(-17) ~host in
  let workspace = create ~root:"before/../actual" ~token in
  assert (workspace.host == host && workspace.token == token);
  assert (workspace.port = -17 && workspace.root = "/actual");
  let ops = X.exchange_operations () in
  let close () = Lwt.return_unit in
  let flow : Net.flow =
    { read = (fun () -> Lwt.return `Eof); write = (fun _ -> Lwt.return (Ok ())); close } in
  assert (ops.host workspace == host && ops.port workspace = -17);
  assert (ops.cleanup flow == close && ops.encode == Workspace_protocol.encode_wire);
  assert (ops.decode == Workspace_protocol.decode_wire && ops.put == Workspace_protocol.put_wire_int);
  let primitive_aliases =
    [ops.create == Buffer.create; ops.contents == Buffer.contents;
     ops.length == String.length; ops.substring == String.sub;
     ops.get_byte == String.get; ops.byte == Char.code] in
  let net = stack (fun _ _ -> Lwt.return (Ok flow)) in
  Net.stack := Some net;
  Net.allowed := (fun _ _ -> false);
  let allow_at_port = ops.allowed host in
  Net.allowed := (fun value port -> value == host && port = -17);
  assert (Option.get (ops.stack ()) == net && allow_at_port (-17) && ops.allowed host (-17));
  Net.stack := None;
  Net.allowed := (fun _ _ -> false);
  assert (ops.stack () = None && not (ops.allowed host (-17)));
  let control = X.control_operations () in
  assert (control.workspace_lock workspace == workspace.lock &&
          control.exchange == X.exchange && control.workspace_token workspace == token);
  primitive_aliases

let exchange (module X : Root) stop =
  let context = Lwt.new_key () in
  let events = ref [] in
  let add name = events := (name, Lwt.get context) :: !events in
  let connect, finish_connect = Lwt.task () in
  let close, finish_close = Lwt.task () in
  let failure = Failure (Bytes.unsafe_to_string (Bytes.of_string "borrowed network failure")) in
  let payload = wire ["ok"; "response\000\255"] in
  let[@inline never] start () =
    let host = Bytes.unsafe_to_string (Bytes.of_string "wire host") in
    let token = Bytes.unsafe_to_string (Bytes.of_string "wire token") in
    let workspace = X.create ~host ~port:1880 ~token ~root:"/wire" in
    Net.allowed := (fun host' port ->
      assert (host' == host && port = 1880);
      add "allowed";
      if stop = 1 then raise failure;
      true);
    let network = stack (fun host' port ->
      assert (host' == host && port = 1880);
      add "connect"; connect) in
    Net.stack := Some network;
    let workspace_alive = weak workspace and stack_alive = weak network in
    let state = match Lwt.with_value context (Some 2) (fun () -> X.exchange workspace ["request"]) with
      | promise -> `Promise promise
      | exception error -> assert (error == failure); `Thrown in
    Net.stack := None;
    Net.allowed := (fun _ _ -> false);
    state, workspace_alive, stack_alive
  in
  let started, workspace_alive, stack_alive = start () in
  collect ();
  let owners = workspace_alive (), stack_alive () in
  let outcome =
    match started with
    | `Thrown -> `Thrown
    | `Promise result when stop = 1 ->
        (match Lwt.state result with
        | Lwt.Fail error -> assert (error == failure); `Rejected
        | _ -> failwith "expected original allowance fault")
    | `Promise result when stop = 3 ->
        assert (Lwt.is_sleeping result);
        Lwt.with_value context (Some 5) (fun () -> Lwt.cancel result);
        (match Lwt.state result, Lwt.state connect with
        | Lwt.Fail Lwt.Canceled, Lwt.Fail Lwt.Canceled -> `Cancelled
        | _ -> failwith "exchange cancellation changed the pending connection")
    | `Promise result ->
        assert (Lwt.is_sleeping result);
        let[@inline never] attach_flow () =
          let flow : Net.flow =
            { read = (fun () -> add "read"; Lwt.return (`Data payload));
              write = (fun encoded ->
                assert (encoded = wire ["request"]);
                add "write"; Lwt.return (Ok ()));
              close = (fun () -> add "close"; close) } in
          let alive = weak flow in
          Lwt.with_value context (Some 3) (fun () -> Lwt.wakeup finish_connect (Ok flow));
          alive
        in
        let flow_alive = attach_flow () in
        assert (Lwt.is_sleeping result);
        collect ();
        let before = flow_alive () in
        Lwt.with_value context (Some 4) (fun () ->
          if stop = 2 then Lwt.wakeup_exn finish_close failure else Lwt.wakeup finish_close ());
        let result = match Lwt.state result with
          | Lwt.Return fields -> assert (fields = ["response\000\255"]); `Response
          | Lwt.Fail error -> assert (error == failure); `Rejected
          | Lwt.Sleep -> failwith "exchange cleanup did not settle" in
        collect ();
        `Completed (result, before, flow_alive ())
  in
  outcome, owners, List.rev !events

let labelled_factory () =
  let phases = ref [] and failure = Failure "control factory fault" in
  let provider () = phases := "provider" :: !phases; raise failure in
  let old ~host ~port ~token ~root = Workspace_control.create (provider ()) host port token root in
  let current = Workspace_root_runtime.create_for provider in
  let invoke (create : host:string -> port:int -> token:string -> root:string -> Workspace.t) =
    phases := [];
    let partial = create ~port:1 ~root:"early" in
    let partial = partial ~host:"delayed" in
    assert (!phases = []);
    (match partial ~token:"final" with
    | _ -> failwith "unreachable creation"
    | exception error -> assert (error == failure));
    !phases
  in
  assert (invoke current = invoke old && !phases = ["provider"])

let control_factory_scopes () =
  let phases = ref [] and failure = Failure "control assembly" in
  let provider () = phases := "provider" :: !phases; raise failure in
  let owner = Frozen.create ~host:"h" ~port:1 ~token:"t" ~root:"/control" in
  let invoke callback arg =
    (match callback arg with
    | _ -> failwith "expected synchronous assembly fault"
    | exception error -> assert (error == failure));
    assert (!phases = ["provider"]);
    phases := []
  in
  let old_call workspace fields =
    Workspace_control.run_call (provider ()) workspace fields in
  let new_call = Workspace_root_runtime.call_for provider in
  let old_partial = old_call owner and new_partial = new_call owner in
  assert (!phases = []);
  invoke old_partial ["request"];
  invoke new_partial ["request"];
  invoke (fun workspace -> Workspace_control.run_fetch (provider ()) workspace) owner;
  invoke (Workspace_root_runtime.fetch_for provider) owner;
  invoke (fun workspace -> Workspace_control.run_checkpoint (provider ()) workspace) owner;
  invoke (Workspace_root_runtime.checkpoint_for provider) owner

let () =
  assert (Workspace.limit = Frozen.limit && Workspace.encode == Frozen.encode);
  assert (Workspace.decode == Frozen.decode && Workspace.parts == Frozen.parts);
  assert (Workspace.entries == Frozen.entries && Workspace.guest_only == Frozen.guest_only);
  let old = (module Frozen : Root) and checked = (module Workspace : Root) in
  with_network (fun () ->
    let frozen_aliases = operation_aliases old in
    assert (operation_aliases checked = frozen_aliases);
    for stop = 0 to 3 do
      assert (exchange old stop = exchange checked stop)
    done);
  labelled_factory ();
  control_factory_scopes ();
  print_endline "PASS: Workspace root protocol aliases, live network providers, labelled saturation, faults and Weak scopes"
