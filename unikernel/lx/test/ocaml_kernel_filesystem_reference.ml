(* Filesystem helper bodies frozen from 6bf1e2b. Resource primitives are
   instrumented; their original policy and exception boundaries are unchanged. *)
open Lwt.Infix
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
let truncate_delay=ref false
let truncate_error:exn option ref=ref None
let pending:(unit->unit)list ref=ref[]
let defer promise=if not !truncate_delay then promise else let gate,resolver=Lwt.wait()in
 pending:= !pending@[fun()->Lwt.on_any promise(fun()->Lwt.wakeup_later resolver())(fun e->Lwt.wakeup_later_exn resolver e)];gate
module Vfs=struct
 include Real_vfs
 let normalize ~cwd path=emit "normalize"[][cwd;path];Real_vfs.normalize ~cwd path
 let resolve ?(follow=true) ~cwd path=emit "resolve"[Bool.to_int follow][cwd;path];Real_vfs.resolve ~follow ~cwd path
 let parent ~cwd path=emit "parent"[][cwd;path];Real_vfs.parent ~cwd path
 let size n=emit "size"[n.ino][];Real_vfs.size n
 let s_ifmt n=emit "ifmt"[n.ino][];Real_vfs.s_ifmt n
 let new_file ?mode text=emit "file.new"[Option.value ~default:0o644 mode][text];Real_vfs.new_file ?mode text
 let lookup ?(follow=true) ~cwd path=emit "lookup"[Bool.to_int follow][cwd;path];Real_vfs.lookup ~follow ~cwd path
 let mk kind mode=let tag=match kind with Real_vfs.Dir _->"directory"|Real_vfs.Symlink s->"symlink:"^s|_->"other"in
  emit "node.new"[mode][tag];Real_vfs.mk kind mode
 let entries node=emit "entries"[node.ino][];Real_vfs.entries node
 let truncate node size=emit "truncate"[node.ino;size][];
  defer(match !truncate_error with Some e->Lwt.fail e|None->Real_vfs.truncate node size)
 let add dir name node=emit "add"[dir.ino;node.ino][name];Real_vfs.add dir name node
end
open Vfs
module Process=P
module Guest=struct
 let r_sp=31
 type ctx={id:int;registers:int array}
 let get ctx i=emit "register"[ctx.id;i][];ctx.registers.(i)
 let strings:(int,string)Hashtbl.t=Hashtbl.create 8
 let memory:(int,string)Hashtbl.t=Hashtbl.create 32
 let cstring address=emit "cstring"[address][];Option.value ~default:""(Hashtbl.find_opt strings address)
 let poke address text=emit "poke"[address][text];Hashtbl.replace memory address text
 let memset address byte size=emit "zero"[address;byte;size][];Hashtbl.replace memory address(String.make size(Char.chr byte))
 let set_word name bytes address value=emit name[address;value][];let data=Bytes.create bytes in
  for i=0 to bytes-1 do Bytes.set data i(Char.chr((value lsr(i*8))land 255))done;Hashtbl.replace memory address(Bytes.to_string data)
 let set_u16=set_word "write16" 2
 let set_u32=set_word "write32" 4
 let set_u64=set_word "write64" 8
 let get_u64 address=emit "read64"[address][];0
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

module Dispatch=Kernel_syscall
module Abi=Kernel_abi
module Abi_memory=Kernel_abi_adapter.Make(Guest)
let ret=Lwt.return
let u32=Kernel_policy.u32
let o_trunc=0o1000 and o_cloexec=0o2000000
let einval=22 and erange=34 and enotempty=39
let real_s()=emit "clock"[][];12.5
let set_cwd p cwd=emit "cwd"[p.process_state.P.proc_pid][cwd];p.process_state<-P.with_cwd p.process_state cwd
let install_fd ?(cloexec=false)p object_=emit "install"[p.process_state.P.proc_pid;object_.oid;Bool.to_int cloexec][];
 let rec scan n=if Hashtbl.mem p.process_state.P.proc_fds n then scan(n+1)else n in
 let fd=scan 0 in Hashtbl.replace p.process_state.P.proc_fds fd{obj=object_;cloexec};fd
