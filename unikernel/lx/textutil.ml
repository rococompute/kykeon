(* Text and file utilities for the dummy shell, following GNU coreutils 9 /
   diffutils 3.10: cat head tail wc sort uniq cut tr seq tac rev paste comm
   diff cmp mktemp md5sum/sha*sum/b2sum date. *)

open Lwt.Infix
open Cmd

module P = Textutil_core
module A = Textutil_core_adapter
module S = Textutil_sort
module SA = Textutil_sort_adapter
module D = Textutil_diff
module DA = Textutil_diff_adapter
module DT = Textutil_date_adapter
module SQ = Textutil_seq_adapter
module MT = Textutil_mktemp_adapter
module CS = Textutil_checksum_adapter
module DC = Textutil_diff_command_adapter

(* inputs: operands or stdin; "-" is stdin *)
let read_inputs ctx name files f =
  let files = if files = [] then [ "-" ] else files in
  Lwt_list.fold_left_s
    (fun rc file ->
      read_path ctx file >>= function
      | Ok s -> f file s >|= fun r -> max rc r
      | Error e -> ctx.err (Printf.sprintf "%s: %s: %s\n" name file e) >|= fun () -> 1)
    0 files

let split_keep_last = P.split_keep_last
let join_lines ~sep ~final lines = P.join_lines sep final lines

(* ---------- cat ---------- *)

let cat ctx args =
  match getopt [ ([ "n"; "number" ], No); ([ "b"; "number-nonblank" ], No); ([ "s"; "squeeze-blank" ], No); ([ "E"; "show-ends" ], No);
                 ([ "T"; "show-tabs" ], No); ([ "v"; "show-nonprinting" ], No); ([ "A"; "show-all" ], No); ([ "e" ], No); ([ "t" ], No); ([ "u" ], No) ] args with
  | Error e -> usage ctx "cat" e 1
  | Ok (opts, files) ->
      let plain = List.for_all (fun (k, _) -> k = "u") opts in
      let policy : P.cat_options = {
        cat_number = has opts "n"; cat_nonblank = has opts "b";
        cat_squeeze = has opts "s"; cat_ends = has opts "E" || has opts "A" || has opts "e";
        cat_tabs = has opts "T" || has opts "A" || has opts "t";
        cat_nonprint = has opts "v" || has opts "A" || has opts "e" || has opts "t";
      } in
      let counter = ref 0 and last_blank = ref false in
      read_inputs ctx "cat" files (fun _ s ->
          if plain then ctx.out s >|= fun () -> 0
          else
            let (next, blank), text = P.cat_text A.native policy !counter !last_blank s in
            counter := next; last_blank := blank;
            ctx.out text >|= fun () -> 0)

(* ---------- head / tail ---------- *)

let head_tail ~tail ctx args =
  let name = if tail then "tail" else "head" in
  (* tail +N and -N obsolete forms *)
  let args =
    let rec fix prev = function
      | a :: r when tail && String.length a > 1 && a.[0] = '+' && String.for_all (function '0' .. '9' -> true | _ -> false) (drop 1 a)
                    && not (List.mem prev [ "-n"; "-c"; "--lines"; "--bytes" ]) -> ("-n" ^ a) :: fix a r
      | a :: r -> a :: fix a r
      | [] -> []
    in
    fix "" args
  in
  match getopt ~numeric:"n" [ ([ "n"; "lines" ], Req); ([ "c"; "bytes" ], Req); ([ "q"; "quiet"; "silent" ], No); ([ "v"; "verbose" ], No);
                              ([ "f"; "follow" ], Opt); ([ "F" ], No); ([ "s"; "sleep-interval" ], Req); ([ "pid" ], Req); ([ "retry" ], No); ([ "z"; "zero-terminated" ], No) ] args with
  | Error e -> usage ctx name e 1
  | Ok (opts, files) -> (
      let bytes = has opts "c" && (match List.rev opts with (k, _) :: _ -> true | [] -> true) in
      let spec = if has opts "c" then Option.get (value opts "c") else Option.value (value opts "n") ~default:"10" in
      let mode = if has opts "c" then `Bytes else `Lines in
      ignore bytes;
      let sep = if has opts "z" then '\000' else '\n' in
      let (from_start, neg), n = P.parse_count A.native spec in
      if n < 0 then usage ctx name ("invalid number of " ^ (if mode = `Bytes then "bytes" else "lines") ^ ": '" ^ spec ^ "'") 1
      else
        let files' = if files = [] then [ "-" ] else files in
        let headers = has opts "v" || (List.length files' > 1 && not (has opts "q")) in
        let first = ref true in
        read_inputs ctx name files (fun f s ->
            let hdr = if headers then (if !first then "" else "\n") ^ "==> " ^ (if f = "-" then "standard input" else f) ^ " <==\n" else "" in
            first := false;
            let body = P.head_tail_text A.native tail (mode = `Bytes) from_start neg n sep s in
            ctx.out (hdr ^ body) >|= fun () -> 0))

