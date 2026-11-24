module Frozen = Ocaml_tty_root_reference

module Public : module type of Frozen = Tty
module Reference : module type of Tty = Frozen

let buffer text =
  let value = Buffer.create (String.length text) in
  Buffer.add_string value text;
  value

let () =
  assert (Tty.blank == Frozen.blank);
  assert (Tty.create == Frozen.create);
  assert (Tty.default_termios == Frozen.default_termios && Tty.flag == Frozen.flag);
  assert (Tty.icanon == Frozen.icanon && Tty.echo == Frozen.echo &&
    Tty.icrnl == Frozen.icrnl && Tty.onlcr == Frozen.onlcr);
  assert (Tty.screen_text == Frozen.screen_text && Tty.screen_contains == Frozen.screen_contains);
  assert (Tty.readable == Frozen.readable);
  assert (Tty.scroll_up == Frozen.scroll_up && Tty.scroll_down == Frozen.scroll_down);
  assert (Tty.clamp == Frozen.clamp && Tty.linefeed == Frozen.linefeed);
  assert (Tty.put_glyph == Frozen.put_glyph && Tty.erase_line == Frozen.erase_line);
  assert (Tty.feed_byte == Frozen.feed_byte && Tty.write == Frozen.write);
  assert (Tty.type_ == Frozen.type_ && Tty.read == Frozen.read && Tty.reply == Frozen.reply);
  assert (Tty.params == Frozen.params);
  let terminal = Tty.create ~rows:3 ~cols:5 () in
  let frozen : Frozen.t = terminal in
  assert (terminal == frozen && terminal.scr == frozen.scr);
  let payload = Buffer.create 11 in
  let parser = Tty.Osc (payload, true) in
  terminal.ps <- parser;
  assert (terminal.ps == frozen.ps);
  begin match frozen.ps with
  | Frozen.Osc (value, true) -> assert (value == payload)
  | _ -> failwith "public parser constructor changed"
  end;
  let polymorphic : string Tty.parser_state = Tty.Csi "borrowed" in
  let alias : string Frozen.parser_state = polymorphic in
  assert (polymorphic == alias);
  print_endline "PASS: complete Tty root types, labels and public aliases match the frozen root"

let resize_case resize rows cols =
  let terminal = Tty.create ~rows:3 ~cols:5 () in
  let screen = terminal.Tty.scr in
  let text = Bytes.to_string (Bytes.of_string "payload") in
  screen.grid.(0).(0) <- text;
  let notices = ref 0 in
  terminal.on_change <- (fun () -> incr notices);
  let partial = resize terminal rows in
  assert (terminal.ws_rows = 3 && terminal.ws_cols = 5 &&
    screen.rows = 3 && screen.cols = 5 && !notices = 0);
  let outcome =
    try partial cols; Ok () with Invalid_argument message -> Error message
  in
  assert (terminal.scr == screen);
  (outcome, terminal.ws_rows, terminal.ws_cols, screen.rows, screen.cols,
   screen.cr, screen.cc, screen.saved, screen.top, screen.bot,
   Array.map (fun row -> Array.map (fun cell -> cell, cell == text) row) screen.grid,
   !notices)

let () =
  List.iter (fun (rows,cols) ->
    assert (resize_case Frozen.resize rows cols = resize_case Tty.resize rows cols))
    [1,1; 4,7; 2,4; 3,5; 0,0; -1,2; 2,-1]

let query_case invoke contents fail =
  let terminal = Tty.create ~rows:3 ~cols:5 () in
  let reason = Failure (Bytes.to_string (Bytes.of_string "terminal callback")) in
  let key = Lwt.new_key () in
  let observations = ref [] in
  let input = terminal.Tty.input in
  terminal.on_change <- (fun () ->
    observations := (Lwt.get key, Buffer.contents input, terminal.in_gen) :: !observations;
    if fail then raise reason);
  let source = buffer contents in
  let partial = invoke terminal in
  assert (!observations = [] && Buffer.length input = 0);
  let thrown =
    try Lwt.with_value key (Some 47) (fun () -> partial source); false
    with error -> if error == reason then true else raise error
  in
  assert (thrown = fail && terminal.input == input);
  assert (Buffer.contents source = contents && List.length !observations = 1);
  (thrown, Buffer.contents input, List.rev !observations)

let weak value =
  let lease = Weak.create 1 in
  Weak.set lease 0 (Some value);
  fun () -> Weak.check lease 0

let query_scope invoke contents =
  let samples = ref [] and leases = ref [] in
  let collect () = Gc.full_major (); Gc.full_major () in
  let[@inline never] launch () =
    let terminal = Tty.create ~rows:3 ~cols:5 () in
    let contents = buffer contents in
    let marker = Bytes.make 8192 'p' in
    let observe = [weak terminal; weak terminal.scr; weak terminal.input; weak contents; weak marker] in
    leases := observe;
    terminal.on_change <- (fun () ->
      assert (Bytes.length (Sys.opaque_identity marker) = 8192);
      collect ();
      samples := List.map (fun live -> live ()) observe :: !samples);
    invoke terminal contents
  in
  launch ();
  collect ();
  (!samples, List.map (fun live -> live ()) !leases)

let () =
  let csi_frozen terminal contents = Frozen.csi terminal contents 'n' in
  let csi_public terminal contents = Tty.csi terminal contents 'n' in
  List.iter (fun (input, frozen, current) ->
    List.iter (fun fail ->
      assert (query_case frozen input fail = query_case current input fail))
      [false; true];
    let before = query_scope frozen input and after = query_scope current input in
    assert (before = after);
    let during, released = after in
    assert (List.length during = 1 && List.for_all not released))
    ["6", csi_frozen, csi_public; "10;?", Frozen.osc, Tty.osc];
  print_endline "PASS: public resize, CSI and OSC match phases, raw callbacks, faults and terminal leases"
