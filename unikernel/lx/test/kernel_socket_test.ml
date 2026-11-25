module S = Kernel_socket
module R = Ocaml_kernel_socket_reference
module Native = Kernel_socket_runtime
module Frozen = Kernel_socket_adapter.Make(R.Guest)

let () =
  Guest.socket_get_u32 := R.Guest.get_u32;
  Guest.socket_peek := R.Guest.peek;
  Guest.abi_memset := R.Guest.memset;
  Guest.abi_set_u16 := R.Guest.set_u16;
  Guest.abi_set_u32 := R.Guest.set_u32;
  Guest.abi_poke := R.Guest.poke

let read_address, write_address = Native.addresses Native.perform
  (fun ?parse:_ ?clear_error action -> Native.perform ~parse:R.Guest.parse ?clear_error action)

let checks = ref 0
let compare_case label expected actual =
  incr checks;
  if expected <> actual then failwith ("socket policy differs: " ^ label ^ " #" ^ string_of_int !checks)
let capture ?failure ?(initial=[]) ?(reader=fun _ -> 0) f = R.capture ?failure ~initial ~reader f
let write ?failure domain address lenp ip port =
  compare_case ("write " ^ ip ^ ":" ^ string_of_int port)
    (capture ?failure (fun () -> R.write_sockaddr domain address lenp ip port))
    (capture ?failure (fun () -> write_address domain address lenp ip port))
let read ?failure address family bytes =
  let initial = [address+2, "\031\144"; address+4, bytes] in
  let reader _ = family in
  compare_case "read"
    (capture ?failure ~initial ~reader (fun () -> R.read_sockaddr address))
    (capture ?failure ~initial ~reader (fun () -> read_address address))
let option ?failure tag creator kind error level opt datap lenp length =
  let view = match tag with 0 -> R.Missing | 1 -> R.Pair {creator_pid=creator}
    | 2 -> R.Internet {stype=kind;serr=error} | _ -> R.Other in
  let model = match tag with 0 -> S.Socket_missing | 1 -> S.Socket_pair creator
    | 2 -> S.Socket_internet(kind,error) | _ -> S.Socket_other in
  let reader _ = length in
  compare_case "option"
    (capture ?failure ~reader (fun () -> R.get_option view level opt datap lenp))
    (capture ?failure ~reader (fun () -> Native.perform ~clear_error:R.Guest.clear_error
      (S.get_option model level opt datap lenp)))
let () =
  let words = [min_int; min_int+1; -65536; -1; 0; 1; 2; 10; 255; 256; 65535; 65536; max_int] in
  let ips = ["";"1";"127.0.0.1";"1.2.3.4.5";"0xff.0o10.+3.1_2";"1..2";
    ".1.2.3";"1.2.3.";"-1.256.2.3";"256.1.2.3";"a.1";"99999999999999999999999.1";
    " 1.2.3.4";"1\000.2.3.4"] in
  List.iter (fun domain -> List.iter (fun address -> List.iter (fun lenp ->
    List.iter (fun ip -> List.iter (fun port -> write domain address lenp ip port) words) ips
  ) [0; 128]) [0; 64; max_int]) [2; 10; -1];
  List.iter (fun failure -> List.iter (fun ip -> write ~failure 10 max_int 128 ip 12345) ips) (List.init 12 Fun.id);
  List.iter (fun address -> List.iter (fun family ->
    List.iter (fun bytes -> read address family bytes;
      List.iter (fun failure -> read ~failure address family bytes) (List.init 4 Fun.id))
    [String.make 20 '\000'; String.make 19 '\000'^"\001";
     String.make 14 '\000'^"\255\255\127\000\000\001";
     String.init 20 (fun i -> Char.chr ((i*23) land 255))]
  ) [0; 2; 10; 65538; 65546; -1]) [0; 64; max_int];
  List.iter (fun tag -> List.iter (fun level -> List.iter (fun opt -> List.iter (fun datap ->
    List.iter (fun lenp -> List.iter (fun length ->
      option tag max_int 2 111 level opt datap lenp length;
      List.iter (fun failure -> option ~failure tag min_int 1 14 level opt datap lenp length) [0;1;2]
    ) [-1;0;1;3;4;5;11;12;13;max_int]) [0;128]) [0;64])
    [0;3;4;7;8;17;30;38;39;max_int]) [0;1;2]) [0;1;2;3];
  let rng=Random.State.make [|0x534f434b;0x534f4d41|] in
  let word () = Random.State.bits rng lxor (Random.State.bits rng lsl 30) lxor (Random.State.int rng 8 lsl 60) in
  for _=1 to 10000 do
    let address=word () in
    read address (if Random.State.bool rng then 2 else 10) (String.init 20 (fun _ -> Char.chr (Random.State.int rng 256)));
    let ip=String.concat "." (List.init (Random.State.int rng 7) (fun _ -> string_of_int (Random.State.int rng 270 - 7))) in
    write (if Random.State.bool rng then 10 else 2) address (word ()) ip (Random.State.int rng 66000 - 100);
    let opts=[|3;4;7;8;17;30;38;39|] in
    option (Random.State.int rng 4) (word ()) (word ()) (word ()) 1 opts.(Random.State.int rng 8)
      (word ()) (word ()) (Random.State.int rng 24 - 3)
  done;
  Printf.printf "PASS: %d socket result/primitive traces and final memory states match original OCaml, including null pointers, malformed IPs, signed edges, option errors and injected faults.\n" !checks

