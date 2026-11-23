(* Exact b10edaf public skipped/archive/walk policy; native VFS is shared. *)
open Lwt.Infix
exception Failed of string
let failf fmt=Printf.ksprintf(fun message->raise(Failed message))fmt
let skipped=[".git";".jj"]
type entry = { path : string; mode : int; data : string }

let untar s =
  let n = String.length s in
  let field off len = let f = String.sub s off len in match String.index_opt f '\000' with Some i -> String.sub f 0 i | None -> f in
  let octal off len = match int_of_string_opt ("0o" ^ String.trim (field off len)) with Some v -> v | None -> 0 in
  let pax data = (* "LEN key=value\n" records: the path *)
    let rec go i acc = if i >= String.length data then acc else
      match String.index_from_opt data i ' ' with
      | None -> acc
      | Some sp -> (match int_of_string_opt (String.sub data i (sp - i)) with
          | Some len when len > 0 && i + len <= String.length data ->
              let rec_ = String.sub data (sp + 1) (i + len - sp - 2) in
              let acc = if Cmd.starts_with "path=" rec_ then Some (String.sub rec_ 5 (String.length rec_ - 5)) else acc in
              go (i + len) acc
          | _ -> acc) in
    go 0 None in
  let rec go off long acc =
    if off + 512 > n || String.sub s off 512 = String.make 512 '\000' then List.rev acc
    else
      let size = octal (off + 124) 12 and typ = s.[off + 156] in
      if off + 512 + size > n then failf "the checkout tar is cut short";
      let data = String.sub s (off + 512) size in
      let next = off + 512 + ((size + 511) / 512 * 512) in
      let prefix = if String.sub s (off + 257) 5 = "ustar" then field (off + 345) 155 else "" in
      let name = match long with Some p -> p | None -> if prefix = "" then field off 100 else prefix ^ "/" ^ field off 100 in
      match typ with
      | 'x' -> go next (pax data) acc
      | 'L' -> go next (Some (field (off + 512) size)) acc
      | 'g' -> go next long acc
      | '0' | '\000' | '7' -> go next None ({ path = name; mode = octal (off + 100) 8; data } :: acc)
      | _ -> go next None acc (* directories (made as needed), and links: bids carry regular files only *)
  in
  go 0 None []

(* the paths under checkout/, checked: no absolute paths, no "..", no VCS state *)
let files_of tar =
  List.filter_map (fun e ->
      let p = if Cmd.starts_with "checkout/" e.path then String.sub e.path 9 (String.length e.path - 9) else e.path in
      let parts = String.split_on_char '/' p in
      if p = "" || p.[0] = '/' || List.mem ".." parts then failf "the checkout has an unsafe path: %s" e.path;
      if List.mem (List.hd parts) skipped then None else Some { e with path = p })
    (untar tar)

let rec walk dir rel acc =
  match Vfs.lookup ~follow:false ~cwd:"/" (if rel = "" then dir else dir ^ "/" ^ rel) with
  | Some ({ kind = Dir h; _ }) ->
      let names = List.sort compare (Hashtbl.fold (fun k _ l -> if rel = "" && List.mem k skipped then l else k :: l) h []) in
      Lwt_list.fold_left_s (fun acc nm -> walk dir (if rel = "" then nm else rel ^ "/" ^ nm) acc) acc names
  | Some ({ kind = File _; mode; _ } as node) -> Vfs.read_string node >|= fun data -> { path = rel; mode; data } :: acc
  | Some _ -> failf "%s/%s is not a regular file: bids carry regular files only" dir rel
  | None -> Lwt.return acc

