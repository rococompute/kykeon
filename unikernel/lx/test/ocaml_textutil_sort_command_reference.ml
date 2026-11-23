(* Original input fold and sort control with observation-only primitives. *)
include Ocaml_textutil_reference
open Lwt.Infix
open Cmd
exception Fault
let events=ref [] and failure=ref None and calls=ref 0
let delayed=ref false
let emit name args=events:=(name,args)::!events;let i= !calls in incr calls;if Some i= !failure then raise Fault
let reset ?fault ~delay ()=events:=[];failure:=fault;calls:=0;delayed:=delay
let read_path ctx path=
 let perform()=emit "read.start"[path];Cmd.read_path ctx path >|=fun result->emit "read.end"[path;(match result with Ok s->s|Error e->e)];result in
 if !delayed then Lwt.pause() >>=perform else perform()
let write_path ctx path text=
 let perform()=emit "write.start"[path;text];Cmd.write_path ctx path text >|=fun result->emit "write.end"[path;(match result with Ok()->"ok"|Error e->e)];result in
 if !delayed then Lwt.pause() >>=perform else perform()
module List=struct include List let stable_sort cmp xs=emit "stable"[];List.stable_sort cmp xs end
let read_inputs ctx name files f =
  let files = if files = [] then [ "-" ] else files in
  Lwt_list.fold_left_s
    (fun rc file ->
      read_path ctx file >>= function
      | Ok s -> f file s >|= fun r -> max rc r
      | Error e -> ctx.err (Printf.sprintf "%s: %s: %s\n" name file e) >|= fun () -> 1)
    0 files

let sort ctx args =
  let spec =
    [ ([ "n"; "numeric-sort" ], No); ([ "r"; "reverse" ], No); ([ "u"; "unique" ], No); ([ "f"; "ignore-case" ], No); ([ "b"; "ignore-leading-blanks" ], No);
      ([ "d"; "dictionary-order" ], No); ([ "g"; "general-numeric-sort" ], No); ([ "h"; "human-numeric-sort" ], No); ([ "V"; "version-sort" ], No);
      ([ "M"; "month-sort" ], No); ([ "R"; "random-sort" ], No); ([ "k"; "key" ], Req); ([ "t"; "field-separator" ], Req); ([ "o"; "output" ], Req);
      ([ "s"; "stable" ], No); ([ "c"; "check" ], Opt); ([ "C" ], No); ([ "z"; "zero-terminated" ], No); ([ "S"; "buffer-size" ], Req);
      ([ "T"; "temporary-directory" ], Req); ([ "parallel" ], Req); ([ "i"; "ignore-nonprinting" ], No); ([ "m"; "merge" ], No); ([ "sort" ], Req) ]
  in
  match getopt spec args with
  | Error e -> usage ctx "sort" e 2
  | Ok (opts, files) -> (
      let global = String.concat "" (List.filter_map (fun (k, _) -> if String.length k = 1 && String.contains "nrfbdghVM" k.[0] then Some k else None) opts)
                   ^ (match value opts "sort" with Some "numeric" -> "n" | Some "version" -> "V" | Some "human-numeric" -> "h" | Some "general-numeric" -> "g" | _ -> "") in
      let tab = match value opts "t" with Some t -> Some (if t = "\\0" then '\000' else if t = "\\t" then '\t' else (emit "byte" [t];t.[0])) | None -> None in
      let keys = List.filter_map parse_key (values opts "k") in
      if List.length keys <> List.length (values opts "k") then usage ctx "sort" "invalid key specification" 2
      else
        let sep = if has opts "z" then '\000' else '\n' in
        let all = ref [] in
        read_inputs ctx "sort" files (fun _ s -> all := !all @ fst (split_keep_last sep s); Lwt.return 0) >>= fun rc ->
        let cmp a b =
          let c =
            if keys = [] then compare_by global a b
            else
              List.fold_left
                (fun c k ->
                  if c <> 0 then c
                  else
                    let o = if String.exists (fun ch -> String.contains "nrfbdghVM" ch) k.kopts then k.kopts else k.kopts ^ global in
                    let o = if String.contains global 'r' && not (String.contains k.kopts 'r') && String.exists (fun ch -> String.contains "nfdghVM" ch) k.kopts then o else o in
                    compare_by o (key_text ?tab k a) (key_text ?tab k b))
                0 keys
          in
          if c <> 0 || has opts "s" || has opts "u" then c
          else (* last resort: the whole lines *) let c = compare a b in if String.contains global 'r' then -c else c
        in
        let lines = !all in
        if has opts "c" || has opts "C" then
          let rec check i = function
            | a :: (b :: _ as r) -> if cmp a b > 0 || (has opts "u" && cmp a b = 0) then (if has opts "C" then Lwt.return 1 else ctx.err (Printf.sprintf "sort: %s:%d: disorder: %s\n" (match files with f :: _ -> f | [] -> "-") (i + 1) b) >|= fun () -> 1) else check (i + 1) r
            | _ -> Lwt.return 0
          in
          check 1 lines
        else
          let sorted = if has opts "R" then (emit "hash" [];List.map snd (List.sort compare (List.map (fun l -> (Hashtbl.hash l, l)) lines))) else List.stable_sort cmp lines in
          let sorted = if has opts "u" then (let rec dedup = function a :: (b :: _ as r) when cmp a b = 0 -> dedup (a :: List.tl r) | a :: r -> a :: dedup r | [] -> [] in dedup sorted) else sorted in
          let text = join_lines ~sep ~final:true sorted in
          match value opts "o" with
          | Some f -> write_path ctx f text >>= (function Ok () -> Lwt.return rc | Error e -> usage ctx "sort" ("open failed: " ^ f ^ ": " ^ e) 2)
          | None -> ctx.out text >|= fun () -> if rc <> 0 then 2 else 0)

