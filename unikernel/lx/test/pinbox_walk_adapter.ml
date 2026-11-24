(* Native VFS handles and the original fold/apply and read/map boundaries. *)
module P=Pinbox_walk
type ('node,'entry) operations={
 lookup:string->string->'node P.node_kind;names:'node->string list;
 mode:'node->int;read:'node->string Lwt.t;
}
let run_with native ops failure directory relative before=
 let rec run=function
 |P.Walk_done entries->Lwt.return entries
 |P.Walk_bad message->raise(failure message)
 |P.Walk_lookup(cwd,path,next)->run(next(ops.lookup cwd path))
 |P.Walk_names(node,next)->run(next(ops.names node))
 |P.Walk_mode(node,next)->run(next(ops.mode node))
 |P.Walk_read_map(node,relative,mode,before)->
   let read=ops.read node in Lwt.map(fun data->P.read_result native node relative mode before data)read
 |P.Walk_fold(names,before,child)->Lwt_list.fold_left_s(fun before name->run(child before name))before names
 |action->run(P.step native action)
 in run(P.start directory relative before)
let native={P.native_sort=List.sort compare;
 native_entry=(fun path mode data->({Pinbox_archive.path;mode;data}:Pinbox_archive.entry))}
let operations={
 lookup=(fun cwd path->match Vfs.lookup ~follow:false ~cwd path with
  |None->P.Node_missing|Some({kind=File _;_}as node)->P.Node_file node
  |Some({kind=Dir _;_}as node)->P.Node_directory node|Some _->P.Node_other);
 names=(fun node->Hashtbl.fold(fun name _ before->name::before)(Vfs.entries node)[]);
 mode=(fun node->node.Vfs.mode);read=Vfs.read_string;
}
let walk failure directory relative before=run_with native operations failure directory relative before
