(* spawn_program/run_program frozen from 837592a. Only resource boundaries
   and mutable-field accesses are instrumented below; policy stays original. *)
open Lwt.Infix
let (let*)=Lwt.bind
module Process=Kernel_process
exception Fault
exception Foreign of int
let scope=Lwt.new_key()
let events:(string*int list*string list*int option)list ref=ref[]
let fault_at=ref None and index=ref 0
let fault=ref Fault
let hook=ref(fun _->())
let emit name ints texts=events:=(name,ints,texts,Lwt.get scope)::!events;let at= !index in incr index;if Some at= !fault_at then raise !fault;(!hook)name
let fresh=ref 100
let identifier()=let id= !fresh in incr fresh;id
module String=struct
 include String
 let length text=emit "text.length"[][text];String.length text
 let sub text offset size=emit "text.slice"[offset;size][text];String.sub text offset size
 let index_opt text char=emit "text.index"[Char.code char][text];String.index_opt text char
end
module Buffer=struct
 type t={id:int;data:Buffer.t}
 let all:t list ref=ref[]
 let create capacity=emit "buffer.new"[capacity][];let b={id=identifier();data=Stdlib.Buffer.create capacity}in all:=b::!all;b
 let add_string b text=emit "buffer.append"[b.id][text];Stdlib.Buffer.add_string b.data text
 let length b=emit "buffer.size"[b.id][];Stdlib.Buffer.length b.data
 let contents b=emit "buffer.contents"[b.id][];Stdlib.Buffer.contents b.data
 let clear b=emit "buffer.clear"[b.id][];Stdlib.Buffer.clear b.data
 let sub b offset size=emit "buffer.slice"[b.id;offset;size][];Stdlib.Buffer.sub b.data offset size
end
type pipe={pbuf:Buffer.t;mutable readers:int;mutable writers:int;mutable pgen:int}
type obj={oid:int;mutable k:kind;mutable fl:int;mutable refs:int;mutable pos:int}
and kind=Null|PipeR of pipe|PipeW of pipe
and fd={obj:obj}
type proc={mutable process_state:((int,fd)Hashtbl.t,thread,unit,int,int,unit)Process.process_state}
and thread={tid:int;proc:proc;ctx:int}
let pipes:pipe list ref=ref[]
let register_pipe pipe=if not(List.exists(fun p->p==pipe)!pipes)then pipes:=pipe::!pipes;pipe
let pipe_id pipe=ignore(register_pipe pipe);pipe.pbuf.id
let assign name p update=emit("process."^name)[][];p.process_state<-update p.process_state
let pid p=emit "process.pid"[][];p.process_state.Process.proc_pid
let status p=emit "process.status"[][];p.process_state.Process.proc_status
let threads p=emit "process.threads"[][];p.process_state.Process.proc_threads
let writers pipe=emit "pipe.writers"[pipe_id pipe][];pipe.writers
let set_readers pipe value=emit "pipe.readers"[pipe_id pipe;value][];pipe.readers<-value
let procs:(int,proc)Hashtbl.t=Hashtbl.create 8
let children:proc list ref=ref[]
let new_proc ?parent ()=emit "process.new"[if Option.is_some parent then 1 else 0][];let id=identifier()in
 let p={process_state=Process.initial id(Option.map(fun p->p.process_state)parent)(Hashtbl.create 8)()}in
 children:=p::!children;Hashtbl.replace procs id p;p
let new_thread ~tid p ctx=emit "thread.new"[tid;ctx][];let t={tid;proc=p;ctx}in p.process_state<-Process.with_threads p.process_state(t::p.process_state.Process.proc_threads);t
module Guest=struct let ctx_new()=emit "context.new"[][];identifier()end
let mkobj ?(fl=2)kind=let kind=match kind with PipeR pp->ignore(register_pipe pp);kind|PipeW pp->ignore(register_pipe pp);kind|Null->kind in
 emit "object.new"[fl;(match kind with Null->0|PipeR p->pipe_id p|PipeW p-> -(pipe_id p))][];{oid=identifier();k=kind;fl;refs=1;pos=0}
let install_fd p obj=emit "descriptor.install"[obj.oid][];let rec find n=if Hashtbl.mem p.process_state.Process.proc_fds n then find(n+1)else n in
 let fd=find 0 in Hashtbl.replace p.process_state.Process.proc_fds fd{obj};fd
