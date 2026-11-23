(* Frozen apply_patch from d934b56; only IO/array/string primitives are hooked. *)
open Lwt.Infix
module A=Shell_patch_adapter
let lines=Cmd.lines
let unlines=Cmd.unlines
let apply_patch effects text =
  let strings=effects.A.strings in
  let trim_string=strings.Shell_patch.native_trim in
  let lines text=let values=strings.Shell_patch.native_split text in match List.rev values with ""::rest->List.rev rest|_->values in
  let ls = lines text in
  let err m = effects.A.stderr ("apply_patch: " ^ m ^ "\n") >|= fun () -> 1 in
  let rec find_start = function
    | l :: r when trim_string l = "*** Begin Patch" -> Some r
    | _ :: r -> find_start r
    | [] -> None
  in
  let starts_with = strings.Shell_patch.native_starts in
  let after p s = trim_string (String.sub s (String.length p) (String.length s - String.length p)) in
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
            let dir = effects.A.dirname (effects.A.absolute p) in
            effects.A.mkdir dir;
            changed := ("A " ^ p) :: !changed;
            effects.A.write p content >|= fun () -> 0
          end
          else if starts_with "*** Delete File:" h then begin
            let p = after "*** Delete File:" h in
            (match effects.A.parent p with
            | dir, name -> effects.A.remove dir name
            | exception error when effects.A.is_vfs_error error -> ());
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
            effects.A.read p >>= function
            | Error e -> err (p ^ ": " ^ e)
            | Ok orig ->
                let file = effects.A.array (lines orig) in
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
                let cur = ref (effects.A.values file) and pos = ref 0 in
                let ok = ref true in
                List.iter
                  (fun hunk ->
                    let old_ = List.filter_map (fun l -> if starts_with "+" l then None else Some (if l = "" then "" else String.sub l 1 (String.length l - 1))) hunk in
                    let new_ = List.filter_map (fun l -> if starts_with "-" l then None else Some (if l = "" then "" else String.sub l 1 (String.length l - 1))) hunk in
                    let arr = effects.A.array !cur in
                    let n = List.length old_ in
                    let matches i trim =
                      let rec go j = function
                        | [] -> true
                        | x :: r -> i + j < effects.A.length arr && (if trim then trim_string (effects.A.get arr (i+j)) = trim_string x else (effects.A.get arr (i+j)) = x) && go (j + 1) r
                      in
                      go 0 old_
                    in
                    let rec search i trim = if i + n > effects.A.length arr then None else if matches i trim then Some i else search (i + 1) trim in
                    let found = match search !pos false with Some i -> Some i | None -> (match search 0 false with Some i -> Some i | None -> search 0 true) in
                    match found with
                    | None -> ok := false
                    | Some i ->
                        let before = effects.A.values (effects.A.slice arr 0 i) in
                        let rest = effects.A.values (effects.A.slice arr (i + n) (effects.A.length arr - i - n)) in
                        cur := before @ new_ @ rest;
                        pos := i + List.length new_)
                  hunks;
                if not !ok then err ("failed to find context in " ^ p)
                else begin
                  let target = Option.value move_to ~default:p in
                  if move_to <> None then (match effects.A.parent p with dir, name -> effects.A.remove dir name | exception error when effects.A.is_vfs_error error -> ());
                  changed := ("M " ^ target) :: !changed;
                  effects.A.write target (unlines !cur) >|= fun () -> 0
                end
          end)
        0 (ops [] None body)
      >>= fun rc ->
      if rc = 0 then
        effects.A.stdout ("Success. Updated the following files:\n" ^ unlines (List.rev !changed)) >|= fun () -> 0
      else Lwt.return rc


let command effects=function text::_->apply_patch effects text|[]->effects.A.stdin()>>=fun text->apply_patch effects text
