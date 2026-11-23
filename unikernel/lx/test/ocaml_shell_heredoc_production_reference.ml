(* Raw original encoder; no primitive facade. *)
let encode scan_dollar body =
    let n = String.length body in
    let b = Buffer.create n in
    let mark k p = Buffer.add_char b '\001'; Buffer.add_char b k; Buffer.add_string b p; Buffer.add_char b '\002' in
    let add s = Buffer.add_string b s in
    let rec go i =
      if i < n then
        if body.[i] = '\\' && i + 1 < n && (match body.[i + 1] with '$' | '`' | '\\' -> true | '\n' -> true | _ -> false) then ((if body.[i + 1] <> '\n' then Buffer.add_char b body.[i + 1]); go (i + 2))
        else if body.[i] = '$' then go (scan_dollar body i ~quoted:true ~mark ~add)
        else if body.[i] = '`' then (let j = match String.index_from_opt body (i + 1) '`' with Some j -> j | None -> n in mark 'c' (String.sub body (i + 1) (max 0 (j - i - 1))); go (j + 1))
        else (Buffer.add_char b body.[i]; go (i + 1))
    in
    go 0;
    Buffer.contents b
