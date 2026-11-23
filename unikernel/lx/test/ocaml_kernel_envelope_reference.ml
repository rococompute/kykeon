(* Frozen exact38ee781 path helper and syscall arms. Shared fake native
   boundaries below expose ordered effects without rewriting the bodies. *)
open Kernel_envelope_native
let path th nr i =
 let p=th.proc in let a i=reg th i in
  let path_arg i =
    let s = Guest.cstring (a i) in
    if !trace then Log.info (fun m -> m "[%d/%d] sys %d path %S" (p).process_state.Process.proc_pid th.tid nr s);
    (* /proc/self/fd/N/REST (or /proc/PID/fd/N/REST) goes through the
       directory fd N names, as on Linux; Claude Code makes its temp dirs
       relative to an O_PATH fd this way.  A bare /proc/self/fd/N stays
       itself (readlinkat answers it). *)
    filesystem_perform (Filesystem.expand_path filesystem_native p s (fun value -> Filesystem.Fs_done value))
  in
 path_arg i
let syscall th nr category=
 let p=th.proc in let a i=reg th i in match category with
  | Dispatch.Sys_getsockopt ->
      let view, clear_error = match get_fd p (a 0) with
        | Some { obj = { k = Sockpair s; _ }; _ } -> Socket.Socket_pair s.creator_pid, (fun () -> ())
        | Some { obj = { k = Sock k; _ }; _ } -> Socket.Socket_internet (k.stype, k.serr), (fun () -> k.serr <- 0)
        | Some _ -> Socket.Socket_other, (fun () -> ())
        | None -> Socket.Socket_missing, (fun () -> ()) in
      ret (Socket_memory.perform ~clear_error (Socket.get_option view (a 1) (a 2) (a 3) (a 4)))
  | Dispatch.Sys_unknown ->
      if not (Hashtbl.mem nsys nr) then begin
        Hashtbl.replace nsys nr ();
        Log.warn (fun m -> m "[%d] unimplemented syscall %d" (p).process_state.Process.proc_pid nr)
      end;
      ret (-enosys)
 | _ -> invalid_arg "envelope reference category"
