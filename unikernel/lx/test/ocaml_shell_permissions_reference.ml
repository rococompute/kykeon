(* Exact native formatter from 0337857. *)
let perm_bits (n : Vfs.node) =
  let m = n.mode in
  let b i c = if m land (1 lsl i) <> 0 then c else '-' in
  Printf.sprintf "%c%c%c%c%c%c%c%c%c" (b 8 'r') (b 7 'w') (b 6 'x') (b 5 'r') (b 4 'w') (b 3 'x') (b 2 'r') (b 1 'w') (b 0 'x')
