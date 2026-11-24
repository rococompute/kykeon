(* Text and file utilities for the dummy shell, following GNU coreutils 9 /
   diffutils 3.10: cat head tail wc sort uniq cut tr seq tac rev paste comm
   diff cmp mktemp md5sum/sha*sum/b2sum date. *)

open Lwt.Infix
open Cmd

module P = Textutil_core
module A = Textutil_core_native
module S = Textutil_sort
module SA = Textutil_sort_native
module D = Textutil_diff
let days, (months_long, (_, (_, (strftime, (parse_date, date_options))))) =
  Textutil_date_native.commands
module SQ = Textutil_seq
let seq_native = SQ.native_with SQ.native_render_user
module MT = Textutil_mktemp
module CS = Textutil_checksum
module DC = Textutil_diff_command
module SC = Textutil_sort_command_native
module ST = Textutil_stream_command_native
module TC = Textutil_transform_command
module O = Textutil_options

(* inputs: operands or stdin; "-" is stdin *)
let read_inputs = SC.read_inputs

let split_keep_last = P.split_keep_last
let join_lines ~sep ~final lines = P.join_lines sep final lines

(* Canonical checked leaves: tables, names, callbacks and parsed handles are
   passed without enum/list/context rebuilding. Source chooses each route. *)
let frontend_native = {
 Textutil_frontend.api={
  Textutil_frontend.api_names=Textutil_frontend_catalog.names_with O.head_name O.checksum_name;
  api_codes=Textutil_frontend_catalog.public_codes;
  api_tables=Textutil_frontend_catalog.public_tables;
  api_runners={Textutil_frontend.runner_cat=ST.run_cat;runner_head=(fun tail ctx opts files->ST.run_head ctx tail opts files);runner_wc=ST.run_wc;runner_sort=SC.run;
   runner_uniq=(fun ctx opts operands->TC.run TC.native ctx Textutil_transform_command.Uniq opts operands);
   runner_cut=(fun ctx opts operands->TC.run TC.native ctx Textutil_transform_command.Cut opts operands);
   runner_tr=(fun ctx opts operands->TC.run TC.native ctx Textutil_transform_command.Tr opts operands);
   runner_paste=(fun ctx opts operands->TC.run TC.native ctx Textutil_transform_command.Paste opts operands);
   runner_comm=(fun ctx opts operands->TC.run TC.native ctx Textutil_transform_command.Comm opts operands);
   runner_diff=(fun formatter ctx opts operands->DC.native_run ctx formatter opts operands);
   runner_cmp=(fun ctx opts operands->TC.run TC.native ctx Textutil_transform_command.Cmp opts operands);runner_mktemp=(snd MT.native_services);
   runner_checksum=(fun algorithm ctx opts files->CS.run_native ctx algorithm opts files)};
  tac_text=P.tac_text;reverse_text=P.reverse_text;strftime};
 getopt=(fun table args->getopt ?numeric:table.Textutil_options.numeric table.Textutil_options.options args);
 head_arguments=ST.head_arguments;diff_arguments=Textutil_diff_command.rewrite_arguments;
 invoke=(fun runner ctx opts operands->runner ctx opts operands);usage;diff_error=DC.native_error;sequence=SQ.run_with seq_native;
 date_options=(fun ctx args->date_options ~clock:(fun()-> !Vfs.now())
  ~reference:(fun path->Option.map(fun node->node.Vfs.mtime)(Vfs.lookup ~cwd:ctx.cwd path))args);
 inputs=read_inputs;output=(fun ctx text->ctx.out text);
}

(* ---------- sort ---------- *)

type key = Soma_owned_db8535382f44312f5bad023360b8d1c1c7be03b45debee34ac1bfb17d1a5e7e7.t = { f1 : int; c1 : int; f2 : int option; c2 : int; kopts : string }
let parse_key = SA.parse_key
let is_blank = P.blank
let fields = SA.fields
let key_text = SA.key_text
let leading_number = SA.leading_number
let human = SA.human
let version_compare = SA.version_compare
let compare_by = SA.compare_by

(* ---------- uniq ---------- *)

(* ---------- cut ---------- *)

let parse_list spec =
  Result.map (fun ranges k -> P.range_pick ranges k) (A.parse_list spec)

(* ---------- tr ---------- *)

let tr_set = P.tr_set

(* ---------- diff ---------- *)

type edit = D.edit = Keep of int * int | Del of int | Ins of int
let myers = D.myers

let blocks = D.native_blocks

let iso_time = Textutil_timestamp.iso_time

type dfile = Soma_owned_a852fd965247713d503d7c9a0bcb8bd12b9edbb513a4f058e06dde128550e901.t = { label : string; lines : string array; missing_nl : bool; time : float }
let range_u = D.native_range_u
let range_n = D.native_range_n
let format_unified ~context a b bl = Textutil_diff_format.format_unified iso_time context a b bl
let format_normal = Textutil_diff_format.format_normal

let diff_spec =
  O.native_tables.diff_table.options

(* The public options list is captured at module initialization. *)
let diff_frontend =
 let numeric=O.diff_numeric_for O.native_tables.diff_table in
 {frontend_native with Textutil_frontend.getopt=(fun _ args->getopt ?numeric:(numeric ()) diff_spec args)}

(* ---------- mktemp ---------- *)

let rng = fst MT.native_services

(* ---------- checksums ---------- *)

let digest = CS.digest

let ((cat, head_tail_with),
     ((wc, (sort, (uniq, cut))),
      ((tr, (seq, (tac, rev))),
       ((paste, (comm, diff)),
        (cmp, (mktemp, (checksum, date))))))) =
  Textutil_frontend.public_commands frontend_native diff_frontend iso_time

let head_tail ~tail ctx args = head_tail_with tail ctx args
