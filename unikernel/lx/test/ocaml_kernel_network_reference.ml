(* Socket control handlers frozen from 0de9fbb. Resource allocation, fields,
   guest memory and fake Net/Lwt are instrumented without changing policy. *)
module P=Kernel_process
module Process=P
module Real_lwt=Lwt
module Real_buffer=Buffer
module Real_queue=Queue
module N=Kernel_network
exception Fault
exception Foreign of int
let scope=Real_lwt.new_key()
let events:(string*int list*string list*int option)list ref=ref[]
let failure=ref None
let error=ref Fault
let index=ref 0
let hook=ref(fun _->())
let emit name values strings=events:=(name,values,strings,Real_lwt.get scope)::!events;
 let at= !index in incr index;if Some at= !failure then raise !error;(!hook)name
let jobs:unit Real_lwt.t list ref=ref[]
let pending:(unit->unit)list ref=ref[]
module Lwt=struct
 include Real_lwt
 let async fn=emit "async"[][];Real_lwt.async(fun()->let promise=fn()in jobs:=promise::!jobs;promise)
end
open Lwt.Infix
let (let*)=Lwt.bind
module Buffer=struct
 type t={bid:int;raw:Real_buffer.t}
 let next=ref 0
 let allocated:t list ref=ref[]
 let create capacity=incr next;emit "buffer.create"[!next;capacity][];let buffer={bid= !next;raw=Real_buffer.create capacity}in allocated:=buffer::!allocated;buffer
 let add_string b text=emit "buffer.append"[b.bid][text];Real_buffer.add_string b.raw text
 let add_char b char=emit "buffer.char"[b.bid;Char.code char][];Real_buffer.add_char b.raw char
 let length b=Real_buffer.length b.raw
 let contents b=emit "buffer.contents"[b.bid][];Real_buffer.contents b.raw
end
module Queue=struct
 type 'a t={qid:int;raw:'a Real_queue.t}
 let next=ref 0
 let create()=incr next;emit "queue.create"[!next][];{qid= !next;raw=Real_queue.create()}
 let is_empty q=emit "queue.empty"[q.qid][];Real_queue.is_empty q.raw
 let peek q=emit "queue.peek"[q.qid][];Real_queue.peek q.raw
 let peek_opt q=emit "queue.peek_opt"[q.qid][];Real_queue.peek_opt q.raw
 let take q=emit "queue.take"[q.qid][];Real_queue.take q.raw
