(* Native storage/VFS/formatting/I/O primitives and checked action interpreters. *)
module P=Find_action
type batch=string list ref
type state={ctx:Cmd.ctx;follow:bool ref;maxdepth:int option ref;mindepth:int ref;depth_first:bool ref;regex_bre:bool ref;
 has_action:bool ref;status:int ref;batches:(string list*batch)list ref;output:Buffer.t;quit:exn}
let create ctx follow quit=
 let seed=P.initial in
 {ctx;follow=ref follow;maxdepth=ref seed.P.initial_maxdepth;mindepth=ref seed.P.initial_mindepth;
 depth_first=ref seed.P.initial_depth_first;regex_bre=ref seed.P.initial_regex_bre;has_action=ref seed.P.initial_has_action;
 status=ref seed.P.initial_status;batches=ref[];output=Buffer.create seed.P.initial_buffer_size;quit}
let flush state=
 let text=Buffer.contents state.output in Buffer.clear state.output;
 match P.flush_text text with None->Lwt.return_unit|Some text->state.ctx.out text
let lookup state path=try Some(fst(Vfs.resolve ~cwd:state.ctx.cwd path))with Vfs.Err _->None
let argument next failure name=match P.required_argument name(next())with P.Inl text->text|P.Inr message->raise(failure message)
let primary_token next failure=match P.primary_token(next())with P.Inl token->token|P.Inr message->raise(failure message)
let compile_with ~set_action ~set_depth ~argument ~next ~add_batch token=
 let rec loop work=match P.compile_step work with
 |P.C_more next->loop next|P.C_done op->Ok op|P.C_error message->Error message
 |P.C_set_action next->set_action();loop next|P.C_set_depth next->set_depth();loop next
 |P.C_argument(name,k)->loop(k(argument name))|P.C_next k->loop(k(next()))
 |P.C_add_batch(base,k)->loop(k(add_batch base))in loop(P.Compile token)
let compilation state ~argument ~next token=compile_with ~set_action:(fun()->state.has_action:=true)
 ~set_depth:(fun()->state.depth_first:=true) ~argument ~next
 ~add_batch:(fun base->let handle=ref[]in state.batches:=(base,handle):: !(state.batches);handle)token
let intrinsics state : (Find_format_adapter.entry,Vfs.node,batch)P.execution_intrinsics={
 P.native_display=(fun e->e.Find_format_adapter.display);native_basename=Filename.basename;native_dirname=Filename.dirname;
 checked_replace=Find_xargs_adapter.replace_all;checked_printf=Find_format_adapter.printf_directive;
 checked_link_permissions=(fun e->Find_format_adapter.perm_string e.Find_format_adapter.lnode);
 checked_ls_time=(fun e->Find_format_adapter.ls_time e.Find_format_adapter.node.mtime);
 native_link_target=(fun e->match e.Find_format_adapter.lnode.kind with Symlink target->Some target|_->None);
 native_size=(fun e->Vfs.size e.Find_format_adapter.node);native_links=(fun e->e.Find_format_adapter.node.nlink);native_ino=(fun e->e.Find_format_adapter.node.ino);
 native_render_ls=(Printf.sprintf "%9d %6d %s %3d agent agent %8d %s %s%s\n");
 native_parent=(fun path->try Some(Vfs.parent ~cwd:state.ctx.cwd path)with Vfs.Err _->None);
 native_link_directory=(fun e->match e.Find_format_adapter.lnode.kind with Dir _->true|_->false);
 native_link_directory_size=(fun e->match e.Find_format_adapter.lnode.kind with Dir h->Hashtbl.length h|_->0);
 native_batch_values=(fun handle-> !handle)
}
let evaluate_with native ~append ~prune ~quit ~set_failed ~report ~remove ~set_batch ~flush ~run op entry=
 let rec loop work=match P.execution_step native work with
 |P.E_return value->Lwt.return value|P.E_append text->append text;Lwt.return true
 |P.E_prune entry->prune entry;Lwt.return true|P.E_quit->Lwt.fail quit
 |P.E_set_failed next->set_failed();loop next|P.E_report_false message->Lwt.map(fun()->false)(report message)
 |P.E_remove(parent,name)->remove parent name;Lwt.return true|P.E_set_batch(handle,values)->set_batch handle values;Lwt.return true
 |P.E_flush next->Lwt.bind(flush())(fun()->loop next)|P.E_run argv->Lwt.map P.command_ok(run argv)
 in loop(P.Evaluate(op,entry))
let evaluate state=evaluate_with(intrinsics state) ~append:(Buffer.add_string state.output)
 ~prune:(fun entry->entry.Find_format_adapter.pruned<-true) ~quit:state.quit ~set_failed:(fun()->state.status:=1)
 ~report:state.ctx.err ~remove:(fun parent name->Hashtbl.remove(Vfs.entries parent)name)
 ~set_batch:(fun handle values->handle:=values) ~flush:(fun()->flush state)
 ~run:(fun argv->state.ctx.run argv ~stdin:Cmd.no_input ~out:state.ctx.out)
let finish_with native ~flush ~batches ~run ~set_failed ~status=
 Lwt.bind(flush())(fun()->Lwt.map(fun()->status())(Lwt_list.iter_s(fun(base,handle)->match P.batch_step native base handle with
 |P.Batch_skip->Lwt.return_unit|P.Batch_run argv->Lwt.map(fun rc->match P.batch_result rc with P.Keep_status->()|P.Fail_status->set_failed())(run argv))(P.finish_order(batches()))))
let finish state=finish_with(intrinsics state) ~flush:(fun()->flush state) ~batches:(fun()-> !(state.batches))
 ~run:(fun argv->state.ctx.run argv ~stdin:Cmd.no_input ~out:state.ctx.out) ~set_failed:(fun()->state.status:=1) ~status:(fun()-> !(state.status))
