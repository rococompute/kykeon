let space_key : Guest_layout.Layout.space Lwt.key = Lwt.new_key ()
let with_space sp f = Lwt.with_value space_key sp f
let current_space () = Lwt.get space_key
let fail = Guest_layout.Layout.Fault

type scope = {
  run : 'a. Guest_layout.Layout.space option -> (unit -> 'a) -> 'a;
}

let observe scope current =
  let page address = address + 42 in
  let open Guest_layout.Layout in
  let space = { lo = 1; hi = 8; delta = 8192; page; cow_lo = 4; cow_hi = 7 } in
  let input = Some space in
  assert (current () == None);
  let pending, resolve = Lwt.task () in
  let inside, borrowed_option, thrown, settled = scope.run input (fun () ->
      let active () = match current () with Some stored -> stored == space | None -> false in
      let inside = active () in
      let borrowed_option = current () == input in
      let thrown = try scope.run None (fun () -> assert (current () == None); raise fail)
                   with exn when exn == fail -> active () in
      let settled = Lwt.map (fun () ->
        match current () with
        | Some current -> current == space && current.page == page && page current.hi = 50
        | None -> false) pending in
      inside, borrowed_option, thrown, settled) in
  assert (current () == None);
  Lwt.wakeup resolve ();
  inside, borrowed_option, thrown, Lwt_main.run settled

let () =
  let generated value body = Guest_layout.with_space Guest_layout.space_key value body in
  let current () = Guest_layout.current_space Guest_layout.space_key () in
  let original = observe { run = with_space } current_space in
  let actual = observe { run = generated } current in
  let inside, _, thrown, settled = original in
  assert (inside && thrown && settled && actual = original);
  assert (Guest_layout.high_base = 0x2_0000_0000 && Guest_layout.high_top = 0x100_0000_0000);
  print_endline "PASS: guest layout borrows the address-space and pager identities and preserves synchronous fault and resumed Lwt scopes."
