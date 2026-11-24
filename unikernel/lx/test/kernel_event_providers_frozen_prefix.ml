open Kernel_objects.Layout
module Events = Kernel_events
module Guest = struct
  include Guest
  let get_i32 address = Kernel_policy.s32 (get_u32 address)
end

let get_fd (p : Kernel_proc_layout.Layout.proc) number =
  Hashtbl.find_opt p.process_state.Kernel_process.proc_fds number

let mkobj ?(fl=2) ?(path="/") k = {k;fl;pos=0;refs=1;opath=path}

let install_fd ?(cloexec=false) ?(min=0) (p : Kernel_proc_layout.Layout.proc) obj =
  Hashtbl.replace p.process_state.Kernel_process.proc_fds min {obj;cloexec};
  min

let timespec_value = ref None
let clock_value = ref 0
let notifications = ref 0
let pending_sleeps = ref []
let ts_ns _ = !timespec_value
let mono_ns () = !clock_value
let notify () = incr notifications
let sleep_ns _ =
  let promise, wake = Lwt.wait () in
  pending_sleeps := wake :: !pending_sleeps;
  promise
let gen_of obj = obj.pos
let ready_mask obj mask = obj.fl land mask
let epi_events entry = entry.ev land entry.eobj.fl
let poll_obj obj = obj.fl land 1 <> 0, obj.fl land 2 <> 0, obj.refs = 0

# 452 "lx/kernel.ml"