(* ---------- wc ---------- *)

let wc ctx args =
  match getopt [ ([ "l"; "lines" ], No); ([ "w"; "words" ], No); ([ "c"; "bytes" ], No); ([ "m"; "chars" ], No); ([ "L"; "max-line-length" ], No); ([ "files0-from" ], Req); ([ "total" ], Req) ] args with
  | Error e -> usage ctx "wc" e 1
  | Ok (opts, files) ->
      let sel = List.filter (fun k -> has opts k) [ "l"; "w"; "m"; "c"; "L" ] in
      let sel = if sel = [] then [ "l"; "w"; "c" ] else sel in
      let count = P.wc_count A.native sel in
      let files' = if files = [] then [ "-" ] else files in
      Lwt_list.map_s (fun f -> read_path ctx f >|= fun r -> (f, r)) files' >>= fun results ->
      let ok = List.filter_map (fun (f, r) -> match r with Ok s -> Some (f, count s) | Error _ -> None) results in
      let total = match ok with [] -> List.map (fun _ -> 0) sel | (_, c) :: _ -> List.fold_left (fun acc (_, c) -> List.map2 ( + ) acc c) (List.map (fun _ -> 0) c) ok in
      let rows = List.map (fun (f, c) -> (c, if f = "-" && files = [] then "" else f)) ok @ (if List.length files' > 1 then [ (total, "total") ] else []) in
      (* GNU sizes the columns from the files' total byte count (at least 7
         wide with standard input), except a lone count of a lone file *)
      let stdin_only = List.exists (fun f -> f = "-") files' in
      let total_bytes = List.fold_left (fun a (_, r) -> match r with Ok s -> a + String.length s | Error _ -> a) 0 results in
      let width =
        if List.length sel = 1 && List.length files' = 1 then 0
        else let w = String.length (string_of_int total_bytes) in if stdin_only then max w 7 else w
      in
      Lwt_list.iter_s (fun (f, r) -> match r with Error e -> ctx.err (Printf.sprintf "wc: %s: %s\n" f e) | Ok _ -> Lwt.return_unit) results >>= fun () ->
      ctx.out (String.concat "" (List.map (fun (c, f) -> String.concat " " (List.map (fun v -> Printf.sprintf "%*d" width v) c) ^ (if f = "" then "" else " " ^ f) ^ "\n") rows))
      >|= fun () -> if List.length ok = List.length files' then 0 else 1

(* ---------- sort ---------- *)

type key = SA.key = { f1 : int; c1 : int; f2 : int option; c2 : int; kopts : string }
let parse_key = SA.parse_key
let is_blank = P.blank
let fields = SA.fields
let key_text = SA.key_text
let leading_number = SA.leading_number
let human = SA.human
let version_compare = SA.version_compare
let compare_by = SA.compare_by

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
      let tab = match value opts "t" with Some t -> Some (if t = "\\0" then '\000' else if t = "\\t" then '\t' else t.[0]) | None -> None in
      let keys = List.filter_map parse_key (values opts "k") in
      if List.length keys <> List.length (values opts "k") then usage ctx "sort" "invalid key specification" 2
      else
        let sep = if has opts "z" then '\000' else '\n' in
        let all = ref [] in
        read_inputs ctx "sort" files (fun _ s -> all := !all @ fst (split_keep_last sep s); Lwt.return 0) >>= fun rc ->
        let cmp = SA.compare_lines ~stable:(has opts "s") ~unique:(has opts "u") ~global ?tab keys in
        let lines = !all in
        if has opts "c" || has opts "C" then
          (match SA.disorder ~unique:(has opts "u") cmp lines with
           | None -> Lwt.return 0
           | Some (i, line) -> if has opts "C" then Lwt.return 1
             else ctx.err (Printf.sprintf "sort: %s:%d: disorder: %s\n" (match files with f :: _ -> f | [] -> "-") i line) >|= fun () -> 1)
        else
          let sorted = if has opts "R" then List.map snd (List.sort compare (List.map (fun l -> (Hashtbl.hash l, l)) lines)) else List.stable_sort cmp lines in
          let sorted = if has opts "u" then S.dedup cmp sorted else sorted in
          let text = join_lines ~sep ~final:true sorted in
          match value opts "o" with
          | Some f -> write_path ctx f text >>= (function Ok () -> Lwt.return rc | Error e -> usage ctx "sort" ("open failed: " ^ f ^ ": " ^ e) 2)
          | None -> ctx.out text >|= fun () -> if rc <> 0 then 2 else 0)