let get_fd p fd=emit "descriptor"[fd][];Hashtbl.find_opt p.process_state.Process.proc_fds fd
let obj_open obj=emit "object.open"[obj.oid][];obj.refs<-obj.refs+1
let remove id=emit "process.remove"[id][];Hashtbl.remove procs id
module Vfs=struct
 type kind=File of unit|Other
 type node={id:int;kind:kind;mode:int}
 let normalize ~cwd path=emit "normalize"[][cwd;path];"normalized:"^cwd^":"^path
end
let found:(Vfs.node*string)option ref=ref None
let find_exec p env path=emit "find"[](p.process_state.Process.proc_cwd::path::env);!found
let trace=ref false
let get_trace()=emit "trace"[][];!trace
let log_enabled=ref true
module Log=struct
 let info fn=emit "log.info"[][];if !log_enabled then fn(Printf.ksprintf(fun text->emit "log.text"[][text]))
end
type delivery=Now|Failed|Thrown|Later
let head_mode=ref Now and input_mode=ref Now and exec_mode=ref Now and sink_mode=ref Now
let pending:(string*(unit->unit))list ref=ref[]
let deliver mode label value=
 match mode with Thrown->raise(Foreign 41)|Failed->Lwt.fail(Foreign 43)|Now->Lwt.return value|Later->
 let promise,resolver=Lwt.task()in Lwt.on_cancel promise(fun()->emit(label^".cancel")[][]);
 pending:= !pending@[label,(fun()->if Lwt.is_sleeping promise then Lwt.wakeup_later resolver value)];promise
module Elf=struct
 let text=ref "\127ELF"
 let head node length=emit "head"[node.Vfs.id;length][];deliver !head_mode "head" !text
end
let input_text=ref "input"
let input()=emit "input"[][];deliver !input_mode "input" !input_text
let changed=()
module Lwt_condition=struct
 let wait ()=emit "wait"[][];deliver Later "wait" ()
end
let notify()=emit "notify"[][]
let proc_exit p value=emit "process.exit"[value][];p.process_state<-Process.with_status p.process_state(Some value);
 p.process_state<-Process.with_threads p.process_state[];
 Hashtbl.iter(fun _ f->match f.obj.k with PipeW pp->pp.writers<-0|_->())p.process_state.Process.proc_fds
let spawned=ref 0
let spawn_thread_ref=ref(fun _->incr spawned;emit "spawn"[][])
let exec_result=ref 0 and exit_status:int option ref=ref(Some 0)
let initial_out=ref "stdout" and initial_err=ref "stderr"
let has_threads=ref true
let do_execve_ref=ref(fun th path argv env->emit "exec"[](path::argv@env);
 let p=th.proc in Hashtbl.iter(fun fd f->match f.obj.k with PipeW pp->
  Stdlib.Buffer.add_string pp.pbuf.data(if fd=1 then !initial_out else !initial_err);pp.writers<-(if Option.is_some !exit_status then 0 else 1)|_->())p.process_state.Process.proc_fds;
 p.process_state<-Process.with_status p.process_state !exit_status;
 if not !has_threads then p.process_state<-Process.with_threads p.process_state[];
 deliver !exec_mode "exec" !exec_result)
let error_text path errno=emit "error.text"[errno][path];Printf.sprintf "sh: %s: cannot execute (errno %d)\n"path errno
let sink label text=emit("sink."^label)[][text];deliver !sink_mode("sink."^label)()
let o_wronly=1
let process_remove=remove
module Hashtbl=struct include Hashtbl let remove table id=if table==procs then process_remove id else Hashtbl.remove table id end

