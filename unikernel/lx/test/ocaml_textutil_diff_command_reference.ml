(* Frozen original diff command, with observable VFS/array/render boundaries. *)
include Ocaml_textutil_reference
open Lwt.Infix
open Cmd
exception Fault
let events=ref [] and failure=ref None and calls=ref 0
let delayed=ref false
let error_kind=ref "fault"
let after_lookup : (string -> Vfs.node option -> unit) ref=ref(fun _ _->())
let after_read : (Vfs.node -> unit)ref=ref(fun _->())
let emit name args=events:=(name,args)::!events;let i= !calls in incr calls;if Some i= !failure then (match !error_kind with "vfs"->raise(Vfs.Err 5)|"invalid"->invalid_arg "injected"|"failure"->failwith "injected"|_->raise Fault)
let reset ?fault ~delay ()=events:=[];failure:=fault;calls:=0;delayed:=delay;after_lookup:=(fun _ _->());after_read:=(fun _->())
module Vfs=struct
 include Vfs
 let lookup ~cwd path=emit "lookup"[path];let result=Vfs.lookup ~cwd path in !after_lookup path result;result
 let resolve ~cwd path=emit "resolve"[path];Vfs.resolve ~cwd path
 let read_string node=
  let perform()=emit "read.start"[string_of_int node.Vfs.ino];Vfs.read_string node>|=fun text->
    emit "read.end"[string_of_int node.Vfs.ino]; !after_read node;text in
  if !delayed then Lwt.pause() >>=perform else perform()
end
module Filename=struct include Filename let basename path=emit "basename"[path];Filename.basename path end
module List=struct include List let sort_uniq cmp values=emit "sort"values;List.sort_uniq cmp values end
module Array=struct
 include Array
 let of_list values=emit "make"[String.concat "\000"values];Array.of_list values
 let sub values start count=emit "blank"[String.concat "\000"(Array.to_list values);string_of_int start;string_of_int count];Array.sub values start count