(* ---------- uniq ---------- *)

let uniq ctx args =
  match getopt ~numeric:"f" [ ([ "c"; "count" ], No); ([ "d"; "repeated" ], No); ([ "D"; "all-repeated" ], Opt); ([ "u"; "unique" ], No); ([ "i"; "ignore-case" ], No);
                              ([ "f"; "skip-fields" ], Req); ([ "s"; "skip-chars" ], Req); ([ "w"; "check-chars" ], Req); ([ "z"; "zero-terminated" ], No); ([ "group" ], Opt) ] args with
  | Error e -> usage ctx "uniq" e 1
  | Ok (opts, operands) -> (
      let input, output = match operands with [] -> ("-", None) | [ i ] -> (i, None) | i :: o :: _ -> (i, Some o) in
      read_path ctx input >>= function
      | Error e -> usage ctx "uniq" (input ^ ": " ^ e) 1
      | Ok s ->
          let sep = if has opts "z" then '\000' else '\n' in
          let ls = fst (split_keep_last sep s) in
          let skipf = int_value opts "f" ~default:0 and skipc = int_value opts "s" ~default:0 and w = Option.bind (value opts "w") int_of_string_opt in
          let keyed = List.map (fun line ->
              line, A.uniq_key ~icase:(has opts "i") ~skip_fields:skipf ~skip_chars:skipc ~width:w line) ls in
          let text = P.uniq_text A.native (has opts "c") (has opts "d") (has opts "D") (has opts "u") sep keyed in
          match output with
          | Some f -> write_path ctx f text >|= fun _ -> 0
          | None -> ctx.out text >|= fun () -> 0)

(* ---------- cut ---------- *)

let parse_list spec =
  Result.map (fun ranges k -> P.range_pick ranges k) (A.parse_list spec)

let cut ctx args =
  match getopt [ ([ "b"; "bytes" ], Req); ([ "c"; "characters" ], Req); ([ "f"; "fields" ], Req); ([ "d"; "delimiter" ], Req); ([ "s"; "only-delimited" ], No);
                 ([ "complement" ], No); ([ "output-delimiter" ], Req); ([ "n" ], No); ([ "z"; "zero-terminated" ], No) ] args with
  | Error e -> usage ctx "cut" e 1
  | Ok (opts, files) -> (
      let spec = match (value opts "f", value opts "c", value opts "b") with Some f, _, _ -> Some (`F, f) | None, Some c, _ -> Some (`C, c) | None, None, Some b -> Some (`C, b) | _ -> None in
      match spec with
      | None -> usage ctx "cut" "you must specify a list of bytes, characters, or fields" 1
      | Some (mode, list) -> (
          match A.parse_list list with
          | Error e -> usage ctx "cut" e 1
          | Ok ranges ->
              let delim = match value opts "d" with Some d when d <> "" -> d.[0] | _ -> '\t' in
              let odelim = Option.value (value opts "output-delimiter") ~default:(String.make 1 delim) in
              let sep = if has opts "z" then '\000' else '\n' in
              read_inputs ctx "cut" files (fun _ s ->
                  let out = P.cut_text A.native (mode = `F) (has opts "s") (has opts "complement") ranges delim odelim sep s in
                  ctx.out out >|= fun () -> 0)))

(* ---------- tr ---------- *)

let tr_set = P.tr_set

