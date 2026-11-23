(* Frozen Main.start run/dump tail from d8c3bb9, with fake primitive namespaces. *)
open Lwt.Infix
module P=Boot_run
exception Fault
exception Exit of int
let events=ref[] and calls=ref 0 and fault_after=ref None and fault_kind=ref 0
let context=Lwt.new_key()
let logging=ref true
let hi=ref 100000000 and syscalls=ref 0
let after_log=ref(fun()->()) and after_output=ref(fun _->())
let quiet_output _=()
let noop_notify()=()
type tty={id:int;rows:int;cols:int;mutable on_change:unit->unit;mutable on_output:string->unit}
type node={id:int;mutable kind:kind;mutable text:string}
and kind=File of unit|Dir of(string,node)Hashtbl.t|Other
let terminals:tty list ref=ref[]
let notify()=syscalls:= !syscalls+1
let console_write text=(!after_output)text
let state()= !hi,!syscalls,List.map(fun (t:tty)->t.id,t.rows,t.cols,t.on_change==notify,t.on_output==console_write)!terminals
let emit text=
 events:=(Printf.sprintf"%d:%s:%s"(Option.value~default:(-1)(Lwt.get context))text(String.escaped(Marshal.to_string(state())[])))::!events;
 let n= !calls in incr calls;if Some n= !fault_after then match !fault_kind with 0->raise Fault|1->failwith"run injected"|_->invalid_arg"run injected"
type operations=(tty,int,node,(string,node)Hashtbl.t,float)Boot_run_adapter.operations
let effects:operations option ref=ref None
let ops()=Option.get !effects
let picks:(unit->string list)list ref=ref[]
let promise_view promise=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->Printexc.to_string e|Lwt.Sleep->"sleep"
let pick promises=
 let view()=List.map promise_view promises in
 emit("pick:"^String.concat","(view()));picks:=view::!picks;
 (* Lwt uses a private PRNG for multiple already-resolved promises. Control
    that opaque scheduler choice identically in the two oracle executions. *)
 let failed=List.filter(fun p->match Lwt.state p with Lwt.Fail _->true|_->false)promises in
 let fulfilled=List.filter(fun p->match Lwt.state p with Lwt.Return _->true|_->false)promises in
 match (if failed=[]then fulfilled else failed)with
 |first::_::_ ->List.iter Lwt.cancel promises;first
 |_ ->Lwt.pick promises
let reset ?after ?(kind=0)()=
 events:=[];calls:=0;fault_after:=after;fault_kind:=kind;logging:=true;hi:=100000000;syscalls:=0;terminals:=[];picks:=[];
 after_log:=(fun()->());after_output:=(fun _->())
let observed_pick=pick
module Raw_lwt=Lwt
module Lwt=struct include Raw_lwt let async body=(ops()).async body let pick=observed_pick end
module List=struct include List let sort cmp names=emit("sort:"^String.concat","names);List.sort cmp names end
module Hashtbl=struct include Hashtbl let fold fn table initial=emit"entries";Hashtbl.fold fn table initial end
let float_of_int n=emit("float:"^string_of_int n);float_of_int n
module Logs=struct
 let log kind fn=emit(kind^".begin");if !logging then fn(fun fmt->Printf.ksprintf(fun text->emit(kind^":"^text);(!after_log)())fmt);emit(kind^".end")
 let info fn=log"info"fn
 let err fn=log"error"fn
end
module Duration=struct let of_ms ms=emit("milliseconds:"^string_of_int ms);`Ms ms let of_sec seconds=emit("seconds:"^string_of_int seconds);`Seconds seconds end
module Mirage_sleep=struct let ns=function `Ms ms->(ops()).sleep_ms ms|`Seconds seconds->(ops()).sleep_seconds seconds end
module Lx=struct
 module Guest=struct let image_bounds()=let ending=(ops()).image_end()in 1,ending let console_write=console_write end
 module Mem=struct let lo=1000 let hi=hi let total_free()=emit"free";hi:= !hi+1;4*1024*1024 end
 module Tty=struct let create ~rows ~cols()=(ops()).terminal rows cols end
 module Kernel=struct
  let notify=notify let mono_ns()=(ops()).now() let syscalls=syscalls
  let start_init ~argv ~env ~cwd ~tty ~stdin_null=(ops()).init tty argv env cwd stdin_null
 end
 module Workspace=struct let checkpoint workspace=(ops()).checkpoint workspace end
 module Vfs=struct let lookup ~cwd:_ path=(ops()).lookup path let read_string node=(ops()).read node end
