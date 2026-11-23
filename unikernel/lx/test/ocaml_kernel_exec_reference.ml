(* find_exec and do_execve frozen from ed22091. Primitive stand-ins below
   instrument effects; the original function bodies retain their policy. *)
module P=Kernel_process
open Lwt.Infix
let (let*)=Lwt.bind
exception Fault
exception Unknown of int
let scope=Lwt.new_key()
let events:(string*int list*string list*int option)list ref=ref[]
let fault_at=ref None
let fault=ref Fault
let event_index=ref 0
let hook=ref(fun _->())
let after=ref(fun _->())
let emit name ints strings=
 events:=(name,ints,strings,Lwt.get scope)::!events;
 let index= !event_index in incr event_index;
 if Some index= !fault_at then raise !fault;
 (!hook)name
module Vfs=struct
 type kind=File|Builtin of string
 type node={id:int;kind:kind;contents:string}
 exception Err of int
 let entries:(string*string*node)list ref=ref[]
 let lookup ~cwd path=emit "lookup" [] [cwd;path];List.find_map(fun(c,p,n)->if c=cwd&&p=path then Some n else None)!entries
 let normalize ~cwd path=emit "normalize" [] [cwd;path];"normalized:"^cwd^":"^path
end
module Guest=struct
 type ctx={id:int;registers:int array}
 let r_sp=31 and r_pc=32 and r_pstate=33 and r_tpidr=34
 let with_space value body=emit "scope.enter" [] [];Lwt.with_value scope value body
 let poke address bytes=emit "poke" [address][bytes]
 let sync_icache()=emit "sync" [] []
end
type fd={id:int;cloexec:bool;mutable closed:bool}
type proc={mutable process_state:((int,fd)Hashtbl.t,thread,int,int,int,unit)P.process_state}
and thread={mutable tid:int;mutable proc:proc;ctx:Guest.ctx;mutable alive:bool;mutable clear_tid:int;mutable sigmask:int;mutable altstack:int*int*int;mutable pending:int list}
module Process=struct
 include P
 let with_threads state value=emit "threads" (state.P.proc_pid::List.map(fun t->t.tid)value)[];P.with_threads state value
 let with_exe state value=emit "exe" [state.P.proc_pid][value];P.with_exe state value
 let with_cmdline state value=emit "cmdline" [state.P.proc_pid]value;P.with_cmdline state value
 let with_env state value=emit "env" [state.P.proc_pid]value;P.with_env state value
 let with_maps state value=emit "maps.clear" [state.P.proc_pid] [];P.with_maps state value
 let with_fmaps state value=emit "file.maps" (state.P.proc_pid::List.concat_map(fun(a,n)->[a;n])value)[];P.with_fmaps state value
 let with_sigreturn_pc state value=emit "sigreturn" [state.P.proc_pid;value][];P.with_sigreturn_pc state value
 let with_brk_lo state value=emit "brk.low" [state.P.proc_pid;value][];P.with_brk_lo state value
 let with_brk state value=emit "brk" [state.P.proc_pid;value][];P.with_brk state value
 let with_brk_hi state value=emit "brk.high" [state.P.proc_pid;value][];P.with_brk_hi state value
end
let assign name p update=p.process_state<-update p.process_state;(!after)name
let set_alive t value=emit "alive" [t.tid;Bool.to_int value][];t.alive<-value
let set_reg t index value=emit "register" [t.tid;t.ctx.id;index;value][];t.ctx.registers.(index)<-value
let close_cloexec p=emit "close.cloexec" [p.process_state.P.proc_pid][];
 Hashtbl.filter_map_inplace(fun _ fd->if fd.cloexec then(emit "fd.close" [fd.id][];fd.closed<-true;None)else Some fd)p.process_state.P.proc_fds
let release_vfork p=emit "release.vfork" [p.process_state.P.proc_pid][];p.process_state<-P.with_vfork_waiter p.process_state None
let run_builtin p name argv env=emit "run.builtin" [p.process_state.P.proc_pid][name;String.concat "\000" argv;String.concat "\000" env]
let leave_fixed p=emit "leave.fixed" [p.process_state.P.proc_pid][];p.process_state<-P.with_fixed p.process_state[]
let drop_space p=emit "drop.space" [p.process_state.P.proc_pid][];
 p.process_state<-{p.process_state with P.proc_space=0;proc_gspace=None;proc_hvm=None;proc_owned_space=None}
