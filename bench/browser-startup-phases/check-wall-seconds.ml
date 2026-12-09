external direct : int64 -> float = "browser_wall_seconds"
let check ns =
  let day = 86_400_000_000_000L in
  let original = Ptime.v (Int64.to_int (Int64.div ns day),
                         Int64.mul (Int64.rem ns day) 1000L) |> Ptime.to_float_s in
  if Int64.bits_of_float original <> Int64.bits_of_float (direct ns) then
    failwith (Int64.to_string ns)
let () =
  List.iter check [0L;1L;999_999_999L;1_000_000_000L;86_399_999_999_999L;
                   86_400_000_000_000L;86_400_000_000_001L;Int64.max_int];
  let state = Random.State.make [|219;73|] in
  for _ = 1 to 1_000_000 do check (Random.State.int64 state Int64.max_int) done;
  print_endline "1000008 bitwise time conversions passed"
