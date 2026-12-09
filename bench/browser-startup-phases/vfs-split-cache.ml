(* The VFS consumes immutable path components. Cache only the lexical split. *)
let split_path =
  let entries = Array.make 256 None in
  fun separator path ->
    if separator <> '/' || String.length path > 256 then
      String.split_on_char separator path
    else
      let slot = Hashtbl.hash path land 255 in
      match entries.(slot) with
      | Some (key, components) when String.equal key path -> components
      | _ ->
        let components = String.split_on_char separator path in
        entries.(slot) <- Some (path, components);
        components