let tr ctx args =
  match getopt [ ([ "d"; "delete" ], No); ([ "s"; "squeeze-repeats" ], No); ([ "c"; "C"; "complement" ], No); ([ "t"; "truncate-set1" ], No) ] args with
  | Error e -> usage ctx "tr" e 1
  | Ok (opts, sets) -> (
      let s1, s2 = match sets with [ a ] -> (tr_set a, None) | [ a; b ] -> (tr_set a, Some (tr_set b)) | _ -> ([], None) in
      if sets = [] || List.length sets > 2 then usage ctx "tr" "missing operand" 1
      else
        ctx.stdin () >>= fun input ->
        let delete = has opts "d" and squeeze = has opts "s" in
        match (delete, s2) with
        | false, None when not squeeze -> usage ctx "tr" ("missing operand after '" ^ List.hd sets ^ "'") 1
        | _ ->
            ctx.out (P.tr_text delete squeeze (has opts "c") (has opts "t") s1 s2 input) >|= fun () -> 0)

(* ---------- seq ---------- *)

let seq ctx args =
  match SQ.run args with
  | Error error -> usage ctx "seq" error 1
  | Ok text -> ctx.out text >|= fun () -> 0

(* ---------- tac / rev / paste / comm ---------- *)

let tac ctx files =
  read_inputs ctx "tac" files (fun _ s -> ctx.out (P.tac_text s) >|= fun () -> 0)

let rev ctx files =
  read_inputs ctx "rev" files (fun _ s -> ctx.out (P.reverse_text s) >|= fun () -> 0)

let paste ctx args =
  match getopt [ ([ "d"; "delimiters" ], Req); ([ "s"; "serial" ], No); ([ "z"; "zero-terminated" ], No) ] args with
  | Error e -> usage ctx "paste" e 1
  | Ok (opts, files) ->
      let delims = match value opts "d" with Some d -> (match Stubs.unescape (String.concat "\000" (String.split_on_char '\000' (if d = "\\0" then "" else d))) with "" -> [ "" ] | u -> List.map (String.make 1) (List.of_seq (String.to_seq u))) | None -> [ "\t" ] in
      let files = if files = [] then [ "-" ] else files in
      Lwt_list.map_s (fun f -> read_path ctx f >|= function Ok s -> fst (split_keep_last '\n' s) | Error _ -> []) files >>= fun cols ->
      ctx.out (P.paste_text (has opts "s") delims cols) >|= fun () -> 0

let comm ctx args =
  match getopt [ ([ "1" ], No); ([ "2" ], No); ([ "3" ], No); ([ "output-delimiter" ], Req); ([ "check-order" ], No); ([ "nocheck-order" ], No); ([ "total" ], No) ] args with
  | Error e -> usage ctx "comm" e 1
  | Ok (opts, [ a; b ]) -> (
      read_path ctx a >>= fun ra -> read_path ctx b >>= fun rb ->
      match (ra, rb) with
      | Ok sa, Ok sb ->
          let d = Option.value (value opts "output-delimiter") ~default:"\t" in
          ctx.out (P.comm_text A.comparison (has opts "1") (has opts "2") (has opts "3") d sa sb) >|= fun () -> 0
      | Error e, _ -> usage ctx "comm" (a ^ ": " ^ e) 1
      | _, Error e -> usage ctx "comm" (b ^ ": " ^ e) 1)
  | Ok _ -> usage ctx "comm" "missing operand" 1

(* ---------- diff ---------- *)

type edit = D.edit = Keep of int * int | Del of int | Ins of int
let myers = DA.myers

let blocks = DA.blocks

let iso_time t =
  let (y, mo, d), ((h, mi, s), _) = Findx.tm_of t in
  let frac = int_of_float ((t -. Float.of_int (int_of_float t)) *. 1e9) in
  Printf.sprintf "%04d-%02d-%02d %02d:%02d:%02d.%09d +0000" y mo d h mi s (max 0 frac)

type dfile = DA.dfile = { label : string; lines : string array; missing_nl : bool; time : float }
let range_u = DA.range_u
let range_n = DA.range_n
let format_unified ~context a b bl = DA.format_unified iso_time ~context a b bl
let format_normal = DA.format_normal

