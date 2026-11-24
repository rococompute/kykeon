(* Test-only compatibility names for generated Soma entry points. *)
(* Native VFS/Lwt/array primitives and bridges to checked Myers/formatting. *)
open Lwt.Infix
module P=Textutil_diff_command
module D=Textutil_diff_adapter
let view=P.native_view
let policy_block=P.native_policy_block
let native_block=P.native_block
let make_file=P.native_make_file
let file_lines=P.native_file_lines
let line_fields=P.native_line_fields Array.length
let map_policy_blocks=P.native_map_policy_blocks
let map_native_blocks=P.native_map_native_blocks
let unified_native iso_time context a b blocks=D.format_unified iso_time ~context a b blocks
let changes=P.native_changes
let blank=P.native_blank
let render=P.native_render

type ('time,'node,'file) operations=('time,'node,'file)P.RuntimeBindings.operations={
 lookup:string->'node P.node_view option;resolve:string->'node P.node_view option;
 entries:'node->string list;sort_unique:string list->string list;basename:string->string;
 stdin:unit->string Lwt.t;clock:unit->'time;read:'node->string Lwt.t;mtime:'node->'time;builtin:string->string;
 make_file:string->string list->bool->'time->'file;
 changes:P.key_options->'file->'file->P.change_block list;blank:'file->int->int->bool;
 render:bool->int->'file->'file->P.change_block list->string;
 out:string->unit Lwt.t;error:string->unit Lwt.t;
}
let mapped_load=P.native_mapped_load
let run_action_with=P.native_run_action_with
let run_with=P.native_run_with
let options=P.native_options
let operations=P.native_operations
let run=P.native_run
let error=P.native_error
