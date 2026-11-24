module Frozen = Ocaml_pinbox_root_reference
module Protocol = Pinbox_protocol
module Command = Pinbox_command

let require name test = if not test then failwith name
let copied s = Bytes.to_string (Bytes.of_string s)
exception Fault

let () =
  let message = copied "borrowed failure" in
  let error = Pinbox.configuration_failed message in
  require "public exception slot" (Printexc.exn_slot_name error = "Pinbox.Failed");
  (match error with Pinbox.Failed data -> require "exception payload alias" (data == message)
   | _ -> failwith "public constructor");
  let render = Pinbox.failf "%s:%d" in
  let render_old = Frozen.failf "%s:%d" in
  let piece = render message and piece_old = render_old message in
  (match (try piece 61 with Pinbox.Failed text -> text),
         (try piece_old 61 with Frozen.Failed text -> text) with
   | shown, original -> require "failure format and partial application" (shown = original));
  require "generic success alias" (Pinbox.ok_or_fail (Ok message) == message);
  (match Pinbox.ok_or_fail (Error message) with
   | exception Pinbox.Failed borrowed -> require "generic error alias" (borrowed == message)
   | _ -> failwith "generic error slot");
  require "native JSON command aliases"
    (Pinbox.member == Frozen.member && Pinbox.text == Frozen.text &&
     Pinbox.obj == Frozen.obj && Pinbox.parse_native_json == Frozen.parse_native_json &&
     Pinbox.quote == Frozen.quote && Pinbox.utf8 == Frozen.utf8);
  let original = Frozen.command_native and current = Pinbox.command_native in
  require "reply decoder shared with command"
    (current.Command.parse_error_body == Pinbox.reply_native.Protocol.native_reply_decode);
  require "split-lines callback identity pattern"
    ((current.Command.split_lines == Pinbox.wait_native.Pinbox_wait.split_lines) =
     (original.Command.split_lines == Frozen.wait_native.Pinbox_wait.split_lines));
  let values = [Pinbox.Str message; Pinbox.Null] in
  let json = Pinbox.Obj ["message", Pinbox.Str message] in
  require "array field borrows list" (current.Command.array (Pinbox.Arr values) == values);
  require "empty object matches legacy static sharing"
    ((current.Command.empty_object () == current.Command.empty_object ()) =
     (original.Command.empty_object () == original.Command.empty_object ()));
  List.iter (fun text ->
      require "JSON decode result" (current.Command.parse_error_body text = original.Command.parse_error_body text);
      require "JSON parse classification" (current.Command.parse_reply text = original.Command.parse_reply text))
    [""; "[null"; "null"; "{}"; {|{"message": [true,1.5]}|}; "[]"];
  (match Pinbox.reply_native.Protocol.native_reply_error message with
   | Pinbox.Obj ["error", Pinbox.Str borrowed] -> require "reply error borrows text" (borrowed == message)
   | _ -> failwith "reply error JSON");
  require "describe result borrows callback output"
    (Pinbox.describe (fun text -> require "description bytes" (text = Frozen.describe Fun.id json); values) json == values)

module type Root = sig
  exception Failed of string
  val sleep : (int64 -> unit Lwt.t) ref
  val json_call :
    ?timeout:float -> Pinbox_config.inbox -> string -> string -> string ->
    (float Pinbox_json.json, string) result Lwt.t
end

let exercise (module Root : Root) denied =
  let events = ref [] in
  let observe event = events := event :: !events in
  let saved_sleep = !(Root.sleep) and saved_net = !(Net.allowed) in
  Fun.protect
    ~finally:(fun () -> Root.sleep := saved_sleep; Net.allowed := saved_net)
    (fun () ->
      Root.sleep := (fun _ -> failwith "early sleep");
      Net.allowed := (fun _ _ -> failwith "early allow");
      let inbox = { Pinbox_config.host = "host"; addr = "192.0.2.9"; port = 9123; token = "token" } in
      let finish = Root.json_call ~timeout:0.5 inbox "POST" "/v1/request" in
      require "partial request performs no effects" (!events = []);
      let timer, wake = Lwt.task () in
      Lwt.on_cancel timer (fun () -> observe "cancel timer");
      Root.sleep := (fun nanos -> observe (Int64.to_string nanos); timer);
      Net.allowed := (fun address port ->
        observe (address ^ ":" ^ string_of_int port);
        if denied then false else raise Fault);
      let error = function
        | Root.Failed message -> `Failed message
        | Fault -> `Fault
        | e -> failwith (Printexc.to_string e) in
      let stage =
        match finish "body" with
        | exception e -> `Throw (error e)
        | promise ->
            match Lwt.state promise with
            | Lwt.Fail e -> `Reject (error e)
            | Lwt.Return _ -> `Return
            | Lwt.Sleep -> `Pending in
      let observed = List.rev !events in
      if Lwt.is_sleeping timer then Lwt.wakeup_later wake ();
      stage, observed)