let add_map p address length=emit "add.map" [p.process_state.P.proc_pid;address;length][];
 p.process_state<-P.with_maps p.process_state((address,length)::p.process_state.P.proc_maps)
let claim_fixed p ~ino segments=emit "claim" (p.process_state.P.proc_pid::ino::List.concat_map(fun(a,n,w)->[a;n;Bool.to_int w])segments)[];
 p.process_state<-P.with_fixed p.process_state(ino::p.process_state.P.proc_fixed);`Fresh
module Mem=struct
 let allocated=ref(Some 0x9010)
 let alloc length=emit "allocate" [length][];!allocated
 let round_up value=(value+4095)land lnot 4095
end
let delayed=ref 0
let pending:(string*(unit->unit))list ref=ref[]
let head_error:exn option ref=ref None
let load_error:exn option ref=ref None
let async_value bit name error value=
 if !delayed land bit=0 then match error with None->Lwt.return value|Some e->Lwt.fail e
 else let promise,resolver=Lwt.wait()in pending:= !pending@[name,(fun()->match error with None->Lwt.wakeup_later resolver value|Some e->Lwt.wakeup_later_exn resolver e)];promise
module Elf=struct
 exception Bad of string
 type image={entry:int;brk:int;maps:(int*int)list;fixed:(int*int*bool)list}
 let image=ref{entry=0x2210;brk=0x3501;maps=[0x4000,8192;0x7000,4096];fixed=[0x9000,4096,false;0xa000,4096,true]}
 let head node length=emit "head" [node.Vfs.id;length][];
  async_value 1 "head" !head_error(String.sub node.Vfs.contents 0(min length(String.length node.Vfs.contents)))
 let load ~claim ~resolve node=emit "load" [node.Vfs.id][];
  ignore(resolve "/lib/ld.so");ignore(claim ~ino:node.Vfs.id (!image).fixed);
  async_value 2 "load" !load_error !image
 let setup_stack img ~argv ~envp ~execfn=emit "stack" [img.entry][String.concat "\000" argv;String.concat "\000" envp;execfn];0x10ff0,(0x10000,4096)
end
module Log=struct
 let warn f=f(fun fmt->Printf.ksprintf(fun message->emit "warning" [] [message])fmt)
end
let enoent=2
let builtin_of_node(n:Vfs.node)=match n.kind with Vfs.Builtin b->Some b|_->None

(* Resolve an executable path (PATH lookup when no slash). *)
let find_exec p env path =
  if String.contains path '/' then Vfs.lookup ~cwd:(p).process_state.Process.proc_cwd path |> Option.map (fun n -> (n, Vfs.normalize ~cwd:(p).process_state.Process.proc_cwd path))
  else
    let pathvar =
      match List.find_opt (fun e -> String.length e > 5 && String.sub e 0 5 = "PATH=") env with
      | Some e -> String.sub e 5 (String.length e - 5)
      | None -> "/usr/local/bin:/usr/bin:/bin"
    in
    List.find_map
      (fun d -> let f = d ^ "/" ^ path in Vfs.lookup ~cwd:"/" f |> Option.map (fun n -> (n, f)))
      (String.split_on_char ':' pathvar)


let rec do_execve th path argv env : int Lwt.t =
  let p = th.proc in
  match find_exec p env path with
  | None -> Lwt.return (-enoent)
  | Some (node, full) -> (
      match builtin_of_node node with
      | Some name ->
          (* the process becomes an OCaml builtin; its guest threads end *)
          List.iter (fun t -> set_alive t false) (p).process_state.Process.proc_threads;
          (let __kykeon_process_value = ([]) in let __kykeon_process_target = (p) in assign "threads" __kykeon_process_target (fun state -> Process.with_threads state __kykeon_process_value));
          close_cloexec p;
          (let __kykeon_process_value = (full) in let __kykeon_process_target = (p) in assign "exe" __kykeon_process_target (fun state -> Process.with_exe state __kykeon_process_value));
          (let __kykeon_process_value = (argv) in let __kykeon_process_target = (p) in assign "cmdline" __kykeon_process_target (fun state -> Process.with_cmdline state __kykeon_process_value));
          release_vfork p;
          run_builtin p name argv env;
          Lwt.return 0
      | None ->
          Lwt.catch
            (fun () ->
              (* #! scripts *)
              let* head = Elf.head node 256 in
              if String.length head > 2 && String.sub head 0 2 = "#!" then begin
                let line = match String.index_opt head '\n' with Some i -> String.sub head 2 (i - 2) | None -> String.sub head 2 (String.length head - 2) in
                let parts = List.filter (( <> ) "") (String.split_on_char ' ' (String.trim line)) in
                match parts with
                | interp :: iargs -> do_execve th interp ((interp :: iargs) @ (full :: List.tl argv)) env
                | [] -> Lwt.return (-8)
              end
              else begin
                (* a vfork child shares its parent's maps until exec; the
                   new image's maps are its own *)
                let old_maps = (p).process_state.Process.proc_maps in
                (let __kykeon_process_value = ([]) in let __kykeon_process_target = (p) in assign "maps.clear" __kykeon_process_target (fun state -> Process.with_maps state __kykeon_process_value));
                leave_fixed p;
                drop_space p;
                (* from here on the process lives in its new image *)
                Guest.with_space None @@ fun () ->
                let* img = Elf.load ~claim:(claim_fixed p) ~resolve:(fun s -> Vfs.lookup ~cwd:"/" s) node in
                List.iter (fun (a, l) -> add_map p a l) img.maps;
                (* file-backed: MADV_DONTNEED must not zero these *)
                (let __kykeon_process_value = (img.maps @ List.map (fun (a, l, _) -> (a, l)) img.fixed) in let __kykeon_process_target = (p) in assign "file.maps" __kykeon_process_target (fun state -> Process.with_fmaps state __kykeon_process_value));
                let sp, (sb, sl) = Elf.setup_stack img ~argv ~envp:env ~execfn:full in
                add_map p sb sl;
                (* Linux/arm64 provides a signal return trampoline when libc
                   leaves SA_RESTORER unset. glibc relies on this; musl normally
                   supplies its own. Keep it in this image's owned mappings. *)
                let sr = match Mem.alloc 4096 with Some a -> a | None -> raise (Elf.Bad "out of memory for signal trampoline") in
                add_map p sr 4096;
                Guest.poke sr "\x68\x11\x80\xd2\x01\x00\x00\xd4"; (* mov x8,#139; svc #0 *)
                Guest.sync_icache ();
                (let __kykeon_process_value = (sr) in let __kykeon_process_target = (p) in assign "sigreturn" __kykeon_process_target (fun state -> Process.with_sigreturn_pc state __kykeon_process_value));
                ignore old_maps;
                (* the calling thread becomes the only thread *)
                List.iter (fun t -> if t != th then set_alive t false) (p).process_state.Process.proc_threads;
                (let __kykeon_process_value = ([ th ]) in let __kykeon_process_target = (p) in assign "threads" __kykeon_process_target (fun state -> Process.with_threads state __kykeon_process_value));
                close_cloexec p;
                (let __kykeon_process_value = (full) in let __kykeon_process_target = (p) in assign "exe" __kykeon_process_target (fun state -> Process.with_exe state __kykeon_process_value));
                (let __kykeon_process_value = (argv) in let __kykeon_process_target = (p) in assign "cmdline" __kykeon_process_target (fun state -> Process.with_cmdline state __kykeon_process_value));
                (let __kykeon_process_value = (env) in let __kykeon_process_target = (p) in assign "env" __kykeon_process_target (fun state -> Process.with_env state __kykeon_process_value));
                (let __kykeon_process_value = (Mem.round_up img.brk) in let __kykeon_process_target = (p) in assign "brk.low" __kykeon_process_target (fun state -> Process.with_brk_lo state __kykeon_process_value));
                (let __kykeon_process_value = ((p).process_state.Process.proc_brk_lo) in let __kykeon_process_target = (p) in assign "brk" __kykeon_process_target (fun state -> Process.with_brk state __kykeon_process_value));
                (let __kykeon_process_value = ((p).process_state.Process.proc_brk_lo) in let __kykeon_process_target = (p) in assign "brk.high" __kykeon_process_target (fun state -> Process.with_brk_hi state __kykeon_process_value));
                for i = 0 to 30 do set_reg th i 0 done;
                set_reg th Guest.r_sp sp;
                set_reg th Guest.r_pc img.entry;
                set_reg th Guest.r_pstate 0x3c4;
                set_reg th Guest.r_tpidr 0;
                release_vfork p;
                Lwt.return 0
              end)
            (function
              | Elf.Bad m -> Log.warn (fun f -> f "execve %s: %s" full m); Lwt.return (-8)
              | Vfs.Err e -> Lwt.return (-e)
              | e -> Lwt.fail e))