let spawn_program p ~cwd ~env argv ~stdin ~out ~err =
  let envl = List.rev_map (fun (k, v) -> k ^ "=" ^ v) env in
  match argv with
  | [] -> Lwt.return_none
  | prog :: _ -> (
      let lookup = { process_state = Process.with_cwd p.process_state cwd } in
      match find_exec lookup envl prog with
      | Some ({ kind = File _; mode; _ } as node, full) when mode land 0o111 <> 0 ->
          Lwt.catch (fun () -> Elf.head node 4) (fun _ -> Lwt.return "") >>= fun head ->
          if head <> "\127ELF" then Lwt.return_none
          else begin
            let* input = match stdin with Some f -> f () >|= Option.some | None -> Lwt.return_none in
            let c = new_proc ~parent:p () in
            (* its own address space from the start, like init: the shell's
               process may still share its parent's (a vfork child) *)
            (let __value = (0) in assign "space" (c) (fun state -> Process.with_space state __value)); (let __value = (None) in assign "gspace" (c) (fun state -> Process.with_gspace state __value)); (let __value = (None) in assign "hvm" (c) (fun state -> Process.with_hvm state __value)); (let __value = (None) in assign "owned_space" (c) (fun state -> Process.with_owned_space state __value));
            (let __value = (Vfs.normalize ~cwd:"/" cwd) in assign "cwd" (c) (fun state -> Process.with_cwd state __value));
            (match input with
            | Some s ->
                let pp = { pbuf = Buffer.create (String.length s); readers = 1; writers = 0; pgen = 0 } in
                Buffer.add_string pp.pbuf s;
                ignore (install_fd c (mkobj ~fl:0 (PipeR pp)))
            | None -> (
                match get_fd p 0 with
                | Some f -> obj_open f.obj; ignore (install_fd c f.obj)
                | None -> ignore (install_fd c (mkobj Null))));
            let pipe () = { pbuf = Buffer.create 4096; readers = 1; writers = 1; pgen = 0 } in
            let po = pipe () and pe = pipe () in
            ignore (install_fd c (mkobj ~fl:o_wronly (PipeW po)));
            ignore (install_fd c (mkobj ~fl:o_wronly (PipeW pe)));
            let th = new_thread ~tid:(pid c) c (Guest.ctx_new ()) in
            if get_trace () then Log.info (fun m -> m "[%d] shell runs %s as [%d]" (pid p) (String.concat " " argv) (pid c));
            let* r = !do_execve_ref th full argv envl in
            if r < 0 then begin
              proc_exit c ((126 land 0xff) lsl 8);
              (let __value = (true) in assign "reaped" (c) (fun state -> Process.with_reaped state __value));
              Hashtbl.remove procs (pid c);
              err (error_text prog (-r)) >|= fun () -> Some 126
            end
            else begin
              if (threads c) <> [] then !spawn_thread_ref th;
              let rec drain pp sink =
                if Buffer.length pp.pbuf > 0 then begin
                  let s = Buffer.contents pp.pbuf in
                  Buffer.clear pp.pbuf;
                  notify ();
                  sink s >>= fun () -> drain pp sink
                end
                else if writers pp <= 0 then Lwt.return_unit
                else Lwt_condition.wait changed >>= fun () -> drain pp sink
              in
              let rec exited () = match (status c) with Some st -> Lwt.return st | None -> Lwt_condition.wait changed >>= exited in
              let finish () =
                (* the shell gave up on it (timeout, an interrupted turn) *)
                if (status c) = None then proc_exit c 9;
                set_readers po 0; set_readers pe 0;
                (let __value = (true) in assign "reaped" (c) (fun state -> Process.with_reaped state __value));
                Hashtbl.remove procs (pid c);
                notify ();
                Lwt.return_unit
              in
              Lwt.finalize
                (fun () ->
                  Lwt.both (Lwt.both (drain po out) (drain pe err)) (exited ()) >|= fun (_, st) ->
                  Some (if st land 0x7f = 0 then (st lsr 8) land 0xff else 128 + (st land 0x7f)))
                finish
            end
          end
      | _ -> Lwt.return_none)

(* Run a guest program to completion from the unikernel itself (setup at
   boot), with no input: its exit status, stdout and stderr. *)
let run_program ~cwd ~env argv =
  let p = new_proc () in
  (let __value = (cwd) in assign "cwd" (p) (fun state -> Process.with_cwd state __value));
  let o = Buffer.create 256 and e = Buffer.create 256 in
  let add b s = Buffer.add_string b s; Lwt.return_unit in
  let envl = List.filter_map (fun x -> match String.index_opt x '=' with Some i -> Some (String.sub x 0 i, String.sub x (i + 1) (String.length x - i - 1)) | None -> None) env in
  Lwt.finalize
    (fun () -> spawn_program p ~cwd ~env:(List.rev envl) argv ~stdin:(Some (fun () -> Lwt.return "")) ~out:(add o) ~err:(add e))
    (fun () -> (let __value = (Some 0) in assign "status" (p) (fun state -> Process.with_status state __value)); (let __value = (true) in assign "reaped" (p) (fun state -> Process.with_reaped state __value)); Hashtbl.remove procs (pid p); Lwt.return_unit)
  >|= fun rc -> (Option.value rc ~default:127, Buffer.contents o, Buffer.contents e)

