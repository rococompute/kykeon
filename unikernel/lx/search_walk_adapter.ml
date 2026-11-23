(* Mutable VFS node-kind ABI. Traversal plans are generated from Soma. *)
module P = Search_walk
let kind (node : Vfs.node) = match node.kind with
 | Vfs.Dir _ -> P.Kind_directory | Vfs.File _ -> P.Kind_file | Vfs.Symlink _ -> P.Kind_symlink
 | Vfs.Builtin name -> P.Kind_builtin name | Vfs.Chr _ -> P.Kind_other
let intrinsics ~ignored ~directory_ok ~file_ok ~directory_excluded : P.walk_intrinsics = {
 P.native_first=(fun name->name.[0]);native_ignored=ignored;native_directory_ok=directory_ok;
 native_file_ok=file_ok;native_directory_excluded=directory_excluded
}

type runtime = {
 resolve : cwd:string -> string -> Vfs.node * string;
 lookup : cwd:string -> string -> Vfs.node option;
 read_string : Vfs.node -> string Lwt.t;
 read_path : Cmd.ctx -> string -> (string, string) result Lwt.t;
}
let runtime = {
 resolve=(fun ~cwd path->Vfs.resolve ~cwd path);
 lookup=(fun ~cwd path->Vfs.lookup ~cwd path);
 read_string=Vfs.read_string;read_path=Cmd.read_path;
}
