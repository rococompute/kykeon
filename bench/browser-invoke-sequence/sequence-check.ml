let () =
  let calls = ref [] in
  let f x = calls := "f" :: !calls; not x in
  let g x = calls := "g" :: !calls; not x in
  let pending = Prog.sequence f g true in
  assert (!calls = []);
  assert (pending () = (false,true));
  assert (pending () = (false,true));
  assert (List.rev !calls = ["f";"g";"f";"g"]);
  let token = Failure "before" in
  let boom _ = raise token in
  let expect thunk = try ignore (thunk ()); assert false with e -> assert (e == token) in
  expect (Prog.sequence boom (fun _ -> assert false) true);
  expect (Prog.sequence f boom true)