let () =
  List.iter (fun denied ->
    let original = exercise (module Frozen) denied in
    let current = exercise (module Pinbox) denied in
    require "live timer and network fields" (List.mem "500000000" (snd original) &&
                                           List.mem "192.0.2.9:9123" (snd original));
    require "exact promise phase and operation sequence" (current = original))
    [false; true];
  print_endline "PASS: Pinbox root preserves its exception slot, raw aliases, formatting, and live timer/network request phases."

let weak value =
  let slot = Weak.create 1 in
  Weak.set slot 0 (Some value);
  fun () -> Weak.check slot 0

let[@inline never] pending_json (module Root : Root) =
  let stale_timer = !(Root.sleep) and stale_stack = !(Net.stack) and stale_allowed = !(Net.allowed) in
  Fun.protect
    ~finally:(fun () -> Root.sleep := stale_timer; Net.stack := stale_stack; Net.allowed := stale_allowed)
    (fun () ->
      let read, wake = Lwt.task () and timer, _ = Lwt.task () in
      let events = ref [] in
      let observe event = events := event :: !events in
      Lwt.on_cancel timer (fun () -> observe "cancel timer");
      Lwt.on_cancel read (fun () -> observe "cancel read");
      let body = copied (String.make 8192 'b') in
      let reader = Bytes.create 8192 in
      let inbox = { Pinbox_config.host = "host"; addr = "127.0.0.1"; port = 80; token = copied "token" } in
      let flow : Net.flow = {
        read = (fun () -> observe "read"; ignore (Sys.opaque_identity reader); read);
        write = (fun _ -> observe "write"; Lwt.return (Ok ()));
        close = (fun () -> observe "close"; Lwt.return_unit);
      } in
      let stack : Net.t = {
        connect = (fun _ _ -> observe "connect"; Lwt.return (Ok flow));
        udp_send = (fun ~src_port:_ _ _ _ -> assert false);
        udp_listen = (fun _ _ -> assert false);
        local_ip = (fun () -> assert false);
      } in
      let probes = [weak inbox; weak body; weak stack; weak flow; weak reader] in
      Root.sleep := (fun _ -> observe "timer"; timer);
      Net.allowed := (fun _ _ -> observe "allowed"; true);
      Net.stack := Some stack;
      let result = Root.json_call inbox "POST" "/" body in
      result, wake, events, probes)

let inspect_json root finish =
  let result, wake, events, probes = pending_json root in
  let alive () =
    Gc.full_major ();
    Gc.full_major ();
    List.map (fun probe -> probe ()) probes in
  require "HTTP read suspends the public JSON promise" (Lwt.state result = Lwt.Sleep);
  let pending = alive () in
  let rejection = Failure (copied "pending read") in
  (match finish with
   | 0 -> Lwt.wakeup wake (`Data "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}")
   | 1 -> Lwt.wakeup_exn wake rejection
   | _ -> Lwt.cancel result);
  (match finish, Lwt.state result with
   | 0, Lwt.Return (Ok (Pinbox.Obj [])) -> ()
   | 1, Lwt.Fail error when error == rejection -> ()
   | 2, Lwt.Fail Lwt.Canceled -> ()
   | _ -> failwith "public JSON phase or rejection identity");
  let after = alive () in
  ignore (Sys.opaque_identity result);
  pending, after, List.rev !events

let () =
  List.iter (fun finish ->
    let prior = inspect_json (module Frozen) finish in
    require "public JSON Weak scopes and operation order" (inspect_json (module Pinbox) finish = prior))
    [0; 1; 2];
  print_endline "PASS: Pinbox root public pending response, rejection and cancellation retain legacy Weak scopes."
