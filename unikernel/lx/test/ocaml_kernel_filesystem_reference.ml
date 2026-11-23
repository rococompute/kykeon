(* Filesystem helper bodies frozen from 6bf1e2b. Resource primitives are
   instrumented; their original policy and exception boundaries are unchanged. *)
module P=Kernel_process
module Real_vfs=Vfs
exception Fault
let scope=Lwt.new_key()
let events:(string*int list*string list*int option)list ref=ref[]
let failure=ref None
let error=ref Fault
let index=ref 0
let hook=ref(fun _->())
let emit name values strings=events:=(name,values,strings,Lwt.get scope)::!events;
 let at= !index in incr index;if Some at= !failure then raise !error;(!hook)name
module Vfs=struct
 include Real_vfs
 let normalize ~cwd path=emit "normalize"[][cwd;path];Real_vfs.normalize ~cwd path
 let resolve ?(follow=true) ~cwd path=emit "resolve"[Bool.to_int follow][cwd;path];Real_vfs.resolve ~follow ~cwd path
 let parent ~cwd path=emit "parent"[][cwd;path];Real_vfs.parent ~cwd path
 let size n=emit "size"[n.ino][];Real_vfs.size n
 let s_ifmt n=emit "ifmt"[n.ino][];Real_vfs.s_ifmt n
 let new_file ?mode text=emit "file.new"[Option.value ~default:0o644 mode][text];Real_vfs.new_file ?mode text
 let add dir name node=emit "add"[dir.ino;node.ino][name];Real_vfs.add dir name node
end
open Vfs
module Process=P
module Guest=struct
 let r_sp=31
 type ctx={id:int;registers:int array}
 let get ctx i=emit "register"[ctx.id;i][];ctx.registers.(i)
end
type obj={oid:int;mutable k:kind;mutable fl:int;mutable pos:int;mutable refs:int;mutable opath:string}
and kind=Reg of Vfs.node|Dirh of Vfs.node*unit option ref|Tty of int|Null|Zero|Rand|PipeR of int|PipeW of int|Sockpair of int|Sock of int|Event of int
type fd={obj:obj;mutable cloexec:bool}
type proc={mutable process_state:((int,fd)Hashtbl.t,thread,int,int,int,unit)P.process_state}
and thread={tid:int;mutable proc:proc;ctx:Guest.ctx}
let next_obj=ref 100
let tag=function Reg n->"reg",[n.ino]|Dirh(n,_)->"dir",[n.ino]|Tty n->"tty",[n]|Null->"null",[]|Zero->"zero",[]|Rand->"rand",[]|PipeR n->"reader",[n]|PipeW n->"writer",[n]|Sockpair n->"pair",[n]|Sock n->"socket",[n]|Event n->"event",[n]
let mkobj ?(fl=2) ?(path="") k=let name,values=tag k in emit "object.new"(fl::values)[path;name];
 let oid= !next_obj in incr next_obj;{oid;k;fl;pos=0;refs=1;opath=path}
let get_fd p n=emit "descriptor"[p.process_state.P.proc_pid;n][];Hashtbl.find_opt p.process_state.P.proc_fds n
let reg th i=Guest.get th.ctx i
let console_tty=ref(Some 11)
let s32=Kernel_policy.s32
let ebadf=9 and enotdir=20 and enoent=2 and eexist=17 and eisdir=21
let o_creat=0o100 and o_excl=0o200 and o_nofollow=0o100000 and o_directory=0o40000

let stat_of_obj o =
  (* (mode, ino, size, mtime, rdev) *)
  match o.k with
  | Reg n | Dirh (n, _) -> (Vfs.s_ifmt n lor n.mode, n.ino, Vfs.size n, n.mtime, 0)
  | Tty _ -> (0o020620, 3, 0, 0., 0x8800)
  | Null | Zero | Rand -> (0o020666, 4, 0, 0., 0x103)
  | PipeR _ | PipeW _ -> (0o010600, 5, 0, 0., 0)
  | Sockpair _ | Sock _ -> (0o140777, 6, 0, 0., 0)
  | _ -> (0o600, 7, 0, 0., 0)

let stat_of_node (n : Vfs.node) =
  match n.kind with
  | Chr _ -> (0o020666, n.ino, 0, 0., 0x103)
  | _ -> (Vfs.s_ifmt n lor n.mode, n.ino, Vfs.size n, n.mtime, 0)

let at_fdcwd = -100

(* Base directory for *at() calls. *)
let dir_of p dirfd path =
  if String.length path > 0 && path.[0] = '/' then Ok "/"
  else if s32 dirfd = at_fdcwd then Ok (p).process_state.Process.proc_cwd
  else
    match get_fd p (s32 dirfd) with
    | Some { obj = { k = Dirh _; opath; _ }; _ } -> Ok opath
    | Some { obj = { opath; _ }; _ } when opath <> "" -> Ok opath
    | Some _ -> Error (-enotdir)
    | None -> Error (-ebadf)