end
let get_mtime node=emit "mtime"[string_of_int node.Vfs.ino];node.mtime
let builtin_image name=emit "builtin"[name];Cmd.builtin_image name
let sorted_entries node=emit "entries"[string_of_int node.Vfs.ino];Cmd.sorted_entries node
let myers a b=emit "changes"[];Ocaml_textutil_reference.myers a b
let format_normal a b blocks=emit "render"["normal"];Ocaml_textutil_reference.format_normal a b blocks
let format_unified ~context a b blocks=emit "render"["unified";string_of_int context];Ocaml_textutil_reference.format_unified ~context a b blocks
let diff ctx args =
  (* -u3 style: -U given as -u followed by digits is handled by getopt's -NUM? no: map -uN to -U N *)
  let args = List.concat_map (fun a -> if String.length a > 2 && a.[0] = '-' && a.[1] = 'u' && String.for_all (function '0' .. '9' -> true | _ -> false) (drop 2 a) then [ "-U"; drop 2 a ] else [ a ]) args in
  match getopt ~numeric:"U" diff_spec args with
  | Error e -> ctx.err ("diff: " ^ e ^ "\ndiff: Try 'diff --help' for more information.\n") >|= fun () -> 2
  | Ok (opts, _) when has opts "version" -> ctx.out "diff (GNU diffutils) 3.10 (kykeon dummy shell)\n" >|= fun () -> 0
  | Ok (opts, _) when has opts "y" || has opts "e" || has opts "c" || has opts "C" -> usage ctx "diff" "the context (-c), side-by-side (-y) and ed (-e) formats are not supported by kykeon's dummy shell; use -u" 2
  | Ok (opts, operands) -> (
      match operands with
      | [ f1; f2 ] ->
          let unified = has opts "u" || has opts "U" in
          let context = int_value opts "U" ~default:3 in
          let labels = values opts "label" in
          let key s =
            let s = if has opts "strip-trailing-cr" && ends_with "\r" s then String.sub s 0 (String.length s - 1) else s in
            let s = if has opts "i" then String.lowercase_ascii s else s in
            let s = if has opts "w" then String.concat "" (String.split_on_char ' ' (String.map (fun c -> if c = '\t' then ' ' else c) s)) else s in
            let s = if has opts "b" || has opts "Z" then (let words = List.filter (( <> ) "") (String.split_on_char ' ' (String.map (fun c -> if c = '\t' then ' ' else c) s)) in String.concat " " words ^ if has opts "b" && s <> "" && (s.[0] = ' ' || s.[0] = '\t') then "" else "") else s in
            s
          in
          let status = ref 0 in
          let load path label_idx =
            if path = "-" then ctx.stdin () >|= fun s -> Ok (s, !Vfs.now (), Option.value (List.nth_opt labels label_idx) ~default:"-")
            else
              match Vfs.resolve ~cwd:ctx.cwd path with
              | n, _ -> (
                  let label = Option.value (List.nth_opt labels label_idx) ~default:path in
                  match n.kind with
                  | Dir _ -> Lwt.return (Error `Dir)
                  | Chr _ -> Lwt.return (Ok ("", 0., label)) (* diff /dev/null NEW: a new file *)
                  | Builtin b -> Lwt.return (Ok (builtin_image b, get_mtime n, label))
                  | _ -> Vfs.read_string n >|= fun s -> Ok (s, get_mtime n, label))
              | exception Vfs.Err _ -> if has opts "N" then Lwt.return (Ok ("", 0., Option.value (List.nth_opt labels label_idx) ~default:path)) else Lwt.return (Error `Missing)
          in
          let mk (s, t, label) =
            let ls, final = split_keep_last '\n' s in
            { label; lines = Array.of_list ls; missing_nl = (not final) && ls <> []; time = t }
          in
          let compare_files ~header p1 p2 =
            load p1 0 >>= fun r1 ->
            load p2 1 >>= fun r2 ->
            match (r1, r2) with
            | Error `Missing, _ -> status := 2; ctx.err ("diff: " ^ p1 ^ ": No such file or directory\n")
            | _, Error `Missing -> status := 2; ctx.err ("diff: " ^ p2 ^ ": No such file or directory\n")
            | Error `Dir, _ | _, Error `Dir -> status := 2; ctx.err "diff: cannot compare a directory with a file\n"
            | Ok x, Ok y ->
                let a = mk x and b = mk y in
                let ka = Array.mapi (fun i l -> key l ^ if i = Array.length a.lines - 1 && a.missing_nl then "\000" else "") a.lines in
                let kb = Array.mapi (fun i l -> key l ^ if i = Array.length b.lines - 1 && b.missing_nl then "\000" else "") b.lines in
                let bl = blocks (myers ka kb) in
                let bl = if has opts "B" then List.filter (fun (os, ol, ns, nl) -> not (Array.for_all (fun l -> String.trim l = "") (Array.sub a.lines os ol) && Array.for_all (fun l -> String.trim l = "") (Array.sub b.lines ns nl))) bl else bl in
                if bl = [] then (if has opts "s" then ctx.out (Printf.sprintf "Files %s and %s are identical\n" p1 p2) else Lwt.return_unit)
                else begin
                  status := max !status 1;
                  if has opts "q" then ctx.out (Printf.sprintf "Files %s and %s differ\n" p1 p2)
                  else ctx.out (header ^ if unified then format_unified ~context a b bl else format_normal a b bl)
                end
          in
          let is_dir p = match Vfs.lookup ~cwd:ctx.cwd p with Some { kind = Dir _; _ } -> true | _ -> false in
          let rec compare_dirs d1 d2 =
            let names d = match Vfs.lookup ~cwd:ctx.cwd d with Some n -> List.map fst (sorted_entries n) | None -> [] in
            let all = List.sort_uniq compare (names d1 @ names d2) in
            Lwt_list.iter_s
              (fun nm ->
                let p1 = join d1 nm and p2 = join d2 nm in
                let e1 = Vfs.lookup ~cwd:ctx.cwd p1 <> None and e2 = Vfs.lookup ~cwd:ctx.cwd p2 <> None in
                if e1 && e2 then
                  if is_dir p1 && is_dir p2 then (if has opts "r" then compare_dirs p1 p2 else ctx.out (Printf.sprintf "Common subdirectories: %s and %s\n" p1 p2))
                  else
                    let flags = String.concat "" (List.filter_map (fun (k, _) -> if String.length k = 1 && k <> "U" then Some k else None) opts) in
                    compare_files ~header:(Printf.sprintf "diff -%s %s %s\n" (if flags = "" then "" else flags) p1 p2 |> fun s -> if flags = "" then Printf.sprintf "diff %s %s\n" p1 p2 else s) p1 p2
                else if has opts "N" then compare_files ~header:(Printf.sprintf "diff %s %s\n" p1 p2) p1 p2
                else (status := max !status 1; ctx.out (Printf.sprintf "Only in %s: %s\n" (if e1 then d1 else d2) nm)))
              all
          in
          (if is_dir f1 && is_dir f2 then compare_dirs f1 f2
           else if is_dir f1 then compare_files ~header:"" (join f1 (Filename.basename f2)) f2
           else if is_dir f2 then compare_files ~header:"" f1 (join f2 (Filename.basename f1))
           else compare_files ~header:"" f1 f2)
          >|= fun () -> !status
      | [] | [ _ ] -> ctx.err ("diff: missing operand after '" ^ String.concat " " operands ^ "'\ndiff: Try 'diff --help' for more information.\n") >|= fun () -> 2
      | _ -> ctx.err ("diff: extra operand '" ^ List.nth operands 2 ^ "'\n") >|= fun () -> 2)

