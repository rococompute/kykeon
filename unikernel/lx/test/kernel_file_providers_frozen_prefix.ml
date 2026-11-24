module Sysio = Kernel_sysio
module Sysio_runtime = Kernel_sysio
module Filesystem = Kernel_filesystem
module Process = Kernel_process
module Abi = Kernel_abi
module Guest = struct
  include Guest
  let r_sp = 31
end

include Kernel_objects.Layout
include Kernel_proc_layout.Layout

let trace = ref false
let console_tty = ref None
let shared_maps : (int, (int * int * int) list) Hashtbl.t = Hashtbl.create 8
let syscall_result, _ = Lwt.task ()
let events = ref []
let note label args = events := (label,args) :: !events

let get_fd p number =
  note "lookup" [p.process_state.Process.proc_pid;number];
  Hashtbl.find_opt p.process_state.Process.proc_fds number

let reg th number = note "reg" [th.tid;number]; th.ctx + number
let mkobj = Kernel_public_object.mkobj
let real_s () = 35.75
let install_fd ?(cloexec=false) ?(min=0) proc object_ =
  note "install" [proc.process_state.Process.proc_pid;min;Bool.to_int cloexec];
  Hashtbl.replace proc.process_state.Process.proc_fds min {obj=object_;cloexec};
  min

let obj_read th _ address length =
  note "read" [th.tid;address;length]; syscall_result

let obj_write th _ data =
  note "write" [th.tid;String.length data]; syscall_result

let sysio_mirror_effects = {
  Sysio.MirrorBindings.mirror_length=String.length;
  mirror_ranges=(fun _ -> []);mirror_sub=String.sub;mirror_poke=Guest.poke;
}

let messages = ref []
module Log = struct
  let info body = body (Printf.ksprintf (fun text -> messages := text :: !messages))
end

let abi_calls : (int * Kernel_abi_runtime.abi_write list) list ref = ref []
let apply_abi_writes time writes = abi_calls := (time (),writes) :: !abi_calls

#255 "lx/kernel.ml"