let diff_spec =
  [ ([ "u" ], No); ([ "U"; "unified" ], Req); ([ "c" ], No); ([ "C"; "context" ], Req); ([ "q"; "brief" ], No); ([ "s"; "report-identical-files" ], No);
    ([ "r"; "recursive" ], No); ([ "N"; "new-file" ], No); ([ "i"; "ignore-case" ], No); ([ "w"; "ignore-all-space" ], No); ([ "b"; "ignore-space-change" ], No);
    ([ "B"; "ignore-blank-lines" ], No); ([ "E"; "ignore-tab-expansion" ], No); ([ "Z"; "ignore-trailing-space" ], No); ([ "strip-trailing-cr" ], No);
    ([ "a"; "text" ], No); ([ "label" ], Req); ([ "color" ], Opt); ([ "p"; "show-c-function" ], No); ([ "t"; "expand-tabs" ], No); ([ "T"; "initial-tab" ], No);
    ([ "y"; "side-by-side" ], No); ([ "e"; "ed" ], No); ([ "normal" ], No); ([ "no-dereference" ], No); ([ "x"; "exclude" ], Req); ([ "d"; "minimal" ], No);
    ([ "speed-large-files" ], No); ([ "unidirectional-new-file" ], No); ([ "version"; "v" ], No); ([ "help" ], No) ]

let diff ctx args =
  match getopt ~numeric:"U" diff_spec (Textutil_diff_command.rewrite_arguments args) with
  | Error error -> DC.error ctx iso_time error
  | Ok (opts, operands) -> DC.run ctx iso_time opts operands

let cmp ctx args =
  match getopt [ ([ "s"; "quiet"; "silent" ], No); ([ "l"; "verbose" ], No); ([ "b"; "print-bytes" ], No); ([ "n"; "bytes" ], Req); ([ "i"; "ignore-initial" ], Req) ] args with
  | Error e -> usage ctx "cmp" e 2
  | Ok (opts, [ a; b ]) -> (
      read_path ctx a >>= fun ra -> read_path ctx b >>= fun rb ->
      match (ra, rb) with
      | Ok x, Ok y ->
          let n = min (String.length x) (String.length y) in
          (match P.cmp_difference A.native x y with
          | Some (i, line) -> if has opts "s" then Lwt.return 1 else ctx.out (Printf.sprintf "%s %s differ: byte %d, line %d\n" a b (i + 1) line) >|= fun () -> 1
          | None ->
              if String.length x = String.length y then Lwt.return 0
              else
                let short = if String.length x < String.length y then a else b in
                let lines = String.fold_left (fun acc c -> if c = '\n' then acc + 1 else acc) 0 (String.sub x 0 n) in
                if has opts "s" then Lwt.return 1 else ctx.err (Printf.sprintf "cmp: EOF on %s after byte %d, line %d\n" short n (lines + if n > 0 && x.[n - 1] <> '\n' then 1 else 0)) >|= fun () -> 1)
      | Error e, _ -> usage ctx "cmp" (a ^ ": " ^ e) 2
      | _, Error e -> usage ctx "cmp" (b ^ ": " ^ e) 2)
  | Ok (_, [ a ]) -> usage ctx "cmp" ("missing operand after '" ^ a ^ "'") 2
  | Ok _ -> usage ctx "cmp" "missing operand" 2

(* ---------- mktemp ---------- *)

let rng = MT.rng

let mktemp ctx args =
  match getopt [ ([ "d"; "directory" ], No); ([ "u"; "dry-run" ], No); ([ "q"; "quiet" ], No); ([ "p" ], Req); ([ "tmpdir" ], Opt); ([ "t" ], No); ([ "suffix" ], Req) ] args with
  | Error e -> usage ctx "mktemp" e 1
  | Ok (opts, operands) -> MT.run ctx opts operands

(* ---------- checksums ---------- *)

let digest = CS.digest

let checksum algo ctx args =
  let name = algo ^ "sum" in
  match getopt [ ([ "c"; "check" ], No); ([ "b"; "binary" ], No); ([ "t"; "text" ], No); ([ "tag" ], No); ([ "quiet" ], No); ([ "status" ], No);
                 ([ "strict" ], No); ([ "w"; "warn" ], No); ([ "z"; "zero" ], No); ([ "ignore-missing" ], No); ([ "l"; "length" ], Req) ] args with
  | Error e -> usage ctx name e 1
  | Ok (opts, files) -> CS.run ctx algo opts files

(* ---------- date ---------- *)

let days = DT.days
let months_long = DT.months_long
let strftime = DT.strftime
let parse_date = DT.parse_date
let date ctx args =
  match DT.options ~clock:(fun () -> !Vfs.now ())
      ~reference:(fun path -> Option.map (fun n -> n.Vfs.mtime) (Vfs.lookup ~cwd:ctx.cwd path)) args with
  | Error error -> usage ctx "date" error 1
  | Ok (format, time) -> ctx.out (strftime format time ^ "\n") >|= fun () -> 0