type 'a performer =
  ?parse:(string -> int option) ->
  ?clear_error:(unit -> unit) ->
  'a S.socket_action -> 'a

let () =
  let body = Bytes.to_string (Bytes.of_string "borrowed\000\255") in
  let action = S.Socket_peek (2, 10, fun value ->
    assert (value == body);
    S.Socket_poke (5, value, S.Socket_done value)) in
  let peek _ _ = body in
  let poke _ value = assert (value == body) in
  let run = Native.create R.Guest.get_u32 peek R.Guest.memset R.Guest.set_u16 R.Guest.set_u32 poke in
  assert (run action == body);
  let thrown = Failure (Bytes.to_string (Bytes.of_string "socket sentinel")) in
  let check_partials (run : unit performer) =
    let stages = ref [] in
    let parse text = stages := "parse" :: !stages; assert (text == body); Some 4 in
    let clear () = stages := "clear" :: !stages; raise thrown in
    let with_parse = run ~parse in
    assert (!stages = []);
    let with_clear = with_parse ~clear_error:clear in
    assert (!stages = []);
    let action = S.Socket_parse (body, fun result ->
      assert (result = Some 4);
      S.Socket_clear_error (S.Socket_poke (5, body, S.Socket_done ()))) in
    begin match with_clear action with
    | () -> failwith "clear-error callback failed to throw"
    | exception got -> assert (got == thrown)
    end;
    assert (List.rev !stages = ["parse"; "clear"])
  in
  check_partials Frozen.perform;
  check_partials Native.perform;
  let check_parse_default (run : int option performer) =
    let action = S.Socket_parse ("0xff", fun result -> S.Socket_done result) in
    let with_clear = run ?parse:None ~clear_error:(fun () -> assert false) in
    assert (with_clear action = Some 255)
  in
  check_parse_default Frozen.perform;
  check_parse_default Native.perform;
  print_endline "PASS: typed socket primitive aliases, true optional partials and synchronous fault identity"

module Metric_memory = struct
  let visits = ref 0
  let tick () = incr visits
  let get_u32 _ = tick (); 7
  let peek _ _ = tick (); "body"
  let memset _ _ _ = tick ()
  let set_u16 _ _ = tick ()
  let set_u32 _ _ = tick ()
  let poke _ _ = tick ()
end

module Frozen_metric = Kernel_socket_adapter.Make(Metric_memory)

let measure (run : unit performer) action clear =
  Metric_memory.visits := 0;
  Gc.full_major ();
  let before = Gc.allocated_bytes () in
  for _ = 1 to 2 do run ~clear_error:clear action done;
  (int_of_float (Gc.allocated_bytes () -. before), !(Metric_memory.visits))

