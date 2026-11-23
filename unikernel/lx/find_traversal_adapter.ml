(* Native VFS storage/observations and the exact Lwt combinators requested by policy. *)
module P=Find_traversal
let intrinsics ~cwd ~follow ~maxdepth ~mindepth ~depth_first ~is_quit : (Find_format_adapter.entry,Vfs.node,exn)P.intrinsics={
 P.native_follow=(fun()-> !follow);native_depth_first=(fun()-> !depth_first);
 native_mindepth=(fun()-> !mindepth);native_maxdepth=(fun()-> !maxdepth);
 native_is_link=(fun node->match node.Vfs.kind with Symlink _->true|_->false);
 native_is_directory=(fun node->match node.Vfs.kind with Dir _->true|_->false);
 native_try_resolve=(fun follow path->try Some(fst(Vfs.resolve ~follow ~cwd path))with Vfs.Err _->None);
 native_resolve=(fun path->fst(Vfs.resolve ~cwd path));
 native_entry=(fun start display rel node lnode depth->{Find_format_adapter.start;display;rel;node;lnode;depth;pruned=false});
 native_node=(fun e->e.Find_format_adapter.node);native_depth=(fun e->e.Find_format_adapter.depth);
 native_start=(fun e->e.Find_format_adapter.start);native_display=(fun e->e.Find_format_adapter.display);
 native_relative=(fun e->e.Find_format_adapter.rel);native_pruned=(fun e->e.Find_format_adapter.pruned);
 native_seen=List.memq;native_children=Cmd.sorted_entries;native_join=Cmd.join;native_quit=is_quit
}
let run_with native ~evaluate ~flush ~report ~set_failed initial=
 let rec loop work=match P.step native work with
 |P.More next->loop next|P.Complete->Lwt.return_unit
 |P.Bind(first,next)->Lwt.bind(loop first)(fun()->loop(next()))
 |P.Map_evaluate entry->Lwt.map ignore(evaluate entry)
 |P.Iterate_paths(paths,next)->Lwt_list.iter_s(fun path->loop(next path))paths
 |P.Iterate_children(children,next)->Lwt_list.iter_s(fun child->loop(next child))children
 |P.Catch(body,handler)->Lwt.catch(fun()->loop body)(fun error->loop(handler error))
 |P.Fail error->Lwt.fail error|P.Flush_now->flush()|P.Report_now message->report message
 |P.Set_failed next->set_failed();loop next
 in loop initial
let traverse ~cwd ~follow ~maxdepth ~mindepth ~depth_first ~is_quit ~evaluate ~flush ~report ~status paths=
 run_with(intrinsics ~cwd ~follow ~maxdepth ~mindepth ~depth_first ~is_quit)
  ~evaluate ~flush ~report ~set_failed:(fun()->status:=1)(P.Traverse paths)
