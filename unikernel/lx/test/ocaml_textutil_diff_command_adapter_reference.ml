(* Native VFS/Lwt/array primitives and bridges to checked Myers/formatting. *)
open Lwt.Infix
module P=Textutil_diff_command
module D=Textutil_diff_adapter
let view node={P.node_handle=node;kind=(match node.Vfs.kind with Vfs.Dir _->P.Node_directory|Vfs.Chr _->P.Node_character|Vfs.Builtin name->P.Node_builtin name|_->P.Node_regular)}
let policy_block(os,ol,ns,nl)={P.old_start=os;old_count=ol;new_start=ns;new_count=nl}
let native_block b=b.P.old_start,b.old_count,b.new_start,b.new_count
let make_file label lines missing time : D.dfile={D.label;lines=Array.of_list lines;missing_nl=missing;time}
let file_lines (file:D.dfile)=file.lines
(* Projection argument shape preserves native/bytecode scheduling of the
   immutable missing_nl load around Array.length, including live file aliases. *)
let line_fields options (file:D.dfile) index line=
 P.comparison_key options (P.is_last index (Array.length file.lines)) file.missing_nl line
let map_policy_blocks blocks=List.map policy_block blocks
let map_native_blocks blocks=List.map native_block blocks
let unified_native iso_time context a b blocks=D.format_unified iso_time ~context a b blocks
let changes options a b=
 P.prepare_changes file_lines line_fields Array.mapi D.myers D.blocks map_policy_blocks options a b
let blank file start count=P.prepare_blank file_lines Array.sub Array.for_all file start count
let render iso_time unified context a b blocks=
 P.prepare_render map_native_blocks unified_native D.format_normal iso_time unified context a b blocks

type ('time,'node,'file) operations={
 lookup:string->'node P.node_view option;resolve:string->'node P.node_view option;
 entries:'node->string list;sort_unique:string list->string list;basename:string->string;
 stdin:unit->string Lwt.t;clock:unit->'time;read:'node->string Lwt.t;mtime:'node->'time;builtin:string->string;
 make_file:string->string list->bool->'time->'file;
 changes:P.key_options->'file->'file->P.change_block list;blank:'file->int->int->bool;
 render:bool->int->'file->'file->P.change_block list->string;
 out:string->unit Lwt.t;error:string->unit Lwt.t;
}
let rec mapped_load ops = function
 |P.Map_loaded(result,next)->result,next
 |P.Map_clock next->mapped_load ops(next(ops.clock()))
 |P.Map_time(node,next)->mapped_load ops(next(ops.mtime node))
let run_action_with zero_time ops action=
 let rec loop=function
 |P.Command_done status->Lwt.return(`Done status)
 |P.Command_out(text,next)->ops.out text >>=fun()->loop next
 |P.Command_error(text,next)->ops.error text >>=fun()->loop next
 |P.Command_lookup(path,next)->loop(next(ops.lookup path))
 |P.Command_resolve(path,next)->loop(next(ops.resolve path))
 |P.Command_entries(node,next)->loop(next(ops.entries node))
 |P.Command_sort_unique(names,next)->loop(next(ops.sort_unique names))
 |P.Command_basename(path,next)->loop(next(ops.basename path))
 |P.Command_stdin next->(ops.stdin() >|=fun text->mapped_load ops(next text)) >>=fun(result,next)->loop(next result)
 |P.Command_clock next->loop(next(ops.clock()))
 |P.Command_read(node,next)->(ops.read node >|=fun text->mapped_load ops(next text)) >>=fun(result,next)->loop(next result)
 |P.Command_time(node,next)->loop(next(ops.mtime node))
 |P.Command_builtin(name,next)->loop(next(ops.builtin name))
 |P.Command_loaded(result,next)->Lwt.return result >>=fun result->loop(next result)
 |P.Command_barrier next->Lwt.return(`Continue next)
 |P.Command_iteration next->(Lwt.apply(fun()->loop(next()))() >>=function
   |`Done status->Lwt.return(`Done status)|`Continue next->loop next)
 |P.Command_make_file(label,lines,missing,time,next)->loop(next(ops.make_file label lines missing time))
 |P.Command_changes(options,a,b,next)->loop(next(ops.changes options a b))
 |P.Command_blank(file,start,count,next)->loop(next(ops.blank file start count))
 |P.Command_render(unified,context,a,b,blocks,next)->loop(next(ops.render unified context a b blocks))
 |phase->loop(P.command_step zero_time phase)
 in
 let rec resume action=loop action >>=function
  |`Done status->Lwt.return status|`Continue next->resume next
 in resume action
let run_with zero_time ops options operands=run_action_with zero_time ops(P.command_start options operands)
(* Keep each key at its original native literal site, including the two
   separate U roles. Source owns the call order, defaults and boolean policy. *)
let option_native = {
 P.opt_u=(fun opts->Cmd.has opts "u");opt_U=(fun opts->Cmd.has opts "U");
 opt_context=(fun opts default->Cmd.int_value opts "U"~default);
 opt_q=(fun opts->Cmd.has opts "q");opt_s=(fun opts->Cmd.has opts "s");
 opt_r=(fun opts->Cmd.has opts "r");opt_N=(fun opts->Cmd.has opts "N");
 opt_B=(fun opts->Cmd.has opts "B");opt_labels=(fun opts->Cmd.values opts "label");
 opt_strip_cr=(fun opts->Cmd.has opts "strip-trailing-cr");opt_i=(fun opts->Cmd.has opts "i");
 opt_w=(fun opts->Cmd.has opts "w");opt_b=(fun opts->Cmd.has opts "b");opt_Z=(fun opts->Cmd.has opts "Z");
 opt_keys=(fun opts->List.map fst opts);opt_version=(fun opts->Cmd.has opts "version");
 opt_y=(fun opts->Cmd.has opts "y");opt_e=(fun opts->Cmd.has opts "e");
 opt_c=(fun opts->Cmd.has opts "c");opt_C=(fun opts->Cmd.has opts "C");
}
let options opts = P.prepare_options option_native opts
let operations ctx iso_time={
 lookup=(fun path->Option.map view(Vfs.lookup ~cwd:ctx.Cmd.cwd path));
 resolve=(fun path->match Vfs.resolve ~cwd:ctx.cwd path with node,_->Some(view node)|exception Vfs.Err _->None);
 entries=(fun node->List.map fst(Cmd.sorted_entries node));sort_unique=List.sort_uniq compare;basename=Filename.basename;
 stdin=ctx.stdin;clock=(fun()-> !Vfs.now());read=Vfs.read_string;mtime=(fun node->node.Vfs.mtime);builtin=Cmd.builtin_image;
 make_file;changes;blank;render=render iso_time;out=ctx.out;error=ctx.err;
}
let run ctx iso_time opts operands=run_with 0.(operations ctx iso_time)(options opts)operands
let error ctx iso_time message=run_action_with 0.(operations ctx iso_time)(P.getopt_error message)
