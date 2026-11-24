(* Native stack access, conversion/error primitives and mapped callbacks. *)
open Lwt.Infix
module P=Boot_network
type('a,'t,'u,'f,'c,'i,'p,'e,'w,'r)operations={
 address:string->'a;address_text:'a->string;to_buffer:string->'c;to_text:'c->string;
 tcp:unit->'t;connect:'t->'a*int->('f,'e)result Lwt.t;
 read:'f->([`Data of 'c|`Eof],'e)result Lwt.t;write:'f->'c->(unit,'w)result Lwt.t;close:'f->unit Lwt.t;
 error:'e->string;write_error:'w->string;
 udp:unit->'u;send:'u->int->'a->int->'c->'r Lwt.t;
 listen:'u->int->('a->int->'c->unit Lwt.t)->unit;
 ip:unit->'i;prefixes:'i->'p list;prefix_address:'p->'a;
}
(* Retained flows and callbacks must not retain the stack accessors. *)
type ('f,'c,'e,'w)flow_operations={
 flow_read:'f->([`Data of 'c|`Eof],'e)result Lwt.t;
 flow_write:'f->'c->(unit,'w)result Lwt.t;flow_close:'f->unit Lwt.t;
 flow_error:'e->string;flow_write_error:'w->string;
 flow_to_text:'c->string;flow_to_buffer:string->'c}
let flow_operations ops={flow_read=ops.read;flow_write=ops.write;flow_close=ops.close;
 flow_error=ops.error;flow_write_error=ops.write_error;flow_to_text=ops.to_text;flow_to_buffer=ops.to_buffer}
type ('a,'c)receive_operations={receive_to_text:'c->string;receive_address_text:'a->string}
let rec mapped_read ops=function
 |P.Read_done output->(match output with P.Output_data text->`Data text|P.Output_eof->`Eof|P.Output_error text->`Error text)
 |P.Read_copy(buffer,next)->mapped_read ops(next(ops.flow_to_text buffer))
 |P.Read_format(error,next)->mapped_read ops(next(ops.flow_error error))
let rec mapped_write ops=function
 |P.Write_done None->Ok()|P.Write_done(Some error)->Error error
 |P.Write_format(error,next)->mapped_write ops(next(ops.flow_write_error error))
let rec write ops=function
 |P.Write_buffer(text,next)->write ops(next(ops.flow_to_buffer text))
 |P.Write_request(flow,buffer,next)->ops.flow_write flow buffer >|=fun result->mapped_write ops(next(match result with Ok()->P.Inl true|Error error->P.Inr error))
let close ops action=ops.flow_close(P.close_value action)
let wrap_flow ops flow : Net.flow={
 Net.read=(fun()->ops.flow_read flow >|=fun result->mapped_read ops(P.read_result(match result with Ok(`Data buffer)->P.Read_data buffer|Ok`Eof->P.Read_eof|Error error->P.Read_error error)));
 write=(fun text->write ops(P.write_start flow text));close=(fun()->close ops(P.close_start flow))}
let rec mapped_connection ops=function
 |P.Connection_done result->(match result with P.Inl flow->Ok flow|P.Inr error->Error error)
 |P.Connection_wrap(flow,next)->mapped_connection ops(next(wrap_flow ops flow))
 |P.Connection_format(error,next)->mapped_connection ops(next(ops.flow_error error))
let rec connect ops=function
 |P.Connect_address(text,next)->connect ops(next(ops.address text))
 |P.Connect_stack next->connect ops(next(ops.tcp()))
 |P.Connect_request(stack,address,port,next)->
  let flow_ops=flow_operations ops in
  ops.connect stack(address,port) >|=fun result->mapped_connection flow_ops(next(match result with Ok flow->P.Inl flow|Error error->P.Inr error))
let rec send ops=function
 |P.Udp_buffer(text,next)->send ops(next(ops.to_buffer text))
 |P.Udp_stack next->send ops(next(ops.udp()))
 |P.Udp_address(text,next)->send ops(next(ops.address text))
 |P.Udp_write(stack,source,address,port,buffer)->ops.send stack source address port buffer >|=P.ignore_udp_reply
let rec receive ops=function
 |P.Receive_copy(buffer,next)->receive ops(next(ops.receive_to_text buffer))
 |P.Receive_address(address,next)->receive ops(next(ops.receive_address_text address))
 |P.Receive_callback(callback,address,port,text)->callback address port text;Lwt.return_unit
let rec listen ops=function
 |P.Listen_stack next->listen ops(next(ops.udp()))
 |P.Listen_request(stack,port,callback)->
  let receive_ops={receive_to_text=ops.to_text;receive_address_text=ops.address_text}in
  ops.listen stack port(fun address source buffer->receive receive_ops(P.receive_start address source buffer callback))
let rec local ops=function
 |P.Local_stack next->local ops(next(ops.ip()))
 |P.Local_prefixes(stack,next)->local ops(next(ops.prefixes stack))
 |P.Local_address(prefix,next)->local ops(next(ops.prefix_address prefix))
 |P.Local_format(address,next)->local ops(next(ops.address_text address))
 |P.Local_done text->text
let make ops : Net.t={
 Net.connect=(fun ip port->connect ops(P.connect_start ip port));
 udp_send=(fun ~src_port ip port text->send ops(P.udp_start src_port ip port text));
 udp_listen=(fun port callback->listen ops(P.listen_start port callback));local_ip=(fun()->local ops P.local_start)}