end
let rows()=(ops()).rows() let cols()=(ops()).cols()
let console()=match(ops()).console()with P.Console_raw->`Raw|P.Console_screen->`Screen|P.Console_quiet->`Quiet
let cmd()=(ops()).command() let words text=(ops()).words text
let keys()=(ops()).keys() let drive tty script=(ops()).drive tty script
let cwd()=(ops()).cwd() let stdin_null()=(ops()).stdin_null()
let timeout()=(ops()).timeout() let dumps()=(ops()).dump_paths()
let show_screen (tty:tty) label=emit(Printf.sprintf"show:%d:%s"tty.id label)
let exit code=emit("exit:"^string_of_int code);raise(Exit code)
let summary n size img_end=
 Logs.info(fun m->m "rootfs: %d entries, %d MiB; guest memory %#x-%#x (%d MiB free); unikernel ends at %#x"
  n(size lsr 20)Lx.Mem.lo !Lx.Mem.hi(Lx.Mem.total_free()lsr 20)img_end)
let log_exec argv=Logs.info(fun m->m "exec %s"(String.concat" "argv))
let log_exit code dt=Logs.info(fun m->m "agent exited with status %d after %.2fs and %d system calls"code dt !Lx.Kernel.syscalls)
let log_timeout dt=Logs.info(fun m->m "timeout after %.2fs and %d system calls"dt !Lx.Kernel.syscalls)
let checkpoint_error e=Logs.err(fun m->m "workspace checkpoint failed: %s"(Printexc.to_string e))
let dump_file path text=Logs.info(fun m->m "----- dump %s (%d bytes) -----"path(String.length text))
let dump_missing path=Logs.info(fun m->m "dump %s: nothing there"path)
let run size n env workspace=
    let _, img_end = Lx.Guest.image_bounds () in
    Logs.info (fun m -> m "rootfs: %d entries, %d MiB; guest memory %#x-%#x (%d MiB free); unikernel ends at %#x"
      n (size lsr 20) Lx.Mem.lo !Lx.Mem.hi (Lx.Mem.total_free () lsr 20) img_end);
    let tty = Lx.Tty.create ~rows:(rows ()) ~cols:(cols ()) () in
    tty.on_change <- Lx.Kernel.notify;
    (match console () with
    | `Raw -> tty.on_output <- Lx.Guest.console_write
    | _ -> ());
    let argv = words (cmd ()) in
    Logs.info (fun m -> m "exec %s" (String.concat " " argv));
    let t0 = Lx.Kernel.mono_ns () in
    Lwt.async (fun () -> Mirage_sleep.ns (Duration.of_ms 200) >>= fun () -> drive tty (keys ()));
    let main = Lx.Kernel.start_init ~argv ~env ~cwd:(cwd ()) ~tty ~stdin_null:(stdin_null ()) >|= fun st -> `Exit st in
    let limit = if timeout () > 0 then [ (Mirage_sleep.ns (Duration.of_sec (timeout ())) >|= fun () -> `Timeout) ] else [] in
    Lwt.pick (main :: limit) >>= fun r ->
    let dt = float_of_int (Lx.Kernel.mono_ns () - t0) /. 1e9 in
    if console () <> `Quiet then show_screen tty "final";
    let code =
      match r with
      | `Exit st ->
          let code = if st land 0x7f = 0 then (st lsr 8) land 0xff else 128 + (st land 0x7f) in
          Logs.info (fun m -> m "agent exited with status %d after %.2fs and %d system calls" code dt !Lx.Kernel.syscalls);
          code
      | `Timeout ->
          Logs.info (fun m -> m "timeout after %.2fs and %d system calls" dt !Lx.Kernel.syscalls);
          124
    in
    (match workspace with None -> Lwt.return_true | Some w ->
      Lwt.catch (fun () -> Lx.Workspace.checkpoint w >|= fun () -> true)
        (fun e -> Logs.err(fun m -> m "workspace checkpoint failed: %s" (Printexc.to_string e));Lwt.return_false)) >>= fun saved ->
    let code=if not saved && code=0 then 1 else code in
    (* --dump PATH: files under PATH, for reading an agent's in-VM logs *)
    let rec dump path =
      match Lx.Vfs.lookup ~cwd:"/" path with
      | Some ({ kind = File _; _ } as n) ->
          Lx.Vfs.read_string n >|= fun s ->
          Logs.info (fun m -> m "----- dump %s (%d bytes) -----" path (String.length s));
          Lx.Guest.console_write (s ^ "\n")
      | Some { kind = Dir h; _ } ->
          let names = List.sort compare (Hashtbl.fold (fun k _ acc -> k :: acc) h []) in
          Lwt_list.iter_s (fun k -> dump (path ^ "/" ^ k)) names
      | _ -> Logs.info (fun m -> m "dump %s: nothing there" path); Lwt.return_unit
    in
    Lwt_list.iter_s dump (dumps ()) >>= fun () ->
    if code <> 0 then exit code;
    Lwt.return_unit
