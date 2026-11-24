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
module DT = Textutil_date_adapter
module SQ = Textutil_seq_adapter
module MT = Textutil_mktemp_adapter
module CS = Textutil_checksum_adapter
module DC = Textutil_diff_command
module SC = Textutil_sort_command_adapter
module ST = Textutil_stream_command_adapter
module TC = Textutil_transform_command_adapter
module O = Textutil_options_adapter

(* inputs: operands or stdin; "-" is stdin *)
let read_inputs = SC.read_inputs

let split_keep_last = P.split_keep_last
let join_lines ~sep ~final lines = P.join_lines sep final lines

(* Canonical checked leaves: tables, names, callbacks and parsed handles are
   passed without enum/list/context rebuilding. Source chooses each route. *)
let frontend_native = {
 Textutil_frontend_adapter.api={
  Textutil_frontend.api_names={
   Textutil_frontend.name_cat=O.cat_name;name_wc=O.wc_name;name_sort=O.sort_name;name_uniq=O.uniq_name;name_cut=O.cut_name;name_tr=O.tr_name;
   name_seq=O.seq_name;name_tac=O.tac_name;name_rev=O.rev_name;name_paste=O.paste_name;name_comm=O.comm_name;name_cmp=O.cmp_name;name_mktemp=O.mktemp_name;name_date=O.date_name;
   name_head=O.head_name;name_checksum=O.checksum_name};
  api_codes={Textutil_frontend.default_error=O.default_error;sort_error=O.sort_error;cmp_error=O.cmp_error;success=O.success};
  api_tables={Textutil_frontend.table_cat=O.cat;table_head=O.head_tail;table_wc=O.wc;table_sort=O.sort;table_uniq=O.uniq;table_cut=O.cut;table_tr=O.tr;
   table_paste=O.paste;table_comm=O.comm;table_diff=O.diff;table_cmp=O.cmp;table_mktemp=O.mktemp;table_checksum=O.checksum};
  api_runners={Textutil_frontend.runner_cat=ST.run_cat;runner_head=(fun tail ctx opts files->ST.run_head ctx tail opts files);runner_wc=ST.run_wc;runner_sort=SC.run;
   runner_uniq=(fun ctx opts operands->TC.run ctx Textutil_transform_command.Uniq opts operands);
   runner_cut=(fun ctx opts operands->TC.run ctx Textutil_transform_command.Cut opts operands);
   runner_tr=(fun ctx opts operands->TC.run ctx Textutil_transform_command.Tr opts operands);
   runner_paste=(fun ctx opts operands->TC.run ctx Textutil_transform_command.Paste opts operands);
   runner_comm=(fun ctx opts operands->TC.run ctx Textutil_transform_command.Comm opts operands);
   runner_diff=(fun formatter ctx opts operands->DC.native_run ctx formatter opts operands);
   runner_cmp=(fun ctx opts operands->TC.run ctx Textutil_transform_command.Cmp opts operands);runner_mktemp=MT.run;
   runner_checksum=(fun algorithm ctx opts files->CS.run ctx algorithm opts files)};
  tac_text=P.tac_text;reverse_text=P.reverse_text;strftime=DT.strftime};
 getopt=(fun table args->getopt ?numeric:table.Textutil_options.numeric table.Textutil_options.options args);
 head_arguments=ST.head_arguments;diff_arguments=Textutil_diff_command.rewrite_arguments;
 invoke=(fun runner ctx opts operands->runner ctx opts operands);usage;diff_error=DC.native_error;sequence=SQ.run;
 date_options=(fun ctx args->DT.options ~clock:(fun()-> !Vfs.now())
  ~reference:(fun path->Option.map(fun node->node.Vfs.mtime)(Vfs.lookup ~cwd:ctx.cwd path))args);
 inputs=read_inputs;output=(fun ctx text->ctx.out text);
}

(* ---------- cat ---------- *)

let cat ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Cat ctx args

(* ---------- head / tail ---------- *)

let head_tail ~tail ctx args =
  Textutil_frontend_adapter.run frontend_native (Textutil_frontend.Head_tail tail) ctx args

(* ---------- wc ---------- *)

let wc ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Wc ctx args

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
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Sort ctx args

(* ---------- uniq ---------- *)

let uniq ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Uniq ctx args

(* ---------- cut ---------- *)

let parse_list spec =
  Result.map (fun ranges k -> P.range_pick ranges k) (A.parse_list spec)

let cut ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Cut ctx args

(* ---------- tr ---------- *)

let tr_set = P.tr_set

let tr ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Tr ctx args

(* ---------- seq ---------- *)

let seq ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Seq ctx args

(* ---------- tac / rev / paste / comm ---------- *)

let tac ctx files =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Tac ctx files

let rev ctx files =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Rev ctx files

let paste ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Paste ctx args

let comm ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Comm ctx args

(* ---------- diff ---------- *)

type edit = D.edit = Keep of int * int | Del of int | Ins of int
let myers = D.myers

let blocks = D.native_blocks

let iso_time t =
  let (y, mo, d), ((h, mi, s), _) = Findx.tm_of t in
  let frac = int_of_float ((t -. Float.of_int (int_of_float t)) *. 1e9) in
  Printf.sprintf "%04d-%02d-%02d %02d:%02d:%02d.%09d +0000" y mo d h mi s (max 0 frac)

type dfile = Soma_owned_a852fd965247713d503d7c9a0bcb8bd12b9edbb513a4f058e06dde128550e901.t = { label : string; lines : string array; missing_nl : bool; time : float }
let range_u = D.native_range_u
let range_n = D.native_range_n
let format_unified ~context a b bl = Textutil_diff_format.format_unified iso_time context a b bl
let format_normal = Textutil_diff_format.format_normal

let diff_spec =
  O.diff.options

(* The public options list is a module-load snapshot; numeric remains live. *)
let diff_frontend = {frontend_native with
 Textutil_frontend_adapter.getopt=(fun _ args->getopt ?numeric:O.diff.numeric diff_spec args)}
let diff ctx args =
  Textutil_frontend_adapter.run diff_frontend (Textutil_frontend.Diff iso_time) ctx args

let cmp ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Cmp ctx args

(* ---------- mktemp ---------- *)

let rng = MT.rng

let mktemp ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Mktemp ctx args

(* ---------- checksums ---------- *)

let digest = CS.digest

let checksum algo ctx args =
  Textutil_frontend_adapter.run frontend_native (Textutil_frontend.Checksum algo) ctx args

(* ---------- date ---------- *)

let days = DT.days
let months_long = DT.months_long
let strftime = DT.strftime
let parse_date = DT.parse_date
let date ctx args =
  Textutil_frontend_adapter.run frontend_native Textutil_frontend.Date ctx args