end
module Net=struct
 type flow={id:int;read:unit->[ `Data of string|`Eof|`Error of string ] Lwt.t;write:string->(unit,string)result Lwt.t;close:unit->unit Lwt.t}
 type t={id:int;connect:string->int->(flow,string)result Lwt.t;local_ip:unit->string}
 let stack:t option ref=ref None
 let allowed=ref(fun _ _->true)
end
type pipe={pbuf:Buffer.t;mutable readers:int;mutable writers:int;mutable pgen:int}
type sock={domain:int;stype:int;mutable flow:Net.flow option;mutable connecting:bool;rx:Buffer.t;mutable eof:bool;mutable serr:int;
 mutable lport:int;mutable peer:(string*int)option;udpq:(string*int*string)Queue.t;mutable wq:unit Lwt.t;mutable sgen:int}
type obj={oid:int;mutable k:kind;mutable fl:int;mutable pos:int;mutable refs:int;mutable opath:string}
and kind=Sock of sock|Sockpair of{rx:pipe;tx:pipe;creator_pid:int}|Other
type fd={obj:obj;mutable cloexec:bool}
type proc={mutable process_state:((int,fd)Hashtbl.t,unit,int,int,int,unit)P.process_state}
module Guest=struct
 type ctx={id:int;registers:int array}
 let memory:(int,string)Hashtbl.t=Hashtbl.create 16
 let words:(int,int)Hashtbl.t=Hashtbl.create 16
 let bytes:(int,string)Hashtbl.t=Hashtbl.create 16
 let get ctx i=emit "register"[ctx.id;i][];ctx.registers.(i)
 let set_u16 address value=emit "write16"[address;value][];Hashtbl.replace memory address("16:"^string_of_int value)
 let set_u32 address value=emit "write32"[address;value][];Hashtbl.replace memory address("32:"^string_of_int value)
 let get_u32 address=emit "read32"[address][];Option.value ~default:0(Hashtbl.find_opt words address)
 let get_u64 address=emit "read64"[address][];Option.value ~default:0(Hashtbl.find_opt words address)
 let set_u64 address value=emit "write64"[address;value][];Hashtbl.replace memory address("64:"^string_of_int value);Hashtbl.replace words address value
 let poke address text=emit "poke"[address][text];Hashtbl.replace memory address text
 let peek address size=emit "peek"[address;size][];
  if size<0||size>65536 then raise Fault;
  let text=Option.value ~default:""(Hashtbl.find_opt bytes address)in
  if String.length text>=size then String.sub text 0 size else text^String.make(size-String.length text)'\000'
end
type thread={proc:proc;ctx:Guest.ctx}
let reg th i=Guest.get th.ctx i
let next_object=ref 100
let sockets:(sock*int)list ref=ref[]
let socket_id k=match List.find_opt(fun(s,_)->s==k)!sockets with Some(_,id)->id|None->let id=List.length !sockets+1 in sockets:=(k,id)::!sockets;id
let tag=function Other->"other",[]|Sock k->"socket",[socket_id k]|Sockpair{rx;tx;creator_pid}->"pair",[rx.pbuf.bid;tx.pbuf.bid;creator_pid]
let mkobj ?(fl=2)?(path="")k=let name,values=tag k in emit "object.new"(fl::values)[name;path];
 let oid= !next_object in incr next_object;{oid;k;fl;pos=0;refs=1;opath=path}
let get_fd p fd=emit "descriptor"[p.process_state.P.proc_pid;fd][];Hashtbl.find_opt p.process_state.P.proc_fds fd
let install_fd ?(cloexec=false)p object_=emit "install"[p.process_state.P.proc_pid;object_.oid;Bool.to_int cloexec][];
 let rec scan n=if Hashtbl.mem p.process_state.P.proc_fds n then scan(n+1)else n in
 let fd=scan 0 in Hashtbl.replace p.process_state.P.proc_fds fd{obj=object_;cloexec};fd
let field_name=function N.Socket_type->"type"|N.Socket_domain->"domain"|N.Socket_connecting->"connecting"|N.Socket_eof->"eof"|N.Socket_error->"error"|N.Socket_port->"port"|N.Socket_generation->"generation"
let get_word k=function N.Socket_type->k.stype|N.Socket_domain->k.domain|N.Socket_connecting->Bool.to_int k.connecting|N.Socket_eof->Bool.to_int k.eof|N.Socket_error->k.serr|N.Socket_port->k.lport|N.Socket_generation->k.sgen
let set_word k field value=emit("socket."^field_name field)[socket_id k;value][];match field with
 |N.Socket_connecting->k.connecting<-value<>0|N.Socket_eof->k.eof<-value<>0|N.Socket_error->k.serr<-value|N.Socket_port->k.lport<-value|N.Socket_generation->k.sgen<-value|_->assert false
let set_peer k(ip,port)=emit "socket.peer"[socket_id k;port][ip];k.peer<-Some(ip,port)
let set_flow k (flow:Net.flow)=emit "socket.flow"[socket_id k;flow.Net.id][];k.flow<-Some flow
let notify()=emit "notify"[][]
let trace=ref false
module Log=struct let enabled=ref true let info fn=if !enabled then fn(fun fmt->Printf.ksprintf(fun text->emit "log"[][text])fmt)end
let addresses:(int,(string*int)option)Hashtbl.t=Hashtbl.create 8
let read_sockaddr address=emit "address.read"[address][];Option.value ~default:None(Hashtbl.find_opt addresses address)
let write_sockaddr domain address size ip port=emit "address.write"[domain;address;size;port][ip];
 Hashtbl.replace Guest.memory address(ip^":"^string_of_int port);Hashtbl.replace Guest.memory size("size:"^string_of_int domain)
let ret=Lwt.return
let o_rdwr=2 and o_cloexec=0o2000000 and o_nonblock=0o4000
let eafnosupport=97 and ebadf=9 and eacces=13 and enotsock=88 and econnrefused=111
module Dispatch=Kernel_syscall

(* Original branches; field stores are redirected to the above primitives. *)
let control_syscall th kind=let p=th.proc in let a i=reg th i in match kind with
  | Dispatch.Sys_socketpair ->
      let x = { pbuf = Buffer.create 4096; readers = 1; writers = 1; pgen = 0 } and y = { pbuf = Buffer.create 4096; readers = 1; writers = 1; pgen = 0 } in
      let ce = a 1 land o_cloexec <> 0 and nb = a 1 land o_nonblock in
      let s0 = install_fd ~cloexec:ce p (mkobj ~fl:(o_rdwr lor nb) (Sockpair { rx = x; tx = y; creator_pid = (p).process_state.Process.proc_pid })) in
      let s1 = install_fd ~cloexec:ce p (mkobj ~fl:(o_rdwr lor nb) (Sockpair { rx = y; tx = x; creator_pid = (p).process_state.Process.proc_pid })) in
      Guest.set_u32 (a 3) s0; Guest.set_u32 (a 3 + 4) s1;
      ret 0
  | Dispatch.Sys_socket -> (
      let domain = a 0 and ty = a 1 land 0xf in
      if (domain <> 2 && domain <> 10) || (ty <> 1 && ty <> 2) then ret (-eafnosupport)
      else
        let k = { domain; stype = ty; flow = None; connecting = false; rx = Buffer.create 4096; eof = false; serr = 0;
                  lport = 0; peer = None; udpq = Queue.create (); wq = Lwt.return_unit; sgen = 0 } in
        ret (install_fd ~cloexec:(a 1 land o_cloexec <> 0) p (mkobj ~fl:(o_rdwr lor (a 1 land o_nonblock)) (Sock k))))
  | Dispatch.Sys_connect -> (
      match (get_fd p (a 0), read_sockaddr (a 1)) with
      | None, _ -> ret (-ebadf)
      | Some { obj = { k = Sock k; fl; _ }; _ }, Some (ip, port) -> (
          if k.stype = 2 then (set_peer k (ip, port); ret 0)
          else if k.flow <> None then ret (-106 (* EISCONN *))
          else if k.connecting then ret (-114 (* EALREADY *))
          else
            match !Net.stack with
            | None -> ret (-101 (* ENETUNREACH *))
            | Some _ when not (!Net.allowed ip port) ->
                Log.info (fun m -> m "[%d] connect to %s:%d denied by egress policy" (p).process_state.Process.proc_pid ip port);
                ret (-eacces)
            | Some net ->
                set_word k N.Socket_connecting 1;
                set_peer k (ip, port);
                if !trace then Log.info (fun m -> m "[%d] connect %s:%d" (p).process_state.Process.proc_pid ip port);
                let conn =
                  net.connect ip port >|= function
                  | Ok f ->
                      set_flow k f;
                      set_word k N.Socket_connecting 0;
                      set_word k N.Socket_generation (k.sgen + 1);
                      notify ();
                      Lwt.async (fun () ->
                          let rec rd () =
                            f.read () >>= function
                            | `Data d -> Buffer.add_string k.rx d; set_word k N.Socket_generation (k.sgen + 1); notify (); rd ()
                            | `Eof -> set_word k N.Socket_eof 1; set_word k N.Socket_generation (k.sgen + 1); notify (); Lwt.return_unit
                            | `Error _ -> set_word k N.Socket_error 104; set_word k N.Socket_eof 1; set_word k N.Socket_generation (k.sgen + 1); notify (); Lwt.return_unit
                          in
                          rd ());
                      0
                  | Error e ->
                      Log.info (fun m -> m "[%d] connect %s:%d failed: %s" (p).process_state.Process.proc_pid ip port e);
                      set_word k N.Socket_connecting 0;
                      set_word k N.Socket_error econnrefused;
                      notify ();
                      -econnrefused
                in
                if fl land o_nonblock <> 0 then (Lwt.async (fun () -> conn >|= ignore); ret (-115 (* EINPROGRESS *)))
                else conn)
      | Some { obj = { k = Sock _; _ }; _ }, None -> ret (-eafnosupport)
      | Some _, _ -> ret (-enotsock))
  | Dispatch.Sys_bind -> (
      match (get_fd p (a 0), read_sockaddr (a 1)) with
      | Some { obj = { k = Sock k; _ }; _ }, Some (_, port) -> if port <> 0 then set_word k N.Socket_port port; ret 0
      | Some { obj = { k = Sock _; _ }; _ }, None -> ret 0
      | Some _, _ -> ret (-enotsock)
      | None, _ -> ret (-ebadf))
  | Dispatch.Sys_sockname local_name -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Sockpair _; _ }; _ } ->
          (* An unnamed AF_UNIX socketpair has a family-only sockaddr.
             CPython queries it when wrapping each returned descriptor. *)
          if Guest.get_u32 (a 2) >= 2 then Guest.set_u16 (a 1) 1;
          Guest.set_u32 (a 2) 2;
          ret 0
      | Some { obj = { k = Sock k; _ }; _ } ->
          let ip, port =
            if local_name then ((match !Net.stack with Some n -> n.local_ip () | None -> "0.0.0.0"), if k.lport = 0 then 40000 + (a 0) else k.lport)
            else Option.value k.peer ~default:("0.0.0.0", 0)
          in
          if (not local_name) && k.peer = None then ret (-107) else (write_sockaddr k.domain (a 1) (a 2) ip port; ret 0)
      | Some _ -> ret (-enotsock)
      | None -> ret (-ebadf))
 |_->failwith"not a control-plane socket syscall"

