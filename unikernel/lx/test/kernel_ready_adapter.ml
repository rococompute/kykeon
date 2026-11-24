(* Individual native reads and the original Hashtbl.fold callback scope. *)
module P=Kernel_ready
type('o,'t,'p,'h,'s,'e)operations={kind:'o->('t,'p,'h,'s)P.kind;readable:'t->bool;terminal_generation:'t->int;
 pipe_size:'p->int;pipe_readers:'p->int;pipe_writers:'p->int;pipe_generation:'p->int;clock:unit->int;
 socket_type:'s->int;socket_queue:'s->bool;socket_flow:'s->bool;socket_error:'s->int;socket_eof:'s->bool;socket_size:'s->int;socket_generation:'s->int;
 entry_mask:'e->int;entry_last:'e->int;entry_lastgen:'e->int;entry_object:'e->'o;
 fold:'h->('e->bool->bool)->bool->bool}
let rec perform:type o t p h s e a.(o,t,p,h,s,e)operations->(o,t,p,h,s,e,a)P.action->a=fun ops->function
|P.Done value->value
|P.Kind(object_,next)->perform ops(next(ops.kind object_))
|P.Word(get,next)->perform ops(next(get()))
|P.Readable(terminal,next)->perform ops(next(ops.readable terminal))
|P.Terminal_generation(terminal,next)->perform ops(next(ops.terminal_generation terminal))
|P.Pipe_size(pipe,next)->perform ops(next(ops.pipe_size pipe))
|P.Pipe_readers(pipe,next)->perform ops(next(ops.pipe_readers pipe))
|P.Pipe_writers(pipe,next)->perform ops(next(ops.pipe_writers pipe))
|P.Pipe_generation(pipe,next)->perform ops(next(ops.pipe_generation pipe))
|P.Clock next->perform ops(next(ops.clock()))
|P.Socket_type(socket,next)->perform ops(next(ops.socket_type socket))
|P.Socket_queue(socket,next)->perform ops(next(ops.socket_queue socket))
|P.Socket_flow(socket,next)->perform ops(next(ops.socket_flow socket))
|P.Socket_error(socket,next)->perform ops(next(ops.socket_error socket))
|P.Socket_eof(socket,next)->perform ops(next(ops.socket_eof socket))
|P.Socket_size(socket,next)->perform ops(next(ops.socket_size socket))
|P.Socket_generation(socket,next)->perform ops(next(ops.socket_generation socket))
|P.Entry_mask(entry,next)->perform ops(next(ops.entry_mask entry))
|P.Entry_last(entry,next)->perform ops(next(ops.entry_last entry))
|P.Entry_lastgen(entry,next)->perform ops(next(ops.entry_lastgen entry))
|P.Entry_object(entry,next)->perform ops(next(ops.entry_object entry))
|P.Fold(table,initial,body,next)->perform ops(next(ops.fold table(fun entry before->perform ops(body entry before))initial))
|P.Poll(object_,next)->perform ops(P.poll_start object_ next)
|P.Ready(object_,mask,next)->perform ops(P.ready_start object_ mask next)
|P.Generation(object_,next)->perform ops(P.generation_start object_ next)
|P.Report(entry,next)->perform ops(P.report_start entry next)
let poll_obj ops object_=let(readable,writable),hangup=perform ops(P.poll_start object_ (fun value->P.Done value))in readable,writable,hangup
let ready_mask ops object_ mask=perform ops(P.ready_start object_ mask (fun value->P.Done value))
let gen_of ops object_=perform ops(P.generation_start object_ (fun value->P.Done value))
let epi_events ops entry=perform ops(P.report_start entry (fun value->P.Done value))
