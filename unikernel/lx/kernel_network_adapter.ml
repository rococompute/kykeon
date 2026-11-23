(* Execute resource requests, preserving the original map boundary for connect
   completion and the bind/async boundaries of the detached read pump. *)
open Lwt.Infix
module N=Kernel_network
type ('p,'o,'k,'b,'f,'n) effects={
 arg:int->int;pid:'p->int;
 pipe:int->int->int->int->'b;
 pair:int->int->'b->'b->'o;
 socket:int->'f N.socket_view->'k;
 object_:int->'k->'o;
 install:'p->'o->bool->int;
 write16:int->int->unit;write32:int->int->unit;read32:int->int;
 fd:'p->int->'o option;view:'o->'k N.object_view;state:'k->'f N.socket_view;
 get:'k->N.socket_field->int;set:'k->N.socket_field->int->unit;
 peer:'k->string*int->unit;
 read_address:int->(string*int)option;
 write_address:int->int->int->string->int->unit;
 stack:unit->'n option;local_ip:'n->string;
 allowed:string->int->bool;
 denied:'p->string->int->unit;trace:unit->bool;log_connect:'p->string->int->unit;
 connect:'n->string->int->('f,string)result Lwt.t;
 async:(unit->unit Lwt.t)->unit;
 flow:'k->'f->unit;append:'k->string->unit;read:'f-> [ `Data of string|`Eof|`Error of string ] Lwt.t;
 notify:unit->unit;log_failed:'p->string->int->string->unit;
}
let rec pump e=function
 |N.Pump_done->Lwt.return_unit
 |N.Pump_read(flow,next)->e.read flow >>=fun reply->pump e(next(match reply with `Data data->N.Read_data data|`Eof->N.Read_eof|`Error message->N.Read_error message))
 |N.Pump_append(socket,data,next)->e.append socket data;pump e next
 |N.Pump_get(socket,field,next)->pump e(next(e.get socket field))
 |N.Pump_set(socket,field,value,next)->e.set socket field value;pump e next
 |N.Pump_notify next->e.notify();pump e next
 |N.Pump_again(socket,flow)->pump e(N.pump_step socket flow)
let rec complete e=function
 |N.Connection_done value->value
 |N.Connection_flow(socket,flow,next)->e.flow socket flow;complete e next
 |N.Connection_get(socket,field,next)->complete e(next(e.get socket field))
 |N.Connection_set(socket,field,value,next)->e.set socket field value;complete e next
 |N.Connection_notify next->e.notify();complete e next
 |N.Connection_pump(socket,flow,next)->e.async(fun()->pump e(N.pump_step socket flow));complete e next
 |N.Connection_failed(p,ip,port,message,next)->e.log_failed p ip port message;complete e next
let rec control e=function
 |N.Network_done result->result
 |N.Network_arg(i,next)->control e(next(e.arg i))
 |N.Network_pid(p,next)->control e(next(e.pid p))
 |N.Network_pipe(capacity,readers,writers,generation,next)->control e(next(e.pipe capacity readers writers generation))
 |N.Network_pair(flags,creator,rx,tx,next)->control e(next(e.pair flags creator rx tx))
 |N.Network_socket(capacity,initial,next)->control e(next(e.socket capacity initial))
 |N.Network_object(flags,socket,next)->control e(next(e.object_ flags socket))
 |N.Network_install(p,o,cloexec,next)->control e(next(e.install p o cloexec))
 |N.Network_write16(address,value,next)->e.write16 address value;control e next
 |N.Network_write32(address,value,next)->e.write32 address value;control e next
 |N.Network_read32(address,next)->control e(next(e.read32 address))
 |N.Network_fd(p,number,next)->control e(next(e.fd p number))
 |N.Network_view(o,next)->control e(next(e.view o))
 |N.Network_state(socket,next)->control e(next(e.state socket))
 |N.Network_get(socket,field,next)->control e(next(e.get socket field))
 |N.Network_set(socket,field,value,next)->e.set socket field value;control e next
 |N.Network_peer(socket,peer,next)->e.peer socket peer;control e next
 |N.Network_read_address(address,next)->control e(next(e.read_address address))
 |N.Network_write_address(domain,address,size,ip,port,next)->e.write_address domain address size ip port;control e next
 |N.Network_stack next->control e(next(e.stack()))
 |N.Network_local_ip(network,next)->control e(next(e.local_ip network))
 |N.Network_allowed(ip,port,next)->control e(next(e.allowed ip port))
 |N.Network_denied(p,ip,port,next)->e.denied p ip port;control e next
 |N.Network_trace next->control e(next(e.trace()))
 |N.Network_log_connect(p,ip,port,next)->e.log_connect p ip port;control e next
 |N.Network_connect(network,ip,port,handler,next)->
  let promise=e.connect network ip port >|=fun reply->complete e(handler(match reply with Ok flow->N.Connect_ok flow|Error message->N.Connect_error message))in
  control e(next promise)
 |N.Network_detach(promise,next)->e.async(fun()->promise >|=ignore);control e next
let perform e action=match control e action with N.Network_return value->Lwt.return value|N.Network_wait promise->promise