let io_delay=ref false
let io_error:exn option ref=ref None
let io_result=ref 5
let defer_io promise=if not !io_delay then promise else let gate,resolver=Real_lwt.wait()in
 pending:= !pending@[fun()->Real_lwt.on_any promise(fun value->Real_lwt.wakeup_later resolver value)(fun error->Real_lwt.wakeup_later_exn resolver error)];gate
let io_reply()=defer_io(match !io_error with None->Lwt.return !io_result|Some error->Lwt.fail error)
let obj_read _ o address size=emit "object.read"[o.oid;address;size][];
 (match o.k with Sock k when k.stype=2 && not(Real_queue.is_empty k.udpq.raw)->
  let _,_,data=Queue.take k.udpq in Guest.poke address(String.sub data 0(max 0(min size(String.length data))))|_->());io_reply()
let obj_write _ o data=emit "object.write"[o.oid][data];io_reply()
let sock_send _ k o data destination=emit "socket.send"[socket_id k;o.oid][data;(match destination with None->"none"|Some(ip,port)->ip^":"^string_of_int port)];io_reply()

(* Slice is a primitive boundary. Shadowing the library keeps the frozen
   handler expression unchanged while making DNS substring effects/faults
   visible; guest-memory and I/O stand-ins above retain their own boundaries. *)
