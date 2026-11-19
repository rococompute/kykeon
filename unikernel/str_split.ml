(* split on ";;" *)
let split s =
  let n = String.length s in
  let rec go i start acc =
    if i + 1 >= n then List.rev (String.sub s start (n - start) :: acc)
    else if s.[i] = ';' && s.[i + 1] = ';' then go (i + 2) (i + 2) (String.sub s start (i - start) :: acc)
    else go (i + 1) start acc
  in
  if n = 0 then [] else go 0 0 []
