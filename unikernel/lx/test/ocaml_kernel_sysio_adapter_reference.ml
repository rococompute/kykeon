(* Individual storage/guest/VFS effects. Syscall selection and iteration,
   including vector continuation and shared-write plans, are checked Source. *)
open Lwt.Infix
module P=Kernel_sysio
type mirror_effects={mirror_length:string->int;mirror_ranges:int->((int*int)*int)list;
 mirror_sub:string->int->int->string;mirror_poke:int->string->unit}
let rec mirror effects=function
 |P.Mirror_done->()
 |P.Mirror_length(text,next)->mirror effects(next(effects.mirror_length text))
 |P.Mirror_ranges(inode,next)->mirror effects(next(effects.mirror_ranges inode))
 |P.Mirror_sub(text,offset,size,next)->mirror effects(next(effects.mirror_sub text offset size))
 |P.Mirror_poke(address,text,next)->effects.mirror_poke address text;mirror effects(next())
type 'p log_effects={log_length:string->int;log_sub:string->int->int->string;log_pid:'p->int}
let rec render effects=function
 |P.Log_done(pid,text)->pid,text
 |P.Log_length(text,next)->render effects(next(effects.log_length text))
 |P.Log_sub(text,length,next)->render effects(next(effects.log_sub text 0 length))
 |P.Log_pid(process,next)->render effects(next(effects.log_pid process))
type('p,'f,'o,'n,'s,'c,'h,'q,'v,'b,'x)effects={
 arg:int->int;descriptor:'p->int->'f option;object_:'f->'o;view:'o->('n,'s)P.object_view;
 position:'o->int;set_position:'o->int->unit;
 peek:int->int->string;trace:unit->bool;pid:'p->int;length:string->int;substring:string->int->int->string;
 log:(unit->int*string)->unit;
 read:'o->int->int->int Lwt.t;write:'o->string->int Lwt.t;
 pread:'n->int->int->int->int Lwt.t;bytes:string->'x;pwrite:'n->int->'x->int->int Lwt.t;
 inode:'n->int;dtype:'n->int;shared:int->bool;mirror:mirror_effects;
 snapshot_get:'s->'c option;snapshot_set:'s->'c->unit;
 entries:'n->'h;fold:(string->'n->(string*'n)list->(string*'n)list)->'h->(string*'n)list->(string*'n)list;
 sort:(string*'n)list->(string*'n)list;array_new:(string*'n)list->'c;array_length:'c->int;array_get:'c->int->string*'n;
 slot_new:unit->'v;slot_get:'v->'b option;slot_set:'v->'b->unit;
 buffer_new:int->'b;buffer_add:'b->string->unit;buffer_contents:'b->string;
 read64:int->int;zero:int->int->unit;store64:int->int->unit;store16:int->int->unit;store32:int->int->unit;
 char:int->int->unit;poke:int->string->unit;
 pipe_buffer:int->'b;pipe_new:'b->int->int->int->'q;pipe_object:'q->bool->int->'o;install:bool->'p->'o->int;
}
let rec perform effects=function
 |P.Done value->Lwt.return value|P.Impossible->assert false
 |P.Arg(index,next)->perform effects(next(effects.arg index))
 |P.Descriptor(process,number,next)->perform effects(next(effects.descriptor process number))
 |P.Object(fd,next)->perform effects(next(effects.object_ fd))
 |P.View(object_,next)->perform effects(next(effects.view object_))
 |P.Position(object_,next)->perform effects(next(effects.position object_))
 |P.Set_position(object_,value,next)->effects.set_position object_ value;perform effects(next())
 |P.Peek(address,length,next)->perform effects(next(effects.peek address length))
 |P.Trace next->perform effects(next(effects.trace()))
 |P.Log(thunk,next)->
  (* Retained log callbacks must only retain the original process/data and
     the three rendering functions, not this record's thread/guest closures. *)
  let log_effects={log_length=effects.length;log_sub=effects.substring;log_pid=effects.pid}in
  effects.log(fun()->render log_effects(thunk()));perform effects(next())
 |P.Read(object_,address,length)->effects.read object_ address length
 |P.Write(object_,text)->effects.write object_ text
 |P.Read_bind(object_,address,length,next)->effects.read object_ address length >>=fun value->perform effects(next value)
 |P.Write_bind(object_,text,next)->effects.write object_ text >>=fun value->perform effects(next value)
 |P.Pread(node,offset,address,length)->effects.pread node offset address length
 |P.Bytes(text,next)->perform effects(next(effects.bytes text))
 |P.Pwrite(node,offset,bytes,count)->effects.pwrite node offset bytes count
 |P.Inode(node,next)->perform effects(next(effects.inode node))
 |P.Dtype(node,next)->perform effects(next(effects.dtype node))
 |P.Shared(inode,next)->perform effects(next(effects.shared inode))
 |P.Mirror(inode,position,text,next)->mirror effects.mirror(P.mirror_start inode position text);perform effects(next())
 |P.Snapshot_get(snapshot,next)->perform effects(next(effects.snapshot_get snapshot))
 |P.Snapshot_set(snapshot,entries,next)->effects.snapshot_set snapshot entries;perform effects(next())
 |P.Entries(node,next)->perform effects(next(effects.entries node))
 |P.Fold(table,next)->perform effects(next(effects.fold P.directory_pair table []))
 |P.Sort(entries,next)->perform effects(next(effects.sort entries))
 |P.Array_new(entries,next)->perform effects(next(effects.array_new entries))
 |P.Array_length(entries,next)->perform effects(next(effects.array_length entries))
 |P.Array_get(entries,position,next)->perform effects(next(effects.array_get entries position))
 |P.Slot_new next->perform effects(next(effects.slot_new()))
 |P.Slot_get(slot,next)->perform effects(next(effects.slot_get slot))
 |P.Slot_set(slot,buffer,next)->effects.slot_set slot buffer;perform effects(next())
 |P.Buffer_new(capacity,next)->perform effects(next(effects.buffer_new capacity))
 |P.Buffer_add(buffer,text,next)->effects.buffer_add buffer text;perform effects(next())
 |P.Buffer_contents(buffer,next)->perform effects(next(effects.buffer_contents buffer))
 |P.Read64(address,next)->perform effects(next(effects.read64 address))
 |P.Zero(address,length,next)->effects.zero address length;perform effects(next())
 |P.Store64(address,value,next)->effects.store64 address value;perform effects(next())
 |P.Store16(address,value,next)->effects.store16 address value;perform effects(next())
 |P.Store32(address,value,next)->effects.store32 address value;perform effects(next())
 |P.Char(address,value,next)->effects.char address value;perform effects(next())
 |P.Poke(address,text,next)->effects.poke address text;perform effects(next())
 |P.Vector(context,current)->perform effects(P.vector_step_action String.length context current)
 |P.Pipe_buffer(capacity,next)->perform effects(next(effects.pipe_buffer capacity))
 |P.Pipe_new(buffer,readers,writers,generation,next)->perform effects(next(effects.pipe_new buffer readers writers generation))
 |P.Pipe_object(pipe,writer,flags,next)->perform effects(next(effects.pipe_object pipe writer flags))
 |P.Install(cloexec,process,object_,next)->perform effects(next(effects.install cloexec process object_))
