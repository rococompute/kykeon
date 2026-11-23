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
module SC = Textutil_sort_command_adapter
module ST = Textutil_stream_command_adapter

(* inputs: operands or stdin; "-" is stdin *)
let read_inputs = SC.read_inputs

let split_keep_last = P.split_keep_last
let join_lines ~sep ~final lines = P.join_lines sep final lines

(* ---------- cat ---------- *)

let cat ctx args =
  match getopt [ ([ "n"; "number" ], No); ([ "b"; "number-nonblank" ], No); ([ "s"; "squeeze-blank" ], No); ([ "E"; "show-ends" ], No);
                 ([ "T"; "show-tabs" ], No); ([ "v"; "show-nonprinting" ], No); ([ "A"; "show-all" ], No); ([ "e" ], No); ([ "t" ], No); ([ "u" ], No) ] args with
  | Error e -> usage ctx "cat" e 1
  | Ok (opts, files) ->
      ST.run_cat ctx opts files

(* ---------- head / tail ---------- *)

let head_tail ~tail ctx args =
  let name = if tail then "tail" else "head" in
  (* tail +N and -N obsolete forms *)
  let args = ST.head_arguments tail args in
  match getopt ~numeric:"n" [ ([ "n"; "lines" ], Req); ([ "c"; "bytes" ], Req); ([ "q"; "quiet"; "silent" ], No); ([ "v"; "verbose" ], No);
                              ([ "f"; "follow" ], Opt); ([ "F" ], No); ([ "s"; "sleep-interval" ], Req); ([ "pid" ], Req); ([ "retry" ], No); ([ "z"; "zero-terminated" ], No) ] args with
  | Error e -> usage ctx name e 1
  | Ok (opts, files) -> ST.run_head ctx tail opts files

(* ---------- wc ---------- *)

let wc ctx args =
  match getopt [ ([ "l"; "lines" ], No); ([ "w"; "words" ], No); ([ "c"; "bytes" ], No); ([ "m"; "chars" ], No); ([ "L"; "max-line-length" ], No); ([ "files0-from" ], Req); ([ "total" ], Req) ] args with
  | Error e -> usage ctx "wc" e 1
  | Ok (opts, files) ->
      ST.run_wc ctx opts files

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
  | Ok (opts, files) -> SC.run ctx opts files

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
