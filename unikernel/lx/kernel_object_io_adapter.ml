(* Only native execution, callback scopes and opaque effect-record factories.
   Source selects objects and sequences every observation before checked I/O. *)
module P=Kernel_object_io
let canonical_source=function
 |P.Io_file->Kernel_io.Io_file|P.Io_directory->Kernel_io.Io_directory
 |P.Io_null->Kernel_io.Io_null|P.Io_zero->Kernel_io.Io_zero|P.Io_random->Kernel_io.Io_random
 |P.Io_tty ready->Kernel_io.Io_tty ready|P.Io_pipe_read(a,b)->Kernel_io.Io_pipe_read(a,b)
 |P.Io_pipe_write(a,b,c)->Kernel_io.Io_pipe_write(a,b,c)|P.Io_event(a,b,c)->Kernel_io.Io_event(a,b,c)
 |P.Io_timer(a,b,c)->Kernel_io.Io_timer(a,b,c)|P.Io_datagram ready->Kernel_io.Io_datagram ready
 |P.Io_stream(a,b,c,d,e)->Kernel_io.Io_stream(a,b,c,d,e)|P.Io_bad->Kernel_io.Io_bad
let read_plan length source=Kernel_io.read_object length(canonical_source source)
let write_plan length source=Kernel_io.write_object length(canonical_source source)
let ready_source source=Kernel_io.wait_ready(canonical_source source)
let buffer native ~write object_=match P.buffer native write object_ with Some buffer->buffer|None->assert false
let ready native ~write object_=P.ready native write object_
let wait_result=function
 |`Ok()->P.wait_result P.Wait_ok|`Timeout->P.wait_result P.Wait_timeout
 |`Dead->P.wait_result P.Wait_dead|`Intr->P.wait_result P.Wait_interrupted
type('o,'t,'p,'k,'s,'b,'f,'n,'th,'io,'transport)effects={
 native:('o,'t,'p,'k,'s,'b,'f,'n,Kernel_io.io_action,int Kernel_transport.transport_action)P.intrinsics;
 io:'th->'o->write:bool->send:(string->int Lwt.t)->retry:(unit->int Lwt.t)->'io;
 perform:'io->Kernel_io.io_action->int Lwt.t;
 transport:'s->'n option->'transport;
 perform_transport:'transport->int Kernel_transport.transport_action->int;
}
let rec read effects thread object_ address count=
 let program=P.read_program effects.native object_ address count in
 let io=effects.io thread object_ ~write:false ~send:(fun _->assert false)
  ~retry:(fun()->read effects thread object_ address count)in
 effects.perform io program
and write effects thread object_ data=
 let program=P.write_program effects.native object_ data in
 let io=effects.io thread object_ ~write:true
  ~send:(fun data->send_object effects thread object_ data)
  ~retry:(fun()->write effects thread object_ data)in
 effects.perform io program
and send_object effects thread object_ data=
 (* Existing I/O selects Io_send only for sockets; re-read the actual live
    kind at invocation, as the old native send closure did. *)
 match P.socket_of effects.native object_ with Some socket->send effects thread socket object_ data None|None->assert false
and send effects _ socket _ data destination=
 let network,program=P.send_program effects.native socket data destination in
 Lwt.return(effects.perform_transport(effects.transport socket network)program)
