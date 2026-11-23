(* Frozen Builtin_ls body from 89b8c0c. Raw copy is independent of the
   adapter facade, so Weak lifetime probes see original capability scopes. *)
open Lwt.Infix
open Vfs
module State=Shell.State
let opt_flags=Shell.opt_flags
let has=Shell.has
let perm_bits=Shell.perm_bits
let raw (io:Shell.io) (out:Shell.out) args=
          let fl, paths = opt_flags args in
          let all = has fl 'a' and almost = has fl 'A' and long = has fl 'l' || has fl 'n' || has fl 'g' || has fl 'o' in
          let classify = has fl 'F' and slash = has fl 'p' and dir_itself = has fl 'd' and recursive = has fl 'R' in
          let human = has fl 'h' in
          let size_str n = if not human then string_of_int n else if n < 1024 then string_of_int n else if n < 1048576 then Printf.sprintf "%.1fK" (float_of_int n /. 1024.) else Printf.sprintf "%.1fM" (float_of_int n /. 1048576.) in
          let suffix (v : Vfs.node) = match v.kind with Dir _ when classify || slash -> "/" | Symlink _ when classify -> "@" | (File _ | Builtin _) when classify && v.mode land 0o111 <> 0 -> "*" | _ -> "" in
          let line (k, (v : Vfs.node)) =
            if long then
              let t = match v.kind with Dir _ -> 'd' | Symlink _ -> 'l' | Chr _ -> 'c' | _ -> '-' in
              Printf.sprintf "%c%s %d agent agent %5s %s %s%s%s\n" t (perm_bits v) v.nlink (size_str (Vfs.size v)) (Findx.ls_time v.mtime) k (suffix v) (match v.kind with Symlink s -> " -> " ^ s | _ -> "")
            else k ^ suffix v ^ "\n"
          in
          let order entries =
            let entries = if has fl 't' then List.stable_sort (fun (_, (a : Vfs.node)) (_, (b : Vfs.node)) -> compare b.mtime a.mtime) entries
              else if has fl 'S' then List.stable_sort (fun (_, a) (_, b) -> compare (Vfs.size b) (Vfs.size a)) entries else entries in
            if has fl 'r' then List.rev entries else entries
          in
          let listing display (n : Vfs.node) =
            let entries = List.filter (fun (k, _) -> all || almost || k.[0] <> '.') (Cmd.sorted_entries n) in
            let entries = if all then ("." , n) :: (".." , n) :: entries else entries in
            let entries = order entries in
            let total = if long then Printf.sprintf "total %d\n" (List.fold_left (fun a (_, v) -> a + ((Vfs.size v + 1023) / 1024)) 0 entries) else "" in
            (total ^ String.concat "" (List.map line entries), List.filter_map (fun (k, (v : Vfs.node)) -> match v.kind with Dir _ when k <> "." && k <> ".." -> Some (Cmd.join display k, v) | _ -> None) entries)
          in
          let paths = if paths = [] then [ "." ] else paths in
          let resolved = List.map (fun p -> (p, match Vfs.resolve ~cwd:io.state.State.state_cwd p with n, _ -> Some n | exception Vfs.Err _ -> None)) paths in
          let missing = List.filter (fun (_, n) -> n = None) resolved in
          let files = List.filter_map (fun (p, n) -> match n with Some ({ kind = Dir _; _ }) when not dir_itself -> None | Some n -> Some (p, n) | None -> None) resolved in
          let dirs = List.filter_map (fun (p, n) -> match n with Some ({ kind = Dir _; _ } as d) when not dir_itself -> Some (p, d) | _ -> None) resolved in
          Lwt_list.iter_s (fun (p, _) -> out.e ("ls: cannot access '" ^ p ^ "': No such file or directory\n")) missing >>= fun () ->
          out.o (String.concat "" (List.map line (order files))) >>= fun () ->
          let headers = List.length paths > 1 || recursive in
          let first = ref (files = []) in
          let rec show (display, n) =
            let text, subdirs = listing display n in
            let hdr = if headers then (if !first then "" else "\n") ^ display ^ ":\n" else "" in
            first := false;
            out.o (hdr ^ text) >>= fun () -> if recursive then Lwt_list.iter_s show subdirs else Lwt.return_unit
          in
          Lwt_list.iter_s show dirs >|= fun () -> if missing = [] then 0 else 2

