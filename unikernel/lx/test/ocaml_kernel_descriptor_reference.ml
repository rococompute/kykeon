(* Descriptor policies frozen at 7f0548d, with primitive instrumentation. *)
exception Fault
let events : (string*int list)list ref=ref []
let failure=ref None
let index=ref 0
let emit name values=events:=(name,values)::!events;let at= !index in incr index;if Some at= !failure then raise Fault
let deferred : (int*(unit->unit))list ref=ref []
module Lwt=struct
 let return x=x
 let return_unit=()
 let async f=emit "async" [];f()
 let catch f h=try f()with _->h Fault
 let bind queue f=emit "queue" [queue];deferred:=(queue,f)::!deferred
end
type pipe={id:int;pbuf:Buffer.t;mutable readers:int;mutable writers:int;mutable pgen:int}
type flow={id:int;close:unit->unit}
type terminal={termios:Bytes.t;mutable ws_rows:int;mutable ws_cols:int;mutable pgrp:int;input:Buffer.t}
type sock={rx:Buffer.t;id:int;mutable flow:flow option;mutable wq:int}
type obj={id:int;mutable k:okind;mutable fl:int;mutable pos:int;mutable refs:int;mutable opath:string}
and okind=Reg of int|Dirh of int*int option ref|Tty of terminal|PipeR of pipe|PipeW of pipe|Sockpair of{rx:pipe;tx:pipe;creator_pid:int}|Sock of sock|Null|Zero|Rand|Other
type fd={obj:obj;mutable cloexec:bool}
type proc={fds:(int,fd)Stdlib.Hashtbl.t}
module Hashtbl=struct
 let find_opt h n=emit "lookup" [n];Stdlib.Hashtbl.find_opt h n
 let find h n=emit "required" [n];Stdlib.Hashtbl.find h n
 let mem h n=emit "member" [n];Stdlib.Hashtbl.mem h n
 let replace h n f=emit "insert" [n;f.obj.id;if f.cloexec then 1 else 0];Stdlib.Hashtbl.replace h n f
 let remove h n=emit "remove" [n];Stdlib.Hashtbl.remove h n
 let fold f h acc=emit "keys" [];Stdlib.Hashtbl.fold f h acc
end
module Guest=struct
 let set_u16 a v=emit "write16" [a;v]
 let set_u32 a v=emit "write32" [a;v]
 let get_u32 a=emit "read32" [a];Kernel_policy.u32(a lxor(!index lsl 16))
 let peek a length=emit "peek" [a;length];String.init length(fun i->Char.chr((a+i)land 255))
 let poke_sub a bytes offset length=emit "poke-sub"(a::offset::length::List.init length(fun i->Char.code(Bytes.get bytes(offset+i))))
end
module Tty=struct let resize t rows cols=emit "resize" [rows;cols];t.ws_rows<-rows;t.ws_cols<-cols end
let termios_copy t value=emit "termios-copy"(List.init(String.length value)(fun i->Char.code value.[i]));Bytes.blit_string value 0 t.termios 0 36
let set_group t v=emit "group" [v];t.pgrp<-v

module Vfs=struct let size n=emit "size" [n];n end
let notify()=emit "notify" []
let ebadf=9 and einval=22 and espipe=29 and enotty=25
let o_cloexec=0o2000000 and o_nonblock=0o4000 and o_append=0o2000
let pipe_cap=Kernel_policy.pipe_capacity
let u32=Kernel_policy.u32
let ret=Lwt.return
let set_readers(p:pipe)v=emit "readers" [p.id;v];p.readers<-v
let set_writers(p:pipe)v=emit "writers" [p.id;v];p.writers<-v
let set_generation(p:pipe)v=emit "generation" [p.id;v];p.pgen<-v
let set_refs(o:obj)v=emit "refs" [o.id;v];o.refs<-v
let set_flags(o:obj)v=emit "flags" [o.id;v];o.fl<-v
let set_position(o:obj)v=emit "position" [o.id;v];o.pos<-v
let set_cloexec(f:fd)v=emit "cloexec" [f.obj.id;if v then 1 else 0];f.cloexec<-v
let clear_flow(k:sock)=emit "clear-flow" [k.id];k.flow<-None
let clear_directory(o:obj)=emit "clear-directory" [o.id];match o.k with Dirh(_,snap)->snap:=None|_->assert false
let get_fd p n=Hashtbl.find_opt p.fds n
let alloc_fd ?(min = 0) p =
  let rec go i = if Hashtbl.mem p.fds i then go (i + 1) else i in
  go min

