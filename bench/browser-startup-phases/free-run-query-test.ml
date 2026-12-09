module P = Allocator_policy
let reference address size ranges =
  List.exists (fun (start, length) -> start <= address && address + size <= start + length)
    (P.runs ranges)
let () =
  let rng = Random.State.make [|739218|] in
  let draw () = match Random.State.int rng 7 with
    | 0 -> min_int | 1 -> max_int | 2 -> 0 | 3 -> -4096
    | _ -> 4096 * (Random.State.int rng 64 - 32) in
  for trial = 0 to 99999 do
    let next = ref (draw ()) in
    let ranges = List.init (Random.State.int rng 24) (fun _ ->
      let start = if Random.State.bool rng then !next else draw () in
      let len = draw () in next := start + len;
      P.{start; len; dirty=Random.State.bool rng}) in
    let address = if trial mod 3 = 0 then !next else draw () and size = draw () in
    assert (P.is_free address size ranges = reference address size ranges)
  done;
  print_endline "100000 free-range comparisons passed"