let () =
  let run = Native.create Metric_memory.get_u32 Metric_memory.peek Metric_memory.memset
    Metric_memory.set_u16 Metric_memory.set_u32 Metric_memory.poke in
  let clear () = Metric_memory.tick () in
  let action count =
    let rec plan n rest =
      if n = 0 then rest
      else plan (n - 1)
        (S.Socket_zero (1, 2, S.Socket_store16 (2, 3, S.Socket_store32 (3, 4,
           S.Socket_poke (4, "path", S.Socket_clear_error rest)))))
    in
    plan count (S.Socket_done ())
  in
  let compare count =
    let plan = action count in
    let old_bytes, old_calls = measure Frozen_metric.perform plan clear in
    let new_bytes, new_calls = measure run plan clear in
    Printf.printf "Socket allocation %d steps: frozen %dB/%d Source %dB/%d\n%!"
      count old_bytes old_calls new_bytes new_calls;
    assert (old_calls = new_calls);
    (old_bytes, new_bytes)
  in
  let old_short, new_short = compare 0 in
  let old_long, new_long = compare 100_000 in
  assert (old_long - old_short = new_long - new_short);
  let weak value =
    let ref_ = Weak.create 1 in Weak.set ref_ 0 (Some value); ref_
  in
  let phase (use : int option performer) =
    let seen = ref None in
    let[@inline never] start () =
      let payload = Bytes.to_string (Bytes.make 8192 'x') in
      let continuation_owner = Bytes.make 8192 'n' in
      let payload_ref = weak payload and owner_ref = weak continuation_owner in
      let parse received =
        assert (received == payload);
        Gc.full_major ();
        seen := Some (Weak.check payload_ref 0, Weak.check owner_ref 0);
        Some 4
      in
      let action = S.Socket_parse (payload, fun number ->
        assert (Bytes.length (Sys.opaque_identity continuation_owner) = 8192);
        S.Socket_done number) in
      use ~parse action
    in
    let result = start () in
    assert (result = Some 4);
    !seen
  in
  let baseline = phase Frozen_metric.perform in
  let current = phase Native.perform in
  assert (baseline = current && baseline = Some (true, true));
  print_endline "PASS: frozen socket physical leases and sustained tail dispatch allocation"

let () =
  let weak value =
    let lease = Weak.create 1 in
    Weak.set lease 0 (Some value);
    lease
  in
  let collect () = Gc.full_major (); Gc.full_major () in
  let partial_scope (perform : unit performer) =
    let[@inline never] prepare () =
      let parse_owner = Bytes.make 8192 'p' and clear_owner = Bytes.make 8192 'c' in
      let parse_lease = weak parse_owner and clear_lease = weak clear_owner in
      let parse text =
        assert (Bytes.length (Sys.opaque_identity parse_owner) = 8192);
        int_of_string_opt text in
      let clear_error () =
        assert (Bytes.length (Sys.opaque_identity clear_owner) = 8192) in
      let with_parse = perform ~parse in
      let ready = with_parse ~clear_error in
      (ref (Some ready), parse_lease, clear_lease)
    in
    let ready, parse_lease, clear_lease = prepare () in
    collect ();
    let observe () = Weak.check parse_lease 0, Weak.check clear_lease 0 in
    let waiting = observe () in
    let[@inline never] consume () =
      (Option.get !ready) (S.Socket_parse ("4", fun _ -> S.Socket_clear_error (S.Socket_done ())));
      ready := None
    in
    consume ();
    collect ();
    (waiting, observe ())
  in
  let frozen = partial_scope Frozen_metric.perform in
  let current = partial_scope Native.perform in
  assert (frozen = current && current = ((true, true), (false, false)));
  let consumed_payload (perform : unit performer) =
    let snapshot = ref None in
    let[@inline never] run () =
      let payload = Bytes.to_string (Bytes.make 8192 's') in
      let lease = weak payload in
      let clear_error () = collect (); snapshot := Some (Weak.check lease 0) in
      perform ~clear_error (S.Socket_poke (9, payload, S.Socket_clear_error (S.Socket_done ())))
    in
    run ();
    !snapshot
  in
  let assemble = Native.create Metric_memory.get_u32 Metric_memory.peek Metric_memory.memset
    Metric_memory.set_u16 Metric_memory.set_u32 Metric_memory.poke in
  assert (consumed_payload Frozen_metric.perform = consumed_payload assemble);
  print_endline "PASS: true socket partials retain and release the same provider owners and consumed poke payload"