let install_fd ?(cloexec = false) ?min p obj =
  let n = alloc_fd ?min p in
  Hashtbl.replace p.fds n { obj; cloexec };
  n

let obj_open o =
  (match o.k with
  | PipeR p -> set_readers p (p.readers + 1)
  | PipeW p -> set_writers p (p.writers + 1)
  | Sockpair { rx; tx; _ } -> set_readers rx (rx.readers + 1); set_writers tx (tx.writers + 1)
  | _ -> ());
  set_refs o (o.refs + 1)

let obj_close o =
  set_refs o (o.refs - 1);
  (match o.k with
  | Sock ({ flow = Some f; _ } as k) when o.refs <= 0 ->
      clear_flow k;
      Lwt.async (fun () -> Lwt.catch (fun () -> Lwt.bind k.wq f.close) (fun _ -> Lwt.return_unit))
  | PipeR p -> set_readers p (p.readers - 1)
  | PipeW p -> set_writers p (p.writers - 1); set_generation p (p.pgen + 1)
  | Sockpair { rx; tx; _ } -> set_readers rx (rx.readers - 1); set_writers tx (tx.writers - 1); set_generation tx (tx.pgen + 1)
  | _ -> ());
  notify ()

let close_fd p n =
  match Hashtbl.find_opt p.fds n with
  | None -> -ebadf
  | Some f ->
      Hashtbl.remove p.fds n;
      obj_close f.obj;
      0


