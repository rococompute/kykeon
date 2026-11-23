(* Frozen raw output-record capture controls; no effects-facade record.
   Bodies copied unchanged from the listed pre-port revisions. Existing public
   Shell helpers supply already-checked unrelated filesystem/string behavior. *)
open Lwt.Infix
open Shell

(* a2998e5^ body SHA256 a904982fa0fc80b9c6c335b974b5cf13e212c08be0919e5f744a9dd5f9a100e5 *)
let transfer (io:Shell.io) name args (out:Shell.out) =
 let fail ?(rc=1) message=out.e message >|=fun()->rc in
 (
          let rec strip acc target = function
            | ("-t" | "--target-directory") :: d :: r -> strip acc (Some d) r
            | a :: r when starts_with "--target-directory=" a -> strip acc (Some (drop 19 a)) r
            | a :: r when starts_with "--" a -> strip acc target r
            | a :: r -> strip (a :: acc) target r
            | [] -> (List.rev acc, target)
          in
          let args, target = strip [] None args in
          let fl, rest = opt_flags args in
          let recursive = has fl 'r' || has fl 'R' || has fl 'a' in
          let no_clobber = has fl 'n' in
          let srcs, dst = match (target, List.rev rest) with Some t, _ -> (rest, Some t) | None, d :: s when s <> [] -> (List.rev s, Some d) | _ -> (rest, None) in
          match dst with
          | None -> fail (name ^ ": missing " ^ (if rest = [] then "file operand" else "destination file operand after '" ^ List.hd rest ^ "'") ^ "\n")
          | Some dst ->
              let dst_is_dir = (match Vfs.lookup ~cwd:io.state.State.state_cwd dst with Some { kind = Dir _; _ } -> true | _ -> false) && not (has fl 'T') in
              if List.length srcs > 1 && not dst_is_dir then fail (name ^ ": target '" ^ dst ^ "' is not a directory\n")
              else
                Lwt_list.fold_left_s
                  (fun rc src ->
                    let target = if dst_is_dir then Cmd.join dst (Filename.basename (if Cmd.ends_with "/" src && String.length src > 1 then String.sub src 0 (String.length src - 1) else src)) else dst in
                    match Vfs.resolve ~follow:(name = "cp") ~cwd:io.state.State.state_cwd src with
                    | exception Vfs.Err _ -> out.e (Printf.sprintf "%s: cannot stat '%s': No such file or directory\n" name src) >|= fun () -> 1
                    | node, src_abs ->
                        if no_clobber && Vfs.lookup ~cwd:io.state.State.state_cwd target <> None then Lwt.return rc
                        else (
                          match Vfs.parent ~cwd:io.state.State.state_cwd target with
                          | exception Vfs.Err _ -> out.e (Printf.sprintf "%s: cannot create '%s': No such file or directory\n" name target) >|= fun () -> 1
                          | tdir, tname -> (
                              let target_abs = abs io target in
                              match node.kind with
                              | Dir _ when name = "cp" && not recursive -> out.e (Printf.sprintf "cp: -r not specified; omitting directory '%s'\n" src) >|= fun () -> 1
                              | Dir _ when starts_with (src_abs ^ "/") (target_abs ^ "/") -> out.e (Printf.sprintf "%s: cannot %s a directory, '%s', into itself, '%s'\n" name (if name = "cp" then "copy" else "move") src target) >|= fun () -> 1
                              | _ ->
                                  (match (Hashtbl.find_opt (Vfs.entries tdir) tname, node.kind) with
                                  | Some { kind = Dir _; _ }, File _ -> Error "cannot overwrite directory"
                                  | _ -> Ok ())
                                  |> function
                                  | Error m -> out.e (Printf.sprintf "%s: %s '%s' with non-directory\n" name m target) >|= fun () -> 1
                                  | Ok () ->
                                      if name = "mv" then (
                                        (match Vfs.parent ~cwd:io.state.State.state_cwd src with d, nm -> Hashtbl.remove (Vfs.entries d) nm | exception Vfs.Err _ -> ());
                                        Vfs.add tdir tname node)
                                      else (
                                        let c = copy_node node in
                                        if not (has fl 'p' || has fl 'a') then c.mtime <- !Vfs.now ();
                                        Vfs.add tdir tname c);
                                      Lwt.return rc)))
                  0 srcs)

