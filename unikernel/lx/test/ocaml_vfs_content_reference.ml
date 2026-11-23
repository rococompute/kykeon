(* Frozen original VFS from d8c3bb9; only primitive namespaces observed. *)
module Bytes=Vfs_content_trace.Bytes
module Blk=Vfs_content_trace.Blk
module Guest=Vfs_content_trace.Guest
module String=struct include String let length=Vfs_content_trace.string_length end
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

let split path = List.filter (fun s -> s <> "" && s <> ".") (String.split_on_char '/' path)

let normalize ~cwd path =
  let abs = if String.length path > 0 && path.[0] = '/' then path else cwd ^ "/" ^ path in
  let parts =
    List.fold_left
      (fun acc p -> if p = ".." then (match acc with [] -> [] | _ :: r -> r) else p :: acc)
      [] (split abs)
  in
  "/" ^ String.concat "/" (List.rev parts)

exception Err of int (* errno *)

let enoent = 2 and enotdir = 20 and eexist = 17 and eloop = 40 and eisdir = 21
and enotempty = 39 and einval = 22

(* Resolve [path] relative to [cwd].  Returns the node and its canonical
   absolute path.  [follow] controls the last component. *)
let rec resolve ?(follow = true) ?(depth = 0) ~cwd path =
  if depth > 40 then raise (Err eloop);
  let parts = split (normalize ~cwd path) in
  let rec walk dir dpath = function
    | [] -> (dir, dpath)
    | [ last ] when not follow -> (
        match dir.kind with
        | Dir h -> (
            match Hashtbl.find_opt h last with
            | Some n -> (n, dpath ^ "/" ^ last)
            | None -> raise (Err enoent))
        | _ -> raise (Err enotdir))
    | p :: rest -> (
        match dir.kind with
        | Dir h -> (
            match Hashtbl.find_opt h p with
            | None -> raise (Err enoent)
            | Some ({ kind = Symlink target; _ }) ->
                let base = if dpath = "" then "/" else dpath in
                let tgt = normalize ~cwd:base target in
                let rest_path = String.concat "/" rest in
                let full = if rest = [] then tgt else tgt ^ "/" ^ rest_path in
                if rest = [] && not follow then raise (Err einval);
                resolve ~follow ~depth:(depth + 1) ~cwd:"/" full
            | Some n -> walk n (dpath ^ "/" ^ p) rest)
        | _ -> raise (Err enotdir))
  in
  let n, p = walk root "" parts in
  (n, if p = "" then "/" else p)

let lookup ?follow ~cwd path =
  match resolve ?follow ~cwd path with n, _ -> Some n | exception Err _ -> None

(* Parent directory node and the last component name. *)
let parent ~cwd path =
  let abs = normalize ~cwd path in
  let parts = split abs in
  match List.rev parts with
  | [] -> raise (Err eexist)
  | name :: rrest ->
      let ppath = "/" ^ String.concat "/" (List.rev rrest) in
      let dir, _ = resolve ~cwd:"/" ppath in
      (match dir.kind with Dir _ -> () | _ -> raise (Err enotdir));
      (dir, name)

let entries dir = match dir.kind with Dir h -> h | _ -> raise (Err enotdir)

let add dir name node = Hashtbl.replace (entries dir) name node

let rec mkdir_p path =
  let parts = split path in
  List.fold_left
    (fun dir p ->
      let h = entries dir in
      match Hashtbl.find_opt h p with
      | Some ({ kind = Dir _; _ } as d) -> d
      | Some { kind = Symlink t; _ } ->
          (* follow symlinked directories while creating *)
          fst (resolve ~cwd:"/" t)
      | Some _ -> raise (Err enotdir)
      | None ->
          let d = mk (Dir (Hashtbl.create 8)) 0o755 in
          d.mtime <- !now ();
          Hashtbl.replace h p d;
          d)
    root parts

let install path node =
  let dir, name = (fun l -> (mkdir_p (String.concat "/" (List.rev (List.tl l))), List.hd l)) (List.rev (split path)) in
  add dir name node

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
