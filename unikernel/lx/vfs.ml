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

let mk kind mode =
  incr next_ino;
  { ino = !next_ino; kind; mode; mtime = 0.; nlink = 1 }

let root = mk (Dir (Hashtbl.create 16)) 0o755
let disk : Blk.t option ref = ref None
let now = ref (fun () -> 0.)

let size n =
  match n.kind with
  | File { data = Disk { size; _ } } -> size
  | File { data = Mem { size; _ } } -> size
  | Symlink s -> String.length s
  | Dir _ -> 4096
  | _ -> 0

let s_ifmt n =
  match n.kind with
  | File _ | Builtin _ -> 0o100000
  | Dir _ -> 0o040000
  | Symlink _ -> 0o120000
  | Chr _ -> 0o020000

let dtype n =
  match n.kind with
  | File _ | Builtin _ -> 8
  | Dir _ -> 4
  | Symlink _ -> 10
  | Chr _ -> 2

exception Err of int (* errno *)

let enoent = 2 and enotdir = 20 and eexist = 17 and eloop = 40 and eisdir = 21
and enotempty = 39 and einval = 22

let path_operations () = {
  Vfs_path_adapter.root;
  kind=(fun node -> match node.kind with
    |Dir table -> Vfs_path.Directory table |Symlink target -> Vfs_path.Link target |_->Vfs_path.Other);
  find=Hashtbl.find_opt;replace=Hashtbl.replace;allocate=Hashtbl.create;
  make=(fun table mode -> mk (Dir table) mode);clock=(fun () -> !now ());
  set_mtime=(fun node time -> node.mtime <- time);
  error=(fun code -> Err code);classify=(function Err code -> Some code |_->None);
}
let split = Vfs_path_adapter.split
let normalize = Vfs_path_adapter.normalize
let resolve ?follow ?depth ~cwd path = Vfs_path_adapter.resolve (path_operations ()) ?follow ?depth ~cwd path
let lookup ?follow ~cwd path = Vfs_path_adapter.lookup (path_operations ()) ?follow ~cwd path
let parent ~cwd path = Vfs_path_adapter.parent (path_operations ()) ~cwd path
let entries dir = Vfs_path_adapter.entries (path_operations ()) dir
let add dir name node = Vfs_path_adapter.add (path_operations ()) dir name node
let mkdir_p path = Vfs_path_adapter.mkdir_p (path_operations ()) path
let install path node = Vfs_path_adapter.install (path_operations ()) path node

(* Contents *)

let to_mem n =
  match n.kind with
  | File ({ data = Disk { off; size } } as f) ->
      let open Lwt.Infix in
      (match !disk with
      | None -> Lwt.return ""
      | Some d -> Blk.read_string d off size)
      >|= fun s ->
      let b = Bytes.of_string s in
      f.data <- Mem { b; size };
      b
  | File { data = Mem { b; _ } } -> Lwt.return b
  | _ -> raise (Err eisdir)

let read_string n =
  let open Lwt.Infix in
  match n.kind with
  | File { data = Disk { off; size } } -> (
      match !disk with None -> Lwt.return "" | Some d -> Blk.read_string d off size)
  | File { data = Mem { b; size } } -> Lwt.return (Bytes.sub_string b 0 size)
  | _ -> Lwt.fail (Err eisdir)

(* Read [len] bytes at [pos] into guest memory; returns bytes read. *)
let pread_guest n pos addr len =
  let avail = max 0 (min len (size n - pos)) in
  if avail = 0 then Lwt.return 0
  else
    match n.kind with
    | File { data = Disk { off; _ } } -> (
        match !disk with
        | None -> Lwt.return 0
        | Some d -> Lwt.map (fun () -> avail) (Blk.read_into_guest d (off + pos) avail addr))
    | File { data = Mem { b; _ } } ->
        Guest.poke_sub addr b pos avail;
        Lwt.return avail
    | _ -> Lwt.fail (Err eisdir)

let ensure_cap f need =
  match f with
  | Mem m ->
      if Bytes.length m.b < need then begin
        let nb = Bytes.make (max need (2 * Bytes.length m.b)) '\000' in
        Bytes.blit m.b 0 nb 0 m.size;
        m.b <- nb
      end
  | Disk _ -> ()

let write_bytes n pos (src : bytes) soff len =
  let open Lwt.Infix in
  (match n.kind with
  | File { data = Disk _ } -> to_mem n >|= ignore
  | _ -> Lwt.return_unit)
  >|= fun () ->
  match n.kind with
  | File ({ data = Mem m } as _f) ->
      ensure_cap (Mem m) (pos + len);
      if pos > m.size then Bytes.fill m.b m.size (pos - m.size) '\000';
      Bytes.blit src soff m.b pos len;
      if pos + len > m.size then m.size <- pos + len;
      n.mtime <- !now ();
      len
  | _ -> raise (Err eisdir)

let truncate n len =
  let open Lwt.Infix in
  (match n.kind with File { data = Disk _ } -> to_mem n >|= ignore | _ -> Lwt.return_unit)
  >|= fun () ->
  match n.kind with
  | File { data = Mem m } ->
      ensure_cap (Mem m) len;
      if len > m.size then Bytes.fill m.b m.size (len - m.size) '\000';
      m.size <- len;
      n.mtime <- !now ()
  | _ -> raise (Err eisdir)

let new_file ?(mode = 0o644) contents =
  let b = Bytes.of_string contents in
  let n = mk (File { data = Mem { b; size = Bytes.length b } }) mode in
  n.mtime <- !now ();
  n

let write_file path contents = install path (new_file contents)
