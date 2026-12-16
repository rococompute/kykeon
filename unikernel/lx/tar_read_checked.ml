(* Resolve only on allocation failure. Disk extents are available directly
   from the mounted VFS, without another disk read or a per-file log. *)
let path_for offset bytes =
  let seen = Hashtbl.create 16 in
  let rec visit path (node : Vfs.node) = match node.kind with
    | Vfs.File { data = Vfs.Disk { off; size } }
      when offset >= off && bytes >= 0 && bytes <= size && offset - off <= size - bytes ->
        Some path
    | Vfs.Dir children when not (Hashtbl.mem seen node.ino) ->
        Hashtbl.add seen node.ino ();
        Hashtbl.to_seq children |> Seq.find_map (fun (name, child) -> visit (path ^ "/" ^ name) child)
    | _ -> None in
  visit "" Vfs.root

let load_with ops device =
  Blk_read_checked.register device path_for;
  Tar_load.load_with ops device
