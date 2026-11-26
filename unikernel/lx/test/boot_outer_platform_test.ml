let frozen_registration () =
  let open Cmdliner in
  let module B = Boot_arguments in
  let occurrence = ["raw",`Raw;"screen",`Screen;"quiet",`Quiet] in
  B.create {
    string_option=(fun spec -> let metadata=spec.B.string_info in
      Mirage_runtime.register_arg Arg.(value & opt string spec.B.string_default & info metadata.B.option_names ?doc:metadata.B.option_doc));
    strings_option=(fun spec -> let metadata=spec.B.strings_info in
      Mirage_runtime.register_arg Arg.(value & opt_all string spec.B.strings_default & info metadata.B.option_names ?doc:metadata.B.option_doc));
    integer_option=(fun spec -> let metadata=spec.B.integer_info in
      Mirage_runtime.register_arg Arg.(value & opt int spec.B.integer_default & info metadata.B.option_names ?doc:metadata.B.option_doc));
    flag_false=(fun metadata ->
      Mirage_runtime.register_arg Arg.(value & flag & info metadata.B.option_names ?doc:metadata.B.option_doc));
    console_option=(fun spec -> let metadata=spec.B.console_info in
      Mirage_runtime.register_arg Arg.(value & opt (enum spec.B.console_values) spec.B.console_default & info metadata.B.option_names ?doc:metadata.B.option_doc));
  } `Raw `Screen `Quiet occurrence

let argument_defaults init =
  Mirage_runtime.registered := 0;
  Mirage_runtime.observed := [];
  let schema = init () in
  let g = Boot_arguments.register_public schema in
  let allow = Boot_arguments.register_strings schema in
  let values =
    (g.getter_cmd (),g.getter_cwd (),g.getter_rows (),g.getter_cols (),g.getter_console (),
     g.getter_trace (),g.getter_envs (),g.getter_dumps (),g.getter_timeout (),
     g.getter_stdin_null (),g.getter_workspace_backend (),allow ()) in
  values,!Mirage_runtime.registered,List.rev !Mirage_runtime.observed

module Stack = struct
  type receiver = src:Ipaddr.t -> dst:Ipaddr.t -> src_port:int -> Cstruct.t -> unit Lwt.t
  type t = { events : string list ref; listener : receiver option ref }
  let add t text = t.events := text :: !(t.events)
  module TCP = struct
    type nonrec t = t
    type flow = t
    type error = unit
    type write_error = unit
    let create_connection ?keepalive t (address,port) =
      if keepalive<>None then failwith "keepalive default changed";
      add t (Printf.sprintf "connection:%s:%d" (Ipaddr.to_string address) port);
      Lwt.return (Ok t)
    let read _ = Lwt.return (Ok `Eof)
    let write _ _ = Lwt.return (Ok ())
    let close _ = Lwt.return_unit
    let pp_error formatter () = Format.pp_print_string formatter "tcp error"
    let pp_write_error formatter () = Format.pp_print_string formatter "write error"
  end
  module UDP = struct
    type nonrec t = t
    type error = unit
    let write ?src:_ ?(src_port=0) ?ttl:_ ~dst ~dst_port t payload =
      add t (Printf.sprintf "send:%d:%s:%d:%s" src_port (Ipaddr.to_string dst)
        dst_port (Cstruct.to_string payload));
      Lwt.return (Ok ())
    let listen t ~port callback =
      add t ("listen:" ^ string_of_int port);
      t.listener := Some callback
  end
  module IP = struct
    type nonrec t = t
    let configured_ips t =
      add t "prefixes";
      [Ipaddr.Prefix.of_string_exn "192.0.2.9/32"]
  end
  let tcp t = add t "tcp"; t
  let udp t = add t "udp"; t
  let ip t = add t "ip"; t
end

module Frozen (S : Tcpip.Stack.V4V6) = struct
  let make s : Net.t = Boot_network.make {
    Boot_network.address=Ipaddr.of_string_exn;address_text=Ipaddr.to_string;
    to_buffer=Cstruct.of_string;to_text=Cstruct.to_string;
    tcp=(fun () -> S.tcp s);connect=S.TCP.create_connection;
    read=S.TCP.read;write=S.TCP.write;close=S.TCP.close;
    error=Fmt.to_to_string S.TCP.pp_error;write_error=Fmt.to_to_string S.TCP.pp_write_error;
    udp=(fun () -> S.udp s);
    send=(fun stack source address port buffer -> S.UDP.write ~src_port:source ~dst:address ~dst_port:port stack buffer);
    listen=(fun stack port callback -> S.UDP.listen stack ~port (fun ~src ~dst:_ ~src_port buffer -> callback src src_port buffer));
    ip=(fun () -> S.ip s);prefixes=S.IP.configured_ips;prefix_address=Ipaddr.Prefix.address;
  }
end

let network_trace make =
  let t = {Stack.events=ref []; listener=ref None} in
  let network = make t in
  let construction = !(t.events) in
  Lwt_main.run (network.Net.udp_send ~src_port:101 "192.0.2.5" 303 "packet");
  network.udp_listen 404 (fun address port bytes ->
    Stack.add t (Printf.sprintf "received:%s:%d:%s" address port bytes));
  let receiver = Option.get !(t.listener) in
  Lwt_main.run (receiver ~src:(Ipaddr.of_string_exn "192.0.2.6") ~dst:(Ipaddr.of_string_exn "192.0.2.5")
    ~src_port:505 (Cstruct.of_string "payload"));
  let local_address = network.local_ip () in
  let connection = match Lwt_main.run (network.connect "192.0.2.5" 606) with Ok _ -> true | _ -> false in
  construction,local_address,connection,List.rev !(t.events)

let () =
  if argument_defaults frozen_registration <> argument_defaults Boot_outer_arguments.create then
    failwith "raw Cmdliner defaults or registration/getter order differ";
  let module Old = Frozen (Stack) in
  let module New = Boot_outer_net.Make (Stack) in
  if network_trace Old.make <> network_trace New.make then
    failwith "raw Mirage stack labels, payload or startup timing differ";
  print_endline "PASS: actual Cmdliner registrations and typed Mirage provider and UDP label order"