let write_stat address(mode,ino,size,time,device)=Abi_memory.writes(fun()->int_of_float time)(Abi.stat_plan address mode ino size device)
let write_statx address(mode,ino,size,time,device)=Abi_memory.writes(fun()->int_of_float time)(Abi.statx_plan address mode ino size device)
module Directory=struct
 let find_opt table name=emit "entry.find"[][name];Hashtbl.find_opt table name
 let length table=emit "entry.count"[][];Hashtbl.length table
 let remove table name=emit "entry.remove"[][name];Hashtbl.remove table name
end

(* Original syscall branches; table operations and cwd assignment are only
   redirected to instrumented primitives. *)
let syscall th kind=
 let p=th.proc in
 let a i=reg th i in
 let path_arg i=let s=Guest.cstring(a i)in expand_path p s in
 match kind with
  | Dispatch.Sys_openat -> (
      let path = path_arg 1 and flags = u32 (a 2) and mode = a 3 in
      match dir_of p (a 0) path with
      | Error e -> ret e
      | Ok base -> (
          match open_path p ~base path flags mode with
          | Ok o ->
              (match o.k with
              | Reg n when flags land o_trunc <> 0 && flags land 3 <> 0 -> Vfs.truncate n 0
              | _ -> Lwt.return_unit)
              >|= fun () -> install_fd ~cloexec:(flags land o_cloexec <> 0) p o
          | Error e -> ret e))
  | Dispatch.Sys_stat_at legacy_stat -> (
      let path = path_arg 1 in
      let flags = if legacy_stat then a 3 else a 2 in
      let out = if legacy_stat then a 2 else a 4 in
      let w = if legacy_stat then write_stat out else write_statx out in
      if path = "" && flags land 0x1000 <> 0 then
        match get_fd p (a 0) with Some f -> w (stat_of_obj f.obj); ret 0 | None -> ret (-ebadf)
      else
        match dir_of p (a 0) path with
        | Error e -> ret e
        | Ok base -> (
            let full = Vfs.normalize ~cwd:base path in
            match proc_file p full with
            | Some s -> w (0o100444, 99, String.length s, 0., 0); ret 0
            | None -> (
                match Vfs.resolve ~follow:(flags land 0x100 = 0) ~cwd:"/" full with
                | n, _ -> w (stat_of_node n); ret 0
                | exception Vfs.Err e -> ret (-e))))
  | Dispatch.Sys_stat -> (
      match get_fd p (a 0) with Some f -> write_stat (a 1) (stat_of_obj f.obj); ret 0 | None -> ret (-ebadf))
  | Dispatch.Sys_access_at -> (
      let path = path_arg 1 in
      match dir_of p (a 0) path with
      | Error e -> ret e
      | Ok base ->
          let full = Vfs.normalize ~cwd:base path in
          if proc_file p full <> None then ret 0
          else (match Vfs.resolve ~cwd:"/" full with _ -> ret 0 | exception Vfs.Err e -> ret (-e)))
  | Dispatch.Sys_readlink_at -> (
      let path = path_arg 1 in
      let reply s = let s = String.sub s 0 (min (String.length s) (a 3)) in Guest.poke (a 2) s; ret (String.length s) in
      match path with
      | "/proc/self/exe" | "/proc/thread-self/exe" -> reply (p).process_state.Process.proc_exe
      | _ when String.length path > 14 && String.sub path 0 14 = "/proc/self/fd/" -> (
          match int_of_string_opt (String.sub path 14 (String.length path - 14)) with
          | Some fd -> (match get_fd p fd with Some { obj = { opath; k; _ }; _ } -> reply (if opath <> "" then opath else match k with Tty _ -> "/dev/pts/0" | PipeR _ | PipeW _ -> "pipe:[1]" | _ -> "anon_inode:[x]") | None -> ret (-ebadf))
          | None -> ret (-enoent))
      | _ -> (
          match dir_of p (a 0) path with
          | Error e -> ret e
          | Ok base -> (
              match Vfs.resolve ~follow:false ~cwd:base path with
              | { kind = Symlink s; _ }, _ -> reply s
              | _ -> ret (-einval)
              | exception Vfs.Err e -> ret (-e))))
  | Dispatch.Sys_getcwd ->
      let s = (p).process_state.Process.proc_cwd ^ "\000" in
      if String.length s > a 1 then ret (-erange) else (Guest.poke (a 0) s; ret (String.length s))
  | Dispatch.Sys_chdir -> (
      match Vfs.resolve ~cwd:(p).process_state.Process.proc_cwd (path_arg 0) with
      | { kind = Dir _; _ }, canon -> (let __kykeon_process_value = (canon) in let __kykeon_process_target = (p) in set_cwd __kykeon_process_target __kykeon_process_value); ret 0
      | _ -> ret (-enotdir)
      | exception Vfs.Err e -> ret (-e))
  | Dispatch.Sys_fchdir -> (
      match get_fd p (a 0) with Some { obj = { k = Dirh _; opath; _ }; _ } -> (let __kykeon_process_value = (opath) in let __kykeon_process_target = (p) in set_cwd __kykeon_process_target __kykeon_process_value); ret 0 | _ -> ret (-enotdir))
  | Dispatch.Sys_mkdir_at -> (
      let path = path_arg 1 in
      match dir_of p (a 0) path with
      | Error e -> ret e
      | Ok base -> (
          match Vfs.lookup ~follow:false ~cwd:base path with
          | Some _ -> ret (-eexist)
          | None -> (
              match Vfs.parent ~cwd:base path with
              | dir, name -> let d = Vfs.mk (Dir (Hashtbl.create 8)) (a 2 land 0o7777) in d.mtime <- real_s (); Vfs.add dir name d; ret 0
              | exception Vfs.Err e -> ret (-e))))
  | Dispatch.Sys_unlink_at -> (
      let path = path_arg 1 in
      match dir_of p (a 0) path with
      | Error e -> ret e
      | Ok base -> (
          match Vfs.parent ~cwd:base path with
          | dir, name -> (
              let h = Vfs.entries dir in
              match Directory.find_opt h name with
              | None -> ret (-enoent)
              | Some { kind = Dir d; _ } when a 2 land 0x200 = 0 -> ret (-eisdir)
              | Some { kind = Dir d; _ } when Directory.length d > 0 -> ret (-enotempty)
              | Some _ -> Directory.remove h name; ret 0)
          | exception Vfs.Err e -> ret (-e)))
  | Dispatch.Sys_rename_at -> (
      let op = path_arg 1 and np = path_arg 3 in
      match (dir_of p (a 0) op, dir_of p (a 2) np) with
      | Ok ob, Ok nb -> (
          match (Vfs.parent ~cwd:ob op, Vfs.parent ~cwd:nb np) with
          | (od, on), (nd, nn) -> (
              match Directory.find_opt (Vfs.entries od) on with
              | None -> ret (-enoent)
              | Some n -> Directory.remove (Vfs.entries od) on; Vfs.add nd nn n; ret 0)
          | exception Vfs.Err e -> ret (-e))
      | Error e, _ | _, Error e -> ret e)
  | Dispatch.Sys_symlink_at -> (
      let target = path_arg 0 and path = path_arg 2 in
      match dir_of p (a 1) path with
      | Error e -> ret e
      | Ok base -> (match Vfs.parent ~cwd:base path with dir, name -> Vfs.add dir name (Vfs.mk (Symlink target) 0o777); ret 0 | exception Vfs.Err e -> ret (-e)))
  | Dispatch.Sys_link_at -> (
      let op = path_arg 1 and np = path_arg 3 in
      match (dir_of p (a 0) op, dir_of p (a 2) np) with
      | Ok ob, Ok nb -> (
          match (Vfs.resolve ~cwd:ob op, Vfs.parent ~cwd:nb np) with
          | (n, _), (nd, nn) -> Vfs.add nd nn n; ret 0
          | exception Vfs.Err e -> ret (-e))
      | Error e, _ | _, Error e -> ret e)
  | Dispatch.Sys_truncate -> (
      match get_fd p (a 0) with Some { obj = { k = Reg n; _ }; _ } -> Vfs.truncate n (a 1) >|= fun () -> 0 | _ -> ret (-einval))
  | Dispatch.Sys_statfs ->
      let b = a 1 in
      Guest.memset b 0 120;
      Guest.set_u64 b 0x01021994;
      Guest.set_u64 (b + 8) 4096;
      Guest.set_u64 (b + 16) 1_000_000;
      Guest.set_u64 (b + 24) 500_000;
      Guest.set_u64 (b + 32) 500_000;
      ret 0
  | Dispatch.Sys_memfd ->
      let n = Vfs.new_file "" in
      ret (install_fd ~cloexec:(a 1 land 1 <> 0) p (mkobj ~path:("/memfd:" ^ path_arg 0) (Reg n)))
 |_->failwith"non-filesystem test syscall"
