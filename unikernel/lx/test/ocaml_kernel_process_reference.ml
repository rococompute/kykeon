(* Original process defaults at 71067d9. Runtime handles are opaque integer
   tokens here; allocation/registration order is recorded independently. *)
type proc={
 mutable pid:int;
 mutable ppid:int;
 mutable fds:int;
 mutable cwd:string;
 mutable exe:string;
 mutable cmdline:string list;
 mutable env:string list;
 mutable brk_lo:int;
 mutable brk:int;
 mutable brk_hi:int;
 mutable sigreturn_pc:int;
 mutable threads:int list;
 mutable status:int option;
 mutable reaped:bool;
 mutable vfork_waiter:int option;
 mutable maps:(int*int)list;
 mutable fmaps:(int*int)list;
 mutable umask:int;
 mutable pgid:int;
 mutable sigact:int;
 mutable fixed:int list;
 mutable space:int;
 mutable gspace:int option;
 mutable owned_space:(int*int*int)option;
 mutable hvm:int option
}
let events=ref []
let handle=ref 0
module Hashtbl=struct
 let create capacity=incr handle;events:=("create",[capacity;!handle])::!events; !handle
 let replace () pid _=events:=("register",[pid])::!events
end
let next_pid=ref 1
let procs=()
let new_proc ?(parent : proc option) () =
  incr next_pid;
  let pid = !next_pid in
  let p =
    {
      pid;
      ppid = (match parent with Some q -> q.pid | None -> 0);
      fds = Hashtbl.create 8;
      cwd = (match parent with Some q -> q.cwd | None -> "/");
      exe = "";
      cmdline = [];
      env = [];
      brk_lo = 0;
      brk = 0;
      brk_hi = 0;
      sigreturn_pc = (match parent with Some q -> q.sigreturn_pc | None -> 0);
      threads = [];
      status = None;
      reaped = false;
      vfork_waiter = None;
      maps = [];
      fmaps = [];
      umask = 0o022;
      pgid = (match parent with Some q -> q.pgid | None -> pid);
      sigact = Hashtbl.create 8;
      fixed = [];
      (* a vfork/fork child runs in its parent's memory until it execs *)
      space = (match parent with Some q -> q.space | None -> 0);
      gspace = (match parent with Some q -> q.gspace | None -> None);
      owned_space = None;
      hvm = (match parent with Some q -> q.hvm | None -> None);
    }
  in
  Hashtbl.replace procs pid p;
  p

