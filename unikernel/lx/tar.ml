(* Populate the VFS from a ustar/pax tar image on the block device.  Regular
   file contents are not read: the VFS points at their byte range. *)

open Lwt.Infix

let octal s =
  let s = String.trim (String.map (fun c -> if c = '\000' then ' ' else c) s) in
  if s = "" then 0 else int_of_string ("0o" ^ s)

let cstr s = match String.index_opt s '\000' with Some i -> String.sub s 0 i | None -> s

(* pax records: "LEN key=value\n" *)
let pax s =
  let rec go i acc =
    if i >= String.length s then acc
    else
      match String.index_from_opt s i ' ' with
      | None -> acc
      | Some sp ->
          let len = int_of_string (String.sub s i (sp - i)) in
          let rec_ = String.sub s (sp + 1) (len - (sp - i) - 2) in
          let acc =
            match String.index_opt rec_ '=' with
            | Some e -> (String.sub rec_ 0 e, String.sub rec_ (e + 1) (String.length rec_ - e - 1)) :: acc
            | None -> acc
          in
          go (i + len) acc
  in
  go 0 []

let load (d : Blk.t) =
  let count = ref 0 in
  let rec go off pending =
    if off + 512 > d.size then Lwt.return_unit
    else
      Blk.read_string d off 512 >>= fun h ->
      if h = String.make 512 '\000' then Lwt.return_unit
      else
        let name = cstr (String.sub h 0 100) in
        let mode = octal (String.sub h 100 8) in
        let size = octal (String.sub h 124 12) in
        let mtime = float_of_int (octal (String.sub h 136 12)) in
        let typ = h.[156] in
        let link = cstr (String.sub h 157 100) in
        let prefix = if String.sub h 257 5 = "ustar" then cstr (String.sub h 345 155) else "" in
        let data = off + 512 in
        let next = data + ((size + 511) / 512 * 512) in
        match typ with
        | 'x' ->
            Blk.read_string d data size >>= fun s -> go next (pax s)
        | 'g' -> go next pending
        | 'L' ->
            Blk.read_string d data size >>= fun s -> go next [ ("path", cstr s) ]
        | 'K' ->
            Blk.read_string d data size >>= fun s -> go next (("linkpath", cstr s) :: pending)
        | _ ->
            let path =
              match List.assoc_opt "path" pending with
              | Some p -> p
              | None -> if prefix = "" then name else prefix ^ "/" ^ name
            in
            let link = Option.value ~default:link (List.assoc_opt "linkpath" pending) in
            let size = match List.assoc_opt "size" pending with Some s -> int_of_string s | None -> size in
            let next = if List.mem_assoc "size" pending then data + ((size + 511) / 512 * 512) else next in
            let path = Vfs.normalize ~cwd:"/" path in
            incr count;
            (try
               match typ with
               | '5' -> (Vfs.mkdir_p path).mode <- mode land 0o7777
               | '2' ->
                   let n = Vfs.mk (Symlink link) 0o777 in
                   n.mtime <- mtime;
                   Vfs.install path n
               | '1' -> (
                   match Vfs.lookup ~cwd:"/" link with
                   | Some n -> Vfs.install path n
                   | None -> ())
               | '0' | '\000' | '7' ->
                   let n = Vfs.mk (File { data = Disk { off = data; size } }) (mode land 0o7777) in
                   n.mtime <- mtime;
                   Vfs.install path n
               | _ -> ()
             with Vfs.Err _ -> ());
            go next []
  in
  go 0 [] >|= fun () -> !count
