(* Frozen original Workspace.apply from d8c3bb9; checked Source protocol
   composition and observable storage primitives precede the frozen helper. *)
module Vfs=Workspace_apply_trace.Observed_vfs
module Hashtbl=Workspace_apply_trace.Hashtbl
type entry=Workspace_protocol.entry={path:string;mode:int;data:string option}
let entries=Workspace_apply_trace.entries
let parts=Workspace_apply_trace.parts
let guest_only=[".jj";".git"]
let apply root bytes =
  let es=entries bytes in
  (* Construct and validate the complete tree before changing the live VFS. *)
  let tree=Vfs.mk (Vfs.Dir (Hashtbl.create 16)) 0o755 in
  let directory xs = List.fold_left(fun n name ->
    let h=Vfs.entries n in match Hashtbl.find_opt h name with
    | Some ({kind=Vfs.Dir _;_} as d)->d
    | Some _->failwith "workspace file used as directory"
    | None->let d=Vfs.mk(Vfs.Dir(Hashtbl.create 8)) 0o755 in Hashtbl.add h name d;d) tree xs in
  List.iter(fun e -> let xs=parts e.path in match e.data with
    | None -> (directory xs).mode<-e.mode
    | Some data -> let rev=List.rev xs in let dir=directory(List.rev(List.tl rev)) in
      let name=List.hd rev in if Hashtbl.mem (Vfs.entries dir) name then failwith "duplicate or conflicting workspace entry";
      Vfs.add dir name (Vfs.new_file ~mode:e.mode data)) es;
  let rec update ?(top=false) current fresh = match current.Vfs.kind,fresh.Vfs.kind with
    | Vfs.Dir h,Vfs.Dir h2 ->
      let removed=Hashtbl.fold(fun k _ acc->if Hashtbl.mem h2 k || (top && List.mem k guest_only) then acc else k::acc) h [] in
      List.iter(Hashtbl.remove h) removed;
      Hashtbl.iter(fun k n -> if top && List.mem k guest_only then () else match Hashtbl.find_opt h k with
        | Some old -> update old n | None -> Hashtbl.add h k n) h2;
      current.mode<-fresh.mode
    | _ -> current.kind<-fresh.kind;current.mode<-fresh.mode;current.mtime<- !Vfs.now () in
  match Vfs.lookup ~follow:false ~cwd:"/" root with
  | Some ({kind=Vfs.Dir _;_} as current) -> update ~top:true current tree
  | None -> Vfs.install root tree
  | _ -> failwith "workspace root is not a directory"