let proc_maps p =
  (* glibc's pthread_getattr_np finds the initial stack through /proc/self/maps.
     An empty file leaves Bun/JSC's thread stack bounds unset and it aborts.
     Merge overlap from the image/file maps and mmap bookkeeping, then report
     the permissions this personality actually enforces (mprotect is a no-op). *)
  let ranges =
    List.sort compare ((p).process_state.Process.proc_maps @ (p).process_state.Process.proc_fmaps)
    |> List.fold_left (fun acc (lo, len) ->
         if len <= 0 then acc else
         match acc with
         | (start, stop) :: rest when lo <= stop -> (start, max stop (lo + len)) :: rest
         | _ -> (lo, lo + len) :: acc) []
    |> List.rev
  in
  String.concat "" (List.map (fun (lo, hi) ->
    let stack = List.exists (fun t -> let sp = reg t Guest.r_sp in sp >= lo && sp < hi) (p).process_state.Process.proc_threads in
    Printf.sprintf "%012x-%012x rwxp 00000000 00:00 0%s\n" lo hi (if stack then " [stack]" else "")) ranges)

let proc_file p path =
  (* a few synthetic files *)
  match path with
  | "/proc/self/exe" | "/proc/thread-self/exe" -> None
  | "/proc/self/cmdline" -> Some (String.concat "" (List.map (fun a -> a ^ "\000") (p).process_state.Process.proc_cmdline))
  | "/proc/self/environ" -> Some (String.concat "" (List.map (fun a -> a ^ "\000") (p).process_state.Process.proc_env))
  | "/proc/self/stat" -> Some (Printf.sprintf "%d (%s) R %d %d %d 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 0 0 0\n" (p).process_state.Process.proc_pid (Filename.basename (p).process_state.Process.proc_exe) (p).process_state.Process.proc_ppid (p).process_state.Process.proc_pgid (p).process_state.Process.proc_pgid)
  | "/proc/cpuinfo" -> Some "processor\t: 0\nBogoMIPS\t: 48.00\nFeatures\t: fp asimd aes pmull sha1 sha2 crc32 atomics\nCPU implementer\t: 0x61\n\n"
  | "/proc/meminfo" -> Some "MemTotal:        3145728 kB\nMemFree:         2097152 kB\nMemAvailable:    2097152 kB\n"
  | "/proc/self/maps" -> Some (proc_maps p)
  | "/proc/self/mountinfo" | "/proc/mounts" -> Some ""
  | "/proc/sys/kernel/osrelease" -> Some "6.8.0-mirage\n"
  | "/proc/loadavg" -> Some "0.00 0.00 0.00 1/1 1\n"
  | _ -> None

let open_path p ~base path flags mode =
  let full = Vfs.normalize ~cwd:base path in
  let full =
    if String.length full >= 11 && String.sub full 0 11 = "/proc/self/" then full
    else
      (* /proc/<pid>/... -> /proc/self/... *)
      match String.split_on_char '/' full with
      | "" :: "proc" :: pid :: rest when int_of_string_opt pid <> None -> "/" ^ String.concat "/" ("proc" :: "self" :: rest)
      | _ -> full
  in
  match proc_file p full with
  | Some contents -> Ok (mkobj ~fl:flags ~path:full (Reg (Vfs.new_file contents)))
  | None -> (
      let follow = flags land o_nofollow = 0 in
      match Vfs.resolve ~follow ~cwd:"/" full with
      | n, canon -> (
          if flags land o_creat <> 0 && flags land o_excl <> 0 then Error (-eexist)
          else
            match n.kind with
            | Dir _ -> if flags land 3 <> 0 then Error (-eisdir) else Ok (mkobj ~fl:flags ~path:canon (Dirh (n, ref None)))
            | Chr "null" -> Ok (mkobj ~fl:flags (Null))
            | Chr "zero" -> Ok (mkobj ~fl:flags Zero)
            | Chr ("urandom" | "random") -> Ok (mkobj ~fl:flags Rand)
            | Chr "tty" -> (match !console_tty with Some t -> Ok (mkobj ~fl:flags (Tty t)) | None -> Error (-enoent))
            | Chr _ -> Ok (mkobj ~fl:flags Null)
            | Symlink _ -> Error (-40)
            | _ ->
                if flags land o_directory <> 0 then Error (-enotdir)
                else Ok (mkobj ~fl:flags ~path:canon (Reg n)))
      | exception Vfs.Err e when e = enoent && flags land o_creat <> 0 -> (
          match Vfs.parent ~cwd:"/" full with
          | dir, name ->
              let n = Vfs.new_file ~mode:(mode land 0o7777 land lnot (p).process_state.Process.proc_umask) "" in
              Vfs.add dir name n;
              Ok (mkobj ~fl:flags ~path:full (Reg n))
          | exception Vfs.Err e -> Error (-e))
      | exception Vfs.Err e -> Error (-e))


let expand_path p s =
    match String.split_on_char '/' s with
    | "" :: "proc" :: ("self" | "thread-self") :: "fd" :: n :: (_ :: _ as rest)
    | "" :: "proc" :: _ :: "fd" :: n :: (_ :: _ as rest) -> (
        match Option.bind (int_of_string_opt n) (get_fd p) with
        | Some { obj = { opath; _ }; _ } when opath <> "" -> opath ^ "/" ^ String.concat "/" rest
        | _ -> s)
    | _ -> s
