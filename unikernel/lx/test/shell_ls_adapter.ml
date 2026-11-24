(* Native handles, snapshots, sorting and scalar renderers. Selection, row
   composition, traversal phases and output scopes are checked Source policy. *)
open Lwt.Infix
module P=Shell_ls
let observations ~permissions ~time={
 P.view=(fun (node:Vfs.node)->match node.kind with Vfs.Dir _->P.Directory|Vfs.Symlink target->P.Link target|Vfs.Chr _->P.Character|Vfs.File _->P.Ordinary|Vfs.Builtin _->P.Builtin);
 mode=(fun node->node.Vfs.mode);nlink=(fun node->node.Vfs.nlink);size=Vfs.size;mtime=(fun node->node.Vfs.mtime);
 permissions;time;render_size=(fun style amount->match style with P.Size_decimal->string_of_int amount|P.Size_kilo->Printf.sprintf "%.1fK"(float_of_int amount/.1024.)|P.Size_mega->Printf.sprintf "%.1fM"(float_of_int amount/.1048576.));
 decimal=string_of_int;pad_size=(Printf.sprintf "%5s");first=(fun text->text.[0]);
 entries=Cmd.sorted_entries;stable_sort=List.stable_sort;compare_time=compare;compare_size=compare;join=Cmd.join;
}
type ('n,'f,'h) runtime={native:('n,'f)P.observations;stdout:string->unit Lwt.t;stderr:string->unit Lwt.t;
 make_first:bool->'h;get_first:'h->bool;put_first:'h->bool->unit}
let rec show runtime=function
 |P.Show_done->Lwt.return_unit
 |P.Show_listing(state,headers,first,(display,node))->
  let text,children=P.listing runtime.native state display node in
  show runtime(P.show_ready state headers first display text children)
 |P.Show_get_first(handle,next)->let value=runtime.get_first handle in show runtime(next value)
 |P.Show_put_first(handle,value,next)->runtime.put_first handle value;show runtime(next())
 |P.Show_output(text,next)->runtime.stdout text >>=fun()->show runtime next
 |P.Show_after_output(state,headers,first,children)->show runtime(P.after_show state headers first children)
 |P.Show_iter(state,headers,first,values)->Lwt_list.iter_s(fun value->show runtime(P.show_start state headers first value))values
let rec execute runtime=function
 |P.Run_errors data->
  Lwt_list.iter_s(fun(path,_)->runtime.stderr(P.missing_message path))data.P.setup_missing >>=fun()->execute runtime(P.Run_files data)
 |P.Run_files data->execute runtime(P.files_start runtime.native data)
 |P.Run_output_files(text,data)->runtime.stdout text >>=fun()->execute runtime(P.Run_after_files data)
 |P.Run_after_files data->execute runtime(P.after_files data)
 |P.Run_make_first(value,next)->let handle=runtime.make_first value in execute runtime(next handle)
 |P.Run_directories(state,headers,first,values,missing)->
  Lwt_list.iter_s(fun value->show runtime(P.show_start state headers first value))values >|=fun()->P.finish missing
let finish_setup runtime state paths resolved=
 let data=P.prepare_resolved runtime.native state paths resolved in execute runtime(P.start data)
let run runtime ~resolve ~is_vfs_error args=
 let state,paths=P.parse_options args in
 let found path=match resolve path with node->Some node|exception error when is_vfs_error error->None in
 let resolved=P.resolve_go found paths[]in
 (* No resolver/io capability is needed after the eager resolution pass. *)
 finish_setup runtime state paths resolved
