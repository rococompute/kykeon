(* The dummy filesystem: an in-memory tree seeded from a tar image.

   File contents are either still on the block device ([Disk], read lazily,
   so a 300 MB agent binary costs nothing until it is loaded) or in memory
   ([Mem], after any write).  Some paths are "builtins": executing them runs an
   OCaml implementation (the dummy shell and its commands) instead of an ELF. *)

type data =
  | Disk of { off : int; size : int }
  | Mem of { mutable b : Bytes.t; mutable size : int }

type kind =
  | File of { mutable data : data }
  | Dir of (string, node) Hashtbl.t
  | Symlink of string
  | Chr of string (* device name: null, zero, urandom, tty *)
  | Builtin of string (* name of an OCaml command *)

and node = {
  ino : int;
  mutable kind : kind;
  mutable mode : int; (* permission bits *)
  mutable mtime : float;
  mutable nlink : int;
}

let next_ino = ref 1

let creation_native = {
  Vfs_creation.counter=(fun()-> !next_ino);
  store=(fun value->next_ino:=value;next_ino);
  (* Keep the counter dereference in the record field: native allocation GC
     can run before that read, whereas bytecode reads before allocation. *)
  construct=(fun defaults counter kind mode->{ino= !counter;kind;mode;
    mtime=(match defaults.Vfs_creation.initial_timestamp with Vfs_creation.Zero_time->Sys.opaque_identity 0.);
    nlink=defaults.initial_links});
}
let mk kind mode = Vfs_creation.make creation_native kind mode

let root = mk (Dir (Hashtbl.create 16)) 0o755
let disk : Blk.t option ref = ref None
let now = ref (fun () -> 0.)

exception Err of int (* errno *)

let enoent = 2 and enotdir = 20 and eexist = 17 and eloop = 40 and eisdir = 21
and enotempty = 39 and einval = 22

let content_operations () = {
  Vfs_content.kind=(fun node -> let kind=node.kind in match kind with
    |File {data=Disk {off;size}} -> Vfs_content.Disk_file(kind,off,size)
    |File {data=(Mem _ as memory)} -> Vfs_content.Memory_file(kind,memory)
    |Dir _ -> Vfs_content.Directory |Symlink target -> Vfs_content.Symlink target
    |Chr _ -> Vfs_content.Character |Builtin _ -> Vfs_content.Builtin);
  buffer=(function Mem memory -> memory.b |Disk _ -> assert false);
  mem_size=(function Mem memory -> memory.size |Disk _ -> assert false);
  length=Bytes.length;text_length=String.length;make_bytes=Bytes.make;of_string=Bytes.of_string;
  substring=Bytes.sub_string;fill=Bytes.fill;blit=Bytes.blit;
  put_buffer=(fun record buffer -> match record with Mem memory -> memory.b <- buffer |Disk _ -> assert false);
  put_size=(fun record size -> match record with Mem memory -> memory.size <- size |Disk _ -> assert false);
  store_memory=(fun kind buffer size -> match kind with File file -> file.data <- Mem {b=buffer;size} |_->assert false);
  make_file=(fun buffer size mode -> mk (File {data=Mem {b=buffer;size}}) mode);
  clock=(fun () -> !now ());put_mtime=(fun node time -> node.mtime <- time);
  poke=Guest.poke_sub;disk=(fun () -> !disk);disk_read_string=Blk.read_string;
  disk_read_guest=Blk.read_into_guest;error=(fun code -> Err code);
}
let size node = Vfs_content.size (content_operations ()) node
let s_ifmt node = Vfs_content.mode (content_operations ()) node
let dtype node = Vfs_content.dtype (content_operations ()) node

let path_operations () = {
  Vfs_path.lexical=Vfs_path.native_lexical;root_node=root;
  kind=(fun node -> match node.kind with
    |Dir table -> Vfs_path.Directory table |Symlink target -> Vfs_path.Link target |_->Vfs_path.Other);
  find=Hashtbl.find_opt;replace=Hashtbl.replace;allocate=Hashtbl.create;
  make=(fun table mode -> mk (Dir table) mode);clock=(fun () -> !now ());
  set_mtime=(fun node time -> node.mtime <- time);
  error=(fun code -> Err code);classify=(function Err code -> Some code |_->None);
}
let split = Vfs_path.split_native Vfs_path.native_lexical
let normalize ~cwd path = Vfs_path.normalize Vfs_path.native_lexical cwd path
let resolve ?(follow=Vfs_path.default_follow) ?(depth=Vfs_path.default_depth) ~cwd path =
  Vfs_path.resolve (path_operations ()) follow depth cwd path
let lookup ?(follow=Vfs_path.default_follow) ~cwd path =
  Vfs_path.lookup (path_operations ()) follow cwd path
let parent ~cwd path = Vfs_path.parent (path_operations ()) cwd path
let entries dir = Vfs_path.entries (path_operations ()) dir
let add dir name node = Vfs_path.add_entry (path_operations ()) dir name node
let mkdir_p path = Vfs_path.mkdir_p (path_operations ()) path
let install path node = Vfs_path.install (path_operations ()) path node

(* Typed Source bridges retain the public storage and promise interfaces. *)
let to_mem node = Vfs_content.to_mem (content_operations ()) node
let read_string node = Vfs_content.read_string (content_operations ()) node
let pread_guest node position address count = Vfs_content.pread_guest (content_operations ()) node position address count
let ensure_cap record need = Vfs_content.ensure_cap (content_operations ()) (match record with Mem _ -> Some record |Disk _ -> None) need
let write_bytes node position source source_offset count = Vfs_content.write_bytes (content_operations ()) node position source source_offset count
let truncate node count = Vfs_content.truncate (content_operations ()) node count
let new_file ?(mode=Vfs_content.default_file_mode) text = Vfs_content.new_file (content_operations ()) mode text
let write_file path text = Vfs_content.write_file install (fun text -> new_file text) path text