(* a287b58^ body SHA256 ac5f84a74a7242f6e8ad89cb80a13699f9df8cfa79ae72b6dbdeb38449e9a41c *)
let paths (io:Shell.io) name args (out:Shell.out) =
 let fail ?(rc=1) message=out.e message >|=fun()->rc in
 
          let fl, files = opt_flags (List.filter (fun a -> not (starts_with "--relative-to=" a || starts_with "--relative-base=" a)) args) in
          let rel = List.find_map (fun a -> if starts_with "--relative-to=" a then Some (drop 14 a) else None) args in
          let mode =
            if has fl 'm' then `Missing_any
            else if has fl 'e' then `Exist
            else if has fl 'f' || name = "realpath" then `Last
            else `Link
          in
          let quiet = has fl 'q' in
          Lwt_list.fold_left_s
            (fun rc f ->
              let res =
                match mode with
                | `Link -> (match Vfs.lookup ~follow:false ~cwd:io.state.State.state_cwd f with Some { kind = Symlink t; _ } -> Some t | _ -> None)
                | `Exist -> canonical io ~missing:0 f
                | `Last -> if has fl 's' then Some (Vfs.normalize ~cwd:io.state.State.state_cwd f) else canonical io ~missing:1 f
                | `Missing_any -> canonical io ~missing:max_int f
              in
              match res with
              | Some p -> let p = match rel with Some base -> relative_to ~base:(Option.value (canonical io ~missing:max_int base) ~default:base) p | None -> p in out.o (p ^ "\n") >|= fun () -> rc
              | None -> (if mode = `Link || quiet then Lwt.return_unit else out.e (name ^ ": " ^ f ^ ": No such file or directory\n")) >|= fun () -> 1)
            0 files

(* a6d9053^ raw function SHA256 07317edc9c4983c344c965b3b12c46f61bb2d5894665e47366efb1d16249a50e *)
let apply_patch io text out =
  let ls = lines text in
  let err m = out.e ("apply_patch: " ^ m ^ "\n") >|= fun () -> 1 in
  let rec find_start = function
    | l :: r when String.trim l = "*** Begin Patch" -> Some r
    | _ :: r -> find_start r
    | [] -> None
  in
  let starts_with p s = String.length s >= String.length p && String.sub s 0 (String.length p) = p in
  let after p s = String.trim (String.sub s (String.length p) (String.length s - String.length p)) in
  match find_start ls with
  | None -> err "missing *** Begin Patch"
  | Some body ->
      (* split into file operations *)
      let rec ops acc cur = function
        | [] -> List.rev (match cur with Some c -> c :: acc | None -> acc)
        | l :: r when starts_with "*** End Patch" l -> ops acc cur []
        | l :: r when starts_with "*** Add File:" l || starts_with "*** Update File:" l || starts_with "*** Delete File:" l ->
            let acc = match cur with Some c -> c :: acc | None -> acc in
            ops acc (Some (l, [])) r
        | l :: r -> (
            match cur with Some (h, b) -> ops acc (Some (h, b @ [ l ])) r | None -> ops acc cur r)
      in
      let changed = ref [] in
      Lwt_list.fold_left_s
        (fun rc (h, b) ->
          if rc <> 0 then Lwt.return rc
          else if starts_with "*** Add File:" h then begin
            let p = after "*** Add File:" h in
            let content = unlines (List.map (fun l -> if starts_with "+" l then String.sub l 1 (String.length l - 1) else l) b) in
            let dir = Filename.dirname (abs io p) in
            ignore (Vfs.mkdir_p dir);
            changed := ("A " ^ p) :: !changed;
            write_path io p content >|= fun () -> 0
          end
          else if starts_with "*** Delete File:" h then begin
            let p = after "*** Delete File:" h in
            (match Vfs.parent ~cwd:io.state.State.state_cwd p with
            | dir, name -> Hashtbl.remove (Vfs.entries dir) name
            | exception Vfs.Err _ -> ());
            changed := ("D " ^ p) :: !changed;
            Lwt.return 0
          end
          else begin
            let p = after "*** Update File:" h in
            let move_to, b =
              match b with
              | l :: r when starts_with "*** Move to:" l -> (Some (after "*** Move to:" l), r)
              | _ -> (None, b)
            in
            read_path io p >>= function
            | Error e -> err (p ^ ": " ^ e)
            | Ok orig ->
                let file = Array.of_list (lines orig) in
                (* hunks separated by @@ lines *)
                let hunks =
                  List.fold_left
                    (fun acc l ->
                      if starts_with "@@" l then [] :: acc
                      else if starts_with "*** End of File" l then acc
                      else match acc with h :: r -> (l :: h) :: r | [] -> [ [ l ] ])
                    [] b
                  |> List.rev_map List.rev |> List.filter (( <> ) [])
                in
                let cur = ref (Array.to_list file) and pos = ref 0 in
                let ok = ref true in
                List.iter
                  (fun hunk ->
                    let old_ = List.filter_map (fun l -> if starts_with "+" l then None else Some (if l = "" then "" else String.sub l 1 (String.length l - 1))) hunk in
                    let new_ = List.filter_map (fun l -> if starts_with "-" l then None else Some (if l = "" then "" else String.sub l 1 (String.length l - 1))) hunk in
                    let arr = Array.of_list !cur in
                    let n = List.length old_ in
                    let matches i trim =
                      let rec go j = function
                        | [] -> true
                        | x :: r -> i + j < Array.length arr && (if trim then String.trim arr.(i + j) = String.trim x else arr.(i + j) = x) && go (j + 1) r
                      in
                      go 0 old_
                    in
                    let rec search i trim = if i + n > Array.length arr then None else if matches i trim then Some i else search (i + 1) trim in
                    let found = match search !pos false with Some i -> Some i | None -> (match search 0 false with Some i -> Some i | None -> search 0 true) in
                    match found with
                    | None -> ok := false
                    | Some i ->
                        let before = Array.to_list (Array.sub arr 0 i) in
                        let rest = Array.to_list (Array.sub arr (i + n) (Array.length arr - i - n)) in
                        cur := before @ new_ @ rest;
                        pos := i + List.length new_)
                  hunks;
                if not !ok then err ("failed to find context in " ^ p)
                else begin
                  let target = Option.value move_to ~default:p in
                  if move_to <> None then (match Vfs.parent ~cwd:io.state.State.state_cwd p with dir, name -> Hashtbl.remove (Vfs.entries dir) name | exception Vfs.Err _ -> ());
                  changed := ("M " ^ target) :: !changed;
                  write_path io target (unlines !cur) >|= fun () -> 0
                end
          end)
        0 (ops [] None body)
      >>= fun rc ->
      if rc = 0 then
        out.o ("Success. Updated the following files:\n" ^ unlines (List.rev !changed)) >|= fun () -> 0
      else Lwt.return rc