module A=Shell_ls_adapter
module P=Shell_ls
let run (runtime:(Vfs.node,float, bool ref)A.runtime) ~resolve ~is_vfs_error args=
          let fl, paths = opt_flags args in
          let all = has fl 'a' and almost = has fl 'A' and long = has fl 'l' || has fl 'n' || has fl 'g' || has fl 'o' in
          let classify = has fl 'F' and slash = has fl 'p' and dir_itself = has fl 'd' and recursive = has fl 'R' in
          let human = has fl 'h' in
          let size_str n = if not human then string_of_int n else if n < 1024 then string_of_int n else if n < 1048576 then Printf.sprintf "%.1fK" (float_of_int n /. 1024.) else Printf.sprintf "%.1fM" (float_of_int n /. 1048576.) in
          let suffix (v : Vfs.node) = match v.kind with Dir _ when classify || slash -> "/" | Symlink _ when classify -> "@" | (File _ | Builtin _) when classify && v.mode land 0o111 <> 0 -> "*" | _ -> "" in
          let line (k, (v : Vfs.node)) =
            if long then
              let t = match v.kind with Dir _ -> 'd' | Symlink _ -> 'l' | Chr _ -> 'c' | _ -> '-' in
              Printf.sprintf "%c%s %d agent agent %5s %s %s%s%s\n" t (runtime.A.native.P.permissions v) v.nlink (size_str (runtime.A.native.P.size v)) (runtime.A.native.P.time v.mtime) k (suffix v) (match v.kind with Symlink s -> " -> " ^ s | _ -> "")
            else k ^ suffix v ^ "\n"
          in
          let order entries =
            let entries = if has fl 't' then runtime.A.native.P.stable_sort (fun (_, (a : Vfs.node)) (_, (b : Vfs.node)) -> compare b.mtime a.mtime) entries
              else if has fl 'S' then runtime.A.native.P.stable_sort (fun (_, a) (_, b) -> compare (runtime.A.native.P.size b) (runtime.A.native.P.size a)) entries else entries in
            if has fl 'r' then List.rev entries else entries
          in
          let listing display (n : Vfs.node) =
            let entries = List.filter (fun (k, _) -> all || almost || k.[0] <> '.') (runtime.A.native.P.entries n) in
            let entries = if all then ("." , n) :: (".." , n) :: entries else entries in
            let entries = order entries in
            let total = if long then Printf.sprintf "total %d\n" (List.fold_left (fun a (_, v) -> a + ((runtime.A.native.P.size v + 1023) / 1024)) 0 entries) else "" in
            (total ^ String.concat "" (List.map line entries), List.filter_map (fun (k, (v : Vfs.node)) -> match v.kind with Dir _ when k <> "." && k <> ".." -> Some (runtime.A.native.P.join display k, v) | _ -> None) entries)
          in
          let paths = if paths = [] then [ "." ] else paths in
          let resolved = List.map (fun p -> (p, match resolve p with n -> Some n | exception error when is_vfs_error error -> None)) paths in
          let missing = List.filter (fun (_, n) -> n = None) resolved in
          let files = List.filter_map (fun (p, n) -> match n with Some ({ kind = Dir _; _ }) when not dir_itself -> None | Some n -> Some (p, n) | None -> None) resolved in
          let dirs = List.filter_map (fun (p, n) -> match n with Some ({ kind = Dir _; _ } as d) when not dir_itself -> Some (p, d) | _ -> None) resolved in
          Lwt_list.iter_s (fun (p, _) -> runtime.A.stderr ("ls: cannot access '" ^ p ^ "': No such file or directory\n")) missing >>= fun () ->
          runtime.A.stdout (String.concat "" (List.map line (order files))) >>= fun () ->
          let headers = List.length paths > 1 || recursive in
          let first = runtime.A.make_first (files = []) in
          let rec show (display, n) =
            let text, subdirs = listing display n in
            let hdr = if headers then (if runtime.A.get_first first then "" else "\n") ^ display ^ ":\n" else "" in
            runtime.A.put_first first false;
            runtime.A.stdout (hdr ^ text) >>= fun () -> if recursive then Lwt_list.iter_s show subdirs else Lwt.return_unit
          in
          Lwt_list.iter_s show dirs >|= fun () -> if missing = [] then 0 else 2
