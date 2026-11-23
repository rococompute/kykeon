(* Execute resource requests, preserving the original map boundary for connect
   completion and the bind/async boundaries of the detached read pump. *)
open Lwt.Infix
module N=Kernel_network
type ('p,'o,'k,'b,'f,'n,'s) effects={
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
 peek:int->int->string;read64:int->int;write64:int->int->unit;
 queue_empty:'k->bool;queue_peek:'k->(string*int)*string;queue_peek_opt:'k->((string*int)*string)option;
 builder:int->'s;builder_length:'s->int;builder_append:'s->string->unit;builder_char:'s->int->unit;log_dns:'s->unit;
 read_object:'o->int->int->int Lwt.t;write_object:'o->string->int Lwt.t;send:'k->'o->string->(string*int)option->int Lwt.t;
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
 |N.Network_peek(address,size,next)->control e(next(e.peek address size))
 |N.Network_read64(address,next)->control e(next(e.read64 address))
 |N.Network_write64(address,value,next)->e.write64 address value;control e next
 |N.Network_queue_empty(socket,next)->control e(next(e.queue_empty socket))
 |N.Network_queue_peek(socket,next)->control e(next(e.queue_peek socket))
 |N.Network_queue_peek_opt(socket,next)->control e(next(e.queue_peek_opt socket))
 |N.Network_builder(capacity,next)->control e(next(e.builder capacity))
 |N.Network_builder_length(builder,next)->control e(next(e.builder_length builder))
 |N.Network_builder_append(builder,data,next)->e.builder_append builder data;control e next
 |N.Network_builder_char(builder,byte,next)->e.builder_char builder byte;control e next
 |N.Network_log_dns(builder,next)->e.log_dns builder;control e next
 |N.Network_dns(native,data,builder,offset,next)->control e(N.dns_step native data builder offset next)
 |N.Network_dns_append(native,data,builder,offset,size,next_offset,next)->control e(N.dns_append_step native data builder offset size next_offset next)
 |N.Network_iovs(pointer,index,count,pairs,next)->control e(N.iov_step pointer index count pairs next)
 |N.Network_gather(pairs,parts,next)->control e(N.gather_step pairs parts next)
 |N.Network_invalid_argument message->invalid_arg message
let rec perform e action=match control e action with
 |N.Network_return value->Lwt.return value
 |N.Network_wait promise->promise
 |N.Network_read(object_,address,size,next)->e.read_object object_ address size >>=fun result->perform e(next result)
 |N.Network_write(object_,data)->e.write_object object_ data
 |N.Network_send(socket,object_,data,destination)->e.send socket object_ data destination
