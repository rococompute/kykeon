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
module TC = Textutil_transform_command_adapter
module O = Textutil_options_adapter

(* inputs: operands or stdin; "-" is stdin *)
let read_inputs = SC.read_inputs

let split_keep_last = P.split_keep_last
let join_lines ~sep ~final lines = P.join_lines sep final lines

(* ---------- cat ---------- *)

let cat ctx args =
  match getopt ?numeric:O.cat.numeric O.cat.options args with
  | Error e -> usage ctx O.cat_name e O.default_error
  | Ok (opts, files) ->
      ST.run_cat ctx opts files

(* ---------- head / tail ---------- *)

let head_tail ~tail ctx args =
  let name = O.head_name tail in
  (* tail +N and -N obsolete forms *)
  let args = ST.head_arguments tail args in
  match getopt ?numeric:O.head_tail.numeric O.head_tail.options args with
  | Error e -> usage ctx name e O.default_error
  | Ok (opts, files) -> ST.run_head ctx tail opts files

(* ---------- wc ---------- *)

let wc ctx args =
  match getopt ?numeric:O.wc.numeric O.wc.options args with
  | Error e -> usage ctx O.wc_name e O.default_error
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
    O.sort.options
  in
  match getopt ?numeric:O.sort.numeric spec args with
  | Error e -> usage ctx O.sort_name e O.sort_error
  | Ok (opts, files) -> SC.run ctx opts files

(* ---------- uniq ---------- *)

let uniq ctx args =
  match getopt ?numeric:O.uniq.numeric O.uniq.options args with
  | Error e -> usage ctx O.uniq_name e O.default_error
  | Ok (opts, operands) -> TC.run ctx Textutil_transform_command.Uniq opts operands

(* ---------- cut ---------- *)

let parse_list spec =
  Result.map (fun ranges k -> P.range_pick ranges k) (A.parse_list spec)

let cut ctx args =
  match getopt ?numeric:O.cut.numeric O.cut.options args with
  | Error e -> usage ctx O.cut_name e O.default_error
  | Ok (opts, files) -> TC.run ctx Textutil_transform_command.Cut opts files

(* ---------- tr ---------- *)

let tr_set = P.tr_set

let tr ctx args =
  match getopt ?numeric:O.tr.numeric O.tr.options args with
  | Error e -> usage ctx O.tr_name e O.default_error
  | Ok (opts, sets) -> TC.run ctx Textutil_transform_command.Tr opts sets

(* ---------- seq ---------- *)

let seq ctx args =
  match SQ.run args with
  | Error error -> usage ctx O.seq_name error O.default_error
  | Ok text -> ctx.out text >|= fun () -> O.success

(* ---------- tac / rev / paste / comm ---------- *)

let tac ctx files =
  read_inputs ctx O.tac_name files (fun _ s -> ctx.out (P.tac_text s) >|= fun () -> O.success)

let rev ctx files =
  read_inputs ctx O.rev_name files (fun _ s -> ctx.out (P.reverse_text s) >|= fun () -> O.success)

let paste ctx args =
  match getopt ?numeric:O.paste.numeric O.paste.options args with
  | Error e -> usage ctx O.paste_name e O.default_error
  | Ok (opts, files) -> TC.run ctx Textutil_transform_command.Paste opts files

let comm ctx args =
  match getopt ?numeric:O.comm.numeric O.comm.options args with
  | Error e -> usage ctx O.comm_name e O.default_error
  | Ok (opts, operands) -> TC.run ctx Textutil_transform_command.Comm opts operands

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
  O.diff.options

let diff ctx args =
  match getopt ?numeric:O.diff.numeric diff_spec (Textutil_diff_command.rewrite_arguments args) with
  | Error error -> DC.error ctx iso_time error
  | Ok (opts, operands) -> DC.run ctx iso_time opts operands

let cmp ctx args =
  match getopt ?numeric:O.cmp.numeric O.cmp.options args with
  | Error e -> usage ctx O.cmp_name e O.cmp_error
  | Ok (opts, operands) -> TC.run ctx Textutil_transform_command.Cmp opts operands

(* ---------- mktemp ---------- *)

let rng = MT.rng

let mktemp ctx args =
  match getopt ?numeric:O.mktemp.numeric O.mktemp.options args with
  | Error e -> usage ctx O.mktemp_name e O.default_error
  | Ok (opts, operands) -> MT.run ctx opts operands

(* ---------- checksums ---------- *)

let digest = CS.digest

let checksum algo ctx args =
  let name = O.checksum_name algo in
  match getopt ?numeric:O.checksum.numeric O.checksum.options args with
  | Error e -> usage ctx name e O.default_error
  | Ok (opts, files) -> CS.run ctx algo opts files

(* ---------- date ---------- *)

let days = DT.days
let months_long = DT.months_long
let strftime = DT.strftime
let parse_date = DT.parse_date
let date ctx args =
  match DT.options ~clock:(fun () -> !Vfs.now ())
      ~reference:(fun path -> Option.map (fun n -> n.Vfs.mtime) (Vfs.lookup ~cwd:ctx.cwd path)) args with
  | Error error -> usage ctx O.date_name error O.default_error
  | Ok (format, time) -> ctx.out (strftime format time ^ "\n") >|= fun () -> O.success