module String=struct
 include String
 let sub text offset size=emit "slice"[offset;size][text];String.sub text offset size
end

(* Original data-plane branches, unchanged. *)
let syscall th kind=let p=th.proc in let a i=reg th i in match kind with
  | Dispatch.Sys_sendto -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Sock k; _ } as o; _ } ->
          let data = Guest.peek (a 1) (a 2) in
          (* a DNS query: name it in the trace, so a lookup that fails is visible *)
          if !trace && k.stype = 2 && String.length data > 12 then begin
            let b = Buffer.create 64 in
            let rec labels i = if i < String.length data then let l = Char.code data.[i] in if l > 0 && i + 1 + l <= String.length data then (if Buffer.length b > 0 then Buffer.add_char b '.'; Buffer.add_string b (String.sub data (i + 1) l); labels (i + 1 + l)) in
            labels 12;
            Log.info (fun m -> m "udp send: dns query %s" (Buffer.contents b))
          end;
          sock_send th k o data (if a 4 <> 0 then read_sockaddr (a 4) else None)
      | Some f -> obj_write th f.obj (Guest.peek (a 1) (a 2))
      | None -> ret (-ebadf))
  | Dispatch.Sys_recvfrom -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Sock ({ stype = 2; _ } as k); _ } as o; _ } when not (Queue.is_empty k.udpq) ->
          let ip, port, _ = Queue.peek k.udpq in
          let* r = obj_read th o (a 1) (a 2) in
          if a 4 <> 0 then write_sockaddr k.domain (a 4) (a 5) ip port;
          ret r
      | Some f ->
          let* r = obj_read th f.obj (a 1) (a 2) in
          (match f.obj.k with Sock { stype = 2; peer = Some (ip, port); domain; _ } when a 4 <> 0 -> write_sockaddr domain (a 4) (a 5) ip port | _ -> ());
          ret r
      | None -> ret (-ebadf))
  | Dispatch.Sys_message_io send_mode -> (
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f ->
          let msg = a 1 in
          let name = Guest.get_u64 msg and iov = Guest.get_u64 (msg + 16) and iovlen = Guest.get_u64 (msg + 24) in
          let iovs = List.init iovlen (fun i -> (Guest.get_u64 (iov + (16 * i)), Guest.get_u64 (iov + (16 * i) + 8))) in
          if send_mode then begin
            let data = String.concat "" (List.map (fun (b, l) -> Guest.peek b l) iovs) in
            match f.obj.k with
            | Sock k -> sock_send th k f.obj data (if name <> 0 then read_sockaddr name else None)
            | _ -> obj_write th f.obj data
          end
          else begin
            Guest.set_u64 (msg + 40) 0; (* no control data *)
            Guest.set_u32 (msg + 48) 0;
            let src = match f.obj.k with Sock ({ stype = 2; _ } as k) -> (match Queue.peek_opt k.udpq with Some (ip, port, _) -> Some (k.domain, ip, port) | None -> None) | _ -> None in
            match iovs with
            | (b, l) :: _ ->
                let* r = obj_read th f.obj b l in
                (match src with Some (d, ip, port) when name <> 0 -> write_sockaddr d name (msg + 8) ip port | _ -> if name <> 0 then Guest.set_u32 (msg + 8) 0);
                ret r
            | [] -> ret 0
          end)
 |_->control_syscall th kind
