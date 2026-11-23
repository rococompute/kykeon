(* Frozen JJ initialization expression from d8c3bb9. *)
open Lwt.Infix
exception Fault
let events=ref [] and count=ref 0 and after=ref None and fault_kind=ref 0
let context=Lwt.new_key()
let emit text=events:=(Printf.sprintf "%d:%s"(Option.value~default:(-1)(Lwt.get context))text)::!events;
 let n= !count in incr count;if Some n= !after then match !fault_kind with 0->raise Fault|1->failwith "jj injected"|_->invalid_arg "jj injected"
type operations=(int,(string*string)list)Boot_jj_adapter.operations
let effects:operations option ref=ref None
let ops()=Option.get !effects
let logging=ref 1 and deferred=ref [] and on_log=ref(fun()->())
module Logs=struct
 let log kind fn=emit(kind^".begin");(!on_log)();
  let body()=fn(fun fmt->Printf.ksprintf(fun text->emit(kind^":"^text))fmt)in
  (match !logging with 0->()|1->body()|2->body();body()|_->deferred:=body::!deferred);
  emit(kind^".end")
 let warn fn=log "warn" fn let info fn=log "info" fn
end
module String=struct include String let trim text=emit("trim:"^text);String.trim text end
let float_of_int n=emit("float:"^string_of_int n);float_of_int n
module Lx=struct
 module Vfs=struct let lookup ~cwd path=if cwd<>"/"then failwith "cwd";(ops()).lookup path end
 module Kernel=struct
  let run_program ~cwd ~env argv=(ops()).run cwd env argv
  let mono_ns()=(ops()).clock()
 end
end
let jj_init()=(ops()).setting()
let missing dir=Logs.warn(fun m->m "--jj-init %s: no /usr/bin/jj"dir)
let failed dir rc error=Logs.warn(fun m->m "--jj-init %s: jj exited %d: %s"dir rc(String.trim error))
let ready dir start=Logs.info(fun m->m "jj repository at %s (%.2fs)"dir(float_of_int(Lx.Kernel.mono_ns()-start)/.1e9))
let run env=
    (match jj_init () with
    | "" -> Lwt.return_unit
    | dir when Lx.Vfs.lookup ~cwd:"/" "/usr/bin/jj" = None -> Logs.warn (fun m -> m "--jj-init %s: no /usr/bin/jj" dir); Lwt.return_unit
    | dir when Lx.Vfs.lookup ~cwd:"/" (dir ^ "/.jj") <> None || Lx.Vfs.lookup ~cwd:"/" (dir ^ "/.git") <> None -> Lwt.return_unit
    | dir ->
        let run argv = Lx.Kernel.run_program ~cwd:dir ~env ("/usr/bin/jj" :: argv) in
        let t0 = Lx.Kernel.mono_ns () in
        run [ "git"; "init"; "--colocate" ] >>= fun (rc, _, e) ->
        (if rc <> 0 then Lwt.return (rc, "", e) else run [ "commit"; "-m"; "kykeon: the workspace when this run began" ]) >|= fun (rc, _, e) ->
        if rc <> 0 then Logs.warn (fun m -> m "--jj-init %s: jj exited %d: %s" dir rc (String.trim e))
        else Logs.info (fun m -> m "jj repository at %s (%.2fs)" dir (float_of_int (Lx.Kernel.mono_ns () - t0) /. 1e9)))