let syscall p a = function
  | `seek -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Reg n; _ } as o; _ } ->
          let base = match a 2 with 0 -> 0 | 1 -> o.pos | 2 -> Vfs.size n | _ -> -1 in
          if base < 0 then ret (-einval) else (set_position o (base + a 1); ret o.pos)
      | Some { obj = { k = Dirh (_, snap); _ } as o; _ } -> set_position o (a 1); if a 1 = 0 then clear_directory o; ret o.pos
      | Some { obj = { k = (Null | Zero | Rand); _ }; _ } -> ret 0
      | Some _ -> ret (-espipe)
      | None -> ret (-ebadf))
  | `dup -> (
      match get_fd p (a 0) with Some f -> obj_open f.obj; ret (install_fd p f.obj) | None -> ret (-ebadf))
  | `dup3 -> (
      let o = a 0 and n = a 1 in
      if o = n then ret (-einval)
      else
        match get_fd p o with
        | None -> ret (-ebadf)
        | Some f ->
            ignore (close_fd p n);
            obj_open f.obj;
            Hashtbl.replace p.fds n { obj = f.obj; cloexec = a 2 land o_cloexec <> 0 };
            ret n)
  | `fcntl -> (
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f -> (
          match a 1 with
          | 0 | 1030 -> obj_open f.obj; ret (install_fd ~cloexec:(a 1 = 1030) ~min:(a 2) p f.obj)
          | 1 -> ret (if f.cloexec then 1 else 0)
          | 2 -> set_cloexec f (a 2 land 1 <> 0); ret 0
          | 3 -> ret f.obj.fl
          | 4 -> set_flags f.obj ((f.obj.fl land lnot (o_nonblock lor o_append)) lor (a 2 land (o_nonblock lor o_append))); ret 0
          | 5 | 36 (* F_GETLK / F_OFD_GETLK: nobody else holds a lock *) -> Guest.set_u16 (a 2) 2 (* F_UNLCK *); ret 0
          | 6 | 7 | 37 | 38 -> ret 0 (* locks always succeed: one kernel, one agent *)
          | 1031 | 1032 -> ret pipe_cap
          | _ -> ret (-einval)))
  | `close_range ->
      let lo = u32 (a 0) and hi = u32 (a 1) and cloexec = a 2 land 4 <> 0 in
      let fds = Hashtbl.fold (fun n _ acc -> if n >= lo && n <= hi then n :: acc else acc) p.fds [] in
      List.iter (fun n -> if cloexec then set_cloexec (Hashtbl.find p.fds n) true else ignore (close_fd p n)) fds;
      ret 0

let filter_entry f=if f.cloexec then(obj_close f.obj;None)else Some f
let copy_entry p number f=obj_open f.obj;Hashtbl.replace p.fds number{obj=f.obj;cloexec=f.cloexec}
let schedule(k:sock)(f:flow)=Lwt.async(fun()->Lwt.catch(fun()->Lwt.bind k.wq f.close)(fun _->Lwt.return_unit))

(* Ioctl handler frozen at eafb778; terminal/memory primitives instrumented. *)
let ioctl p a = (
      let req = u32 (a 1) and arg = a 2 in
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f when req = 0x5451 || req = 0x5450 ->
          set_cloexec f (req = 0x5451); ret 0 (* FIOCLEX / FIONCLEX, including ttys *)
      | Some { obj = { k = Tty t; _ } as o; _ } -> (
          match req with
          | 0x5401 (* TCGETS *) -> Guest.poke_sub arg t.termios 0 36; ret 0
          | 0x5402 | 0x5403 | 0x5404 (* TCSETS* *) ->
              let b = Guest.peek arg 36 in
              termios_copy t b;
              ret 0
          | 0x802c542a (* TCGETS2: termios + c_ispeed/c_ospeed *) ->
              Guest.poke_sub arg t.termios 0 36; Guest.set_u32 (arg + 36) 38400; Guest.set_u32 (arg + 40) 38400; ret 0
          | 0x402c542b | 0x402c542c | 0x402c542d (* TCSETS2, TCSETSW2, TCSETSF2 *) ->
              termios_copy t (Guest.peek arg 36); ret 0
          | 0x5413 (* TIOCGWINSZ *) ->
              Guest.set_u16 arg t.ws_rows; Guest.set_u16 (arg + 2) t.ws_cols;
              Guest.set_u16 (arg + 4) 0; Guest.set_u16 (arg + 6) 0; ret 0
          | 0x5414 (* TIOCSWINSZ *) -> Tty.resize t (Guest.get_u32 arg land 0xffff) (Guest.get_u32 arg lsr 16); ret 0
          | 0x540f (* TIOCGPGRP *) -> Guest.set_u32 arg t.pgrp; ret 0
          | 0x5410 (* TIOCSPGRP *) -> set_group t (Guest.get_u32 arg); ret 0
          | 0x5429 (* TIOCGSID *) -> Guest.set_u32 arg 1; ret 0
          | 0x541b (* FIONREAD *) -> Guest.set_u32 arg (Buffer.length t.input); ret 0
          | 0x540e | 0x5422 | 0x540b | 0x5409 (* TIOCSCTTY, TIOCNOTTY, TCFLSH, TCSBRK *) -> ret 0
          | 0x5421 (* FIONBIO *) -> set_flags o (if Guest.get_u32 arg <> 0 then o.fl lor o_nonblock else o.fl land lnot o_nonblock); ret 0
          | 0x5430 (* TIOCGPTN *) -> ret (-enotty)
          | _ -> ret (-einval))
      | Some { obj; _ } -> (
          match req with
          | 0x541b -> (
              match obj.k with
              | PipeR pp -> Guest.set_u32 arg (Buffer.length pp.pbuf); ret 0
              | Sock k -> Guest.set_u32 arg (Buffer.length k.rx); ret 0
              | Reg n -> Guest.set_u32 arg (max 0 (Vfs.size n - obj.pos)); ret 0
              | _ -> Guest.set_u32 arg 0; ret 0)
          | 0x5421 -> set_flags obj (if Guest.get_u32 arg <> 0 then obj.fl lor o_nonblock else obj.fl land lnot o_nonblock); ret 0
          | _ -> ret (-enotty)))
