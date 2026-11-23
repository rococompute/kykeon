(* Frozen pre-migration transform command control, with observation-only
   boundaries around checked transforms and native library primitives. *)
include Ocaml_textutil_reference
open Lwt.Infix
open Cmd
exception Fault
let events=ref [] and failure=ref None and calls=ref 0
let delayed=ref false
let blockade=ref None and held=ref None
let suspend label work=if Some label= !blockade then let promise,_=Lwt.task()in held:=Some promise;promise >>=work else work()
let emit name args=events:=(name,args)::!events;let i= !calls in incr calls;if Some i= !failure then raise Fault
let reset ?fault ?block ~delay ()=events:=[];failure:=fault;calls:=0;delayed:=delay;blockade:=block;held:=None
let read_path ctx path=
 let perform()=emit "read.start"[path];suspend ("read:"^path)(fun()->Cmd.read_path ctx path) >|=fun result->emit "read.end"[path;(match result with Ok text->text|Error error->error)];result in
 if !delayed then Lwt.pause() >>=perform else perform()
let write_path ctx path text=
 let perform()=emit "write.start"[path;text];suspend ("write:"^path)(fun()->Cmd.write_path ctx path text) >|=fun result->emit "write.end"[path;(match result with Ok()->"ok"|Error error->error)];result in
 if !delayed then Lwt.pause() >>=perform else perform()
let read_inputs ctx name files f=
 let files=if files=[]then["-"]else files in
 Lwt_list.fold_left_s(fun rc file->read_path ctx file >>=function
 |Ok text->f file text >|=fun code->max rc code
 |Error error->ctx.err(Printf.sprintf "%s: %s: %s\n"name file error)>|=fun()->1)0 files
let int_of_string_opt text=emit "integer"[text];Stdlib.int_of_string_opt text
let int_value opts key ~default=match Cmd.value opts key with None->default|Some text->Option.value(int_of_string_opt(String.trim text))~default
module P=struct
 include Textutil_core
 let split_keep_last sep text=emit "split_lines"[String.make 1 sep;text];Textutil_core.split_keep_last sep text
 let uniq_text native c d all u sep lines=emit "uniq"[];Textutil_core.uniq_text native c d all u sep lines
 let cut_text native fields suppress complement ranges delimiter output sep text=emit "cut"[];Textutil_core.cut_text native fields suppress complement ranges delimiter output sep text
 let tr_set text=emit "set"[text];Textutil_core.tr_set text
 let tr_text delete squeeze complement truncate first second text=emit "tr"[];Textutil_core.tr_text delete squeeze complement truncate first second text
 let paste_text serial delimiters columns=emit "paste"[];Textutil_core.paste_text serial delimiters columns
 let comm_text compare a b c delimiter x y=emit "comm"[];Textutil_core.comm_text compare a b c delimiter x y
 let cmp_difference native x y=emit "difference"[x;y];Textutil_core.cmp_difference native x y
end
module A=struct
 include Textutil_core_adapter
 let parse_list text=emit "ranges"[text];Textutil_core_adapter.parse_list text
 let uniq_key ~icase ~skip_fields ~skip_chars ~width text=emit "key"[text];Textutil_core_adapter.uniq_key ~icase ~skip_fields ~skip_chars ~width text
end
module String=struct
 include String
 let split_on_char sep text=emit "split_char"[String.make 1 sep;text];String.split_on_char sep text
 let sub text start count=emit "substring"[text;string_of_int start;string_of_int count];String.sub text start count
 let fold_left f count text=emit "cursor"[text];String.fold_left f count text
end
module Stubs=struct include Stubs let unescape text=emit "unescape"[text];Stubs.unescape text end
let delimiter_bytes text=emit "delimiters"[text];List.map(String.make 1)(List.of_seq(String.to_seq text))
let difference_report a b byte line=emit "difference_report"[a;b;string_of_int byte;string_of_int line];Printf.sprintf "%s %s differ: byte %d, line %d\n"a b byte line
let eof_report name count line=emit "eof_report"[name;string_of_int count;string_of_int line];Printf.sprintf "cmp: EOF on %s after byte %d, line %d\n"name count line
let split_keep_last=P.split_keep_last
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

let paste ctx args =
  match getopt [ ([ "d"; "delimiters" ], Req); ([ "s"; "serial" ], No); ([ "z"; "zero-terminated" ], No) ] args with
  | Error e -> usage ctx "paste" e 1
  | Ok (opts, files) ->
      let delims = match value opts "d" with Some d -> (match Stubs.unescape (String.concat "\000" (String.split_on_char '\000' (if d = "\\0" then "" else d))) with "" -> [ "" ] | u -> delimiter_bytes u) | None -> [ "\t" ] in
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

let cmp ctx args =
  match getopt [ ([ "s"; "quiet"; "silent" ], No); ([ "l"; "verbose" ], No); ([ "b"; "print-bytes" ], No); ([ "n"; "bytes" ], Req); ([ "i"; "ignore-initial" ], Req) ] args with
  | Error e -> usage ctx "cmp" e 2
  | Ok (opts, [ a; b ]) -> (
      read_path ctx a >>= fun ra -> read_path ctx b >>= fun rb ->
      match (ra, rb) with
      | Ok x, Ok y ->
          let n = min (String.length x) (String.length y) in
          (match P.cmp_difference A.native x y with
          | Some (i, line) -> if has opts "s" then Lwt.return 1 else ctx.out (difference_report a b (i + 1) line) >|= fun () -> 1
          | None ->
              if String.length x = String.length y then Lwt.return 0
              else
                let short = if String.length x < String.length y then a else b in
                let lines = String.fold_left (fun acc c -> if c = '\n' then acc + 1 else acc) 0 (String.sub x 0 n) in
                if has opts "s" then Lwt.return 1 else ctx.err (eof_report short n (lines + if n > 0 && x.[n - 1] <> '\n' then 1 else 0)) >|= fun () -> 1)
      | Error e, _ -> usage ctx "cmp" (a ^ ": " ^ e) 2
      | _, Error e -> usage ctx "cmp" (b ^ ": " ^ e) 2)
  | Ok (_, [ a ]) -> usage ctx "cmp" ("missing operand after '" ^ a ^ "'") 2
  | Ok _ -> usage ctx "cmp" "missing operand" 2
