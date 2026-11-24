module Frozen = Ocaml_cmd_root_reference

module type Root = sig
  type ctx = {
    cwd : string;
    env : (string * string) list;
    out : string -> unit Lwt.t;
    err : string -> unit Lwt.t;
    stdin : unit -> string Lwt.t;
    piped : bool;
    run : string list -> stdin:(unit -> string Lwt.t) -> out:(string -> unit Lwt.t) -> int Lwt.t;
  }
  type arg = Cmd_getopt.arg = No | Req | Opt
  val getenv : ctx -> string -> string option
  val abs : ctx -> string -> string
  val read_path : ctx -> string -> (string, string) result Lwt.t
  val write_path : ?append:bool -> ctx -> string -> string -> (unit, string) result Lwt.t
  val int_value : ('a * string option) list -> 'a -> default:int -> int
  val usage : ctx -> string -> string -> 'a -> 'a Lwt.t
end

let weak value =
  let lease = Weak.create 1 in
  Weak.set lease 0 (Some value);
  fun () -> Weak.check lease 0

let collect () = Gc.full_major (); Gc.full_major ()

let observations (module X : Root) =
  let cwd = Bytes.to_string (Bytes.of_string "/") in
  let env_value = Bytes.to_string (Bytes.of_string "borrowed environment") in
  let output _ = Lwt.return_unit in
  let text = Bytes.to_string (Bytes.of_string "borrowed input\000\255") in
  let key = Lwt.new_key () in
  let log = ref [] in
  let stdin_count = ref 0 in
  let stdin () = incr stdin_count; log := ("stdin", Lwt.get key) :: !log; Lwt.return text in
  let erred, wake_error = Lwt.task () in
  let err message = log := (message, Lwt.get key) :: !log; erred in
  let ctx : X.ctx =
    { cwd; env = ["KEY", env_value]; out = output; err; stdin; piped = true;
      run = (fun args ~stdin:borrowed ~out ->
        assert (args = ["nested"] && borrowed == stdin && out == output);
        Lwt.return 19) }
  in
  assert (Lwt_main.run (ctx.run ["nested"] ~stdin ~out:output) = 19);
  assert (Option.get (X.getenv ctx "KEY") == env_value && X.getenv ctx "other" = None);
  let read = X.read_path ctx in
  assert (!stdin_count = 0);
  let text_result = Lwt.with_value key (Some 2) (fun () -> read "-") in
  (match Lwt_main.run text_result with Ok received -> assert (received == text) | Error _ -> assert false);
  let status = Bytes.make 120 's' in
  let usage = X.usage ctx "sample" in
  assert (!log = ["stdin", Some 2]);
  let status_result = Lwt.with_value key (Some 3) (fun () -> usage "bad" status) in
  assert (Lwt.is_sleeping status_result);
  Lwt.with_value key (Some 50) (fun () -> Lwt.wakeup wake_error ());
  assert (Lwt_main.run status_result == status);
  let reason = Failure (Bytes.to_string (Bytes.of_string "usage callback")) in
  let broken = { ctx with X.err = (fun _ -> raise reason) } in
  let deferred = X.usage broken "sample" "bad" in
  (match deferred 9 with
  | _ -> failwith "usage callback exception must be synchronous"
  | exception caught -> assert (caught == reason));
  let operand = Bytes.of_string "miss" and requested = Bytes.of_string "here" in
  let complete = X.int_value [operand, Some "271"] requested in
  Bytes.blit_string "here" 0 operand 0 4;
  assert (complete ~default:33 = 271);
  assert (X.int_value [("bad", Some "invalid")] "bad" ~default:max_int = max_int);
  let path = "/.cmd-root-test" in
  Vfs.install path (Vfs.new_file "start");
  let append = X.write_path ~append:true ctx path in
  assert (Lwt_main.run (X.read_path ctx path) = Ok "start");
  assert (Lwt_main.run (append " end") = Ok ());
  let appended = Lwt_main.run (X.read_path ctx path) in
  assert (Lwt_main.run (X.write_path ctx path "replacement") = Ok ());
  let replaced = Lwt_main.run (X.read_path ctx path) in
  (!log, !stdin_count, X.abs ctx "a/../b", appended, replaced)

let read_scope (module X : Root) stop =
  let pending, wake = Lwt.task () in
  let[@inline never] launch () =
    let source = Bytes.make 8192 's' and unused = Bytes.make 8192 'u' in
    let stdin () = ignore (Sys.opaque_identity source); pending in
    let out _ = ignore (Sys.opaque_identity unused); Lwt.return_unit in
    let ctx : X.ctx =
      { cwd = "/"; env = []; out; err = out; stdin; piped = true;
        run = (fun _ ~stdin:_ ~out:_ -> assert false) } in
    let leases = [weak ctx; weak stdin; weak out; weak source; weak unused] in
    let result = X.read_path ctx "-" in
    result, leases
  in
  let result, leases = launch () in
  let sample () = collect (); List.map (fun alive -> alive ()) leases in
  assert (Lwt.is_sleeping result);
  let before = sample () in
  let fault = Failure "stdin rejected" in
  (match stop with
  | 0 -> Lwt.wakeup wake "released"
  | 1 -> Lwt.wakeup_exn wake fault
  | _ -> Lwt.cancel result);
  let outcome = match Lwt.state result with
    | Lwt.Return (Ok text) -> `Value text
    | Lwt.Fail error when error == fault -> `Rejection
    | Lwt.Fail Lwt.Canceled -> `Cancel
    | _ -> failwith "unexpected Cmd root stdin outcome" in
  (before, sample (), outcome)

let read_allocation (module X : Root) payload =
  let source = Lwt.return payload in
  let output _ = Lwt.return_unit in
  let ctx : X.ctx =
    { cwd = "/"; env = []; out = output; err = output; stdin = (fun () -> source);
      piped = true; run = (fun _ ~stdin:_ ~out:_ -> assert false) } in
  Gc.full_major ();
  let before = Gc.allocated_bytes () in
  let result = X.read_path ctx "-" in
  let allocated = Gc.allocated_bytes () -. before in
  (match Lwt.state result with
  | Lwt.Return (Ok value) -> assert (value == payload)
  | _ -> failwith "stdin result and borrowed payload must be immediately available");
  allocated

let () =
  let actual = (module Cmd : Root) and frozen = (module Frozen : Root) in
  assert (Cmd.no_input == Frozen.no_input && Cmd.getopt == Frozen.getopt);
  assert (Cmd.has == Frozen.has && Cmd.value == Frozen.value && Cmd.values == Frozen.values);
  assert (Cmd.sorted_entries == Frozen.sorted_entries && Cmd.is_binary == Frozen.is_binary);
  assert (Cmd.builtin_image == Frozen.builtin_image);
  assert (observations frozen = observations actual);
  for stop = 0 to 2 do assert (read_scope frozen stop = read_scope actual stop) done;
  let small = Bytes.unsafe_to_string (Bytes.make 32 'S') in
  let large = Bytes.unsafe_to_string (Bytes.make (16 * 1024 * 1024) 'L') in
  let old_small = read_allocation frozen small and new_small = read_allocation actual small in
  let old_large = read_allocation frozen large and new_large = read_allocation actual large in
  Printf.printf "Cmd root stdin 16 MiB: frozen %.0f B, checked %.0f B\n%!" old_large new_large;
  assert (old_large = old_small && new_large = new_small && new_large <= old_large +. 256.);
  print_endline "PASS: Cmd root record/labels, borrowed helpers, required defaults, path stages and Lwt Weak scopes"
