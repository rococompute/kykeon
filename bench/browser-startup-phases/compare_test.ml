external fast : 'a -> 'a -> int = "__wrap_caml_compare"
let cases = ref 0
let result fn a b = try Ok (fn a b) with Invalid_argument s -> Error s
let pair a b = incr cases; assert (result fast a b = result Stdlib.compare a b)
let check values = List.iter (fun a -> List.iter (pair a) values) values
let () =
  check [min_int; min_int+1; -100; -1; 0; 1; 100; max_int-1; max_int];
  check [None; Some (-5); Some 7];
  check [nan; infinity; neg_infinity; 0.; -0.; 3.5];
  check [""; "alpha"; "beta"; "a\x00b"; "a\x00c"; "\xff"; String.make 5 'x'; String.make 5 'x'];
  check [[|1;2|]; [|1;2|]; [|3|]; [||]]; check [(fun x -> x+1); (fun x -> x-1)];
  let state=Random.State.make [|1537|] in
  for _ = 1 to 10000 do
    let a=Random.State.full_int state max_int and b=Random.State.full_int state max_int in
    pair a (-b); pair (-a) b; pair a a;
    let str () = Bytes.init (Random.State.int state 96) (fun _ -> Char.chr (Random.State.int state 256)) |> Bytes.to_string in
    let x=str () and y=str () in pair x y; pair x x; pair (x ^ "\x00") (x ^ "\xff")
  done;
  Printf.printf "%d results matched\n" !cases
