let report_vfs_payload () =
  let visited = Hashtbl.create 2048 and pages = Hashtbl.create 4096 in
  let names = Hashtbl.create 128 in
  let rec walk name node =
    if not (Hashtbl.mem visited node.Vfs.ino) then begin
      Hashtbl.add visited node.Vfs.ino ();
      match node.Vfs.kind with
      | Vfs.Dir children -> Hashtbl.iter walk children
      | Vfs.File { data = Vfs.Mem data } ->
        let count,logical,allocated,zeros = Option.value ~default:(0,0,0,0) (Hashtbl.find_opt names name) in
        let zero_bytes = ref 0 in
        for i = 0 to (data.size + 4095) / 4096 - 1 do
          let pos = i * 4096 in
          let len = min 4096 (data.size - pos) in
          let page = Bytes.sub_string data.b pos len in
          if String.for_all (fun c -> c = Char.chr 0) page then zero_bytes := !zero_bytes + len;
          Hashtbl.replace pages page ()
        done;
        Hashtbl.replace names name (count+1,logical+data.size,allocated+Bytes.length data.b,zeros + !zero_bytes)
      | _ -> ()
    end in
  walk "/" Vfs.root;
  Hashtbl.iter (fun name (count,logical,allocated,zeros) ->
    Printf.printf "VFSPAYLOAD %d %d %d %d %S\n" count logical allocated zeros name) names;
  Printf.printf "VFSTOTAL %d %d %d\n%!" (Hashtbl.length visited) (Hashtbl.length pages)
    (Hashtbl.fold (fun page _ total -> total + String.length page) pages 0)
