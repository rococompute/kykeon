(* Individual storage/byte/block/guest operations. Typed interpreters retain
   the original direct-return, mapped-loader and nested-update map scopes. *)
open Lwt.Infix
module P=Vfs_content
type('n,'f,'m,'b,'d,'c)operations={kind:'n->('f,'m)P.view;
 buffer:'m->'b;size:'m->int;length:'b->int;text_length:string->int;
 make_bytes:int->char->'b;of_string:string->'b;substring:'b->int->int->string;
 fill:'b->int->int->char->unit;blit:'b->int->'b->int->int->unit;
 set_buffer:'m->'b->unit;set_size:'m->int->unit;store_memory:'f->'b->int->unit;
 make_file:'b->int->int->'n;clock:unit->'c;set_mtime:'n->'c->unit;
 poke:int->'b->int->int->unit;disk:unit->'d option;
 read_string:'d->int->int->string Lwt.t;read_guest:'d->int->int->int->unit Lwt.t;error:int->exn}
let rec sync ops=function
 |P.Return value->value|P.Raise code->raise(ops.error code)
 |P.Kind(node,next)->sync ops(next(ops.kind node))
 |P.Buffer(memory,next)->sync ops(next(ops.buffer memory))
 |P.Size(memory,next)->sync ops(next(ops.size memory))
 |P.Length(buffer,next)->sync ops(next(ops.length buffer))
 |P.Text_length(text,next)->sync ops(next(ops.text_length text))
 |P.Make_bytes(size,byte,next)->sync ops(next(ops.make_bytes size byte))
 |P.Of_string(text,next)->sync ops(next(ops.of_string text))
 |P.Substring(buffer,offset,size,next)->sync ops(next(ops.substring buffer offset size))
 |P.Fill(buffer,offset,size,byte,next)->ops.fill buffer offset size byte;sync ops(next())
 |P.Blit(source,source_offset,target,target_offset,size,next)->ops.blit source source_offset target target_offset size;sync ops(next())
 |P.Set_buffer(memory,buffer,next)->ops.set_buffer memory buffer;sync ops(next())
 |P.Set_size(memory,size,next)->ops.set_size memory size;sync ops(next())
 |P.Store_memory(file,buffer,size,next)->ops.store_memory file buffer size;sync ops(next())
 |P.Make_file(buffer,size,mode,next)->sync ops(next(ops.make_file buffer size mode))
 |P.Clock next->sync ops(next(ops.clock()))
 |P.Set_mtime(node,time,next)->ops.set_mtime node time;sync ops(next())
 |P.Poke(address,buffer,offset,size,next)->ops.poke address buffer offset size;sync ops(next())
let rec memory ops=function
 |P.Memory_kind(node,next)->memory ops(next(ops.kind node))
 |P.Memory_disk next->memory ops(next(ops.disk()))
 |P.Memory_buffer(record,next)->memory ops(next(ops.buffer record))
 |P.Memory_return buffer->Lwt.return buffer|P.Memory_raise code->raise(ops.error code)
 |P.Memory_read(disk,offset,size,map)->ops.read_string disk offset size >|=fun text->sync ops(map text)
 |P.Memory_value(text,map)->Lwt.return text >|=fun text->sync ops(map text)
let rec read ops=function
 |P.Read_kind(node,next)->read ops(next(ops.kind node))
 |P.Read_disk next->read ops(next(ops.disk()))
 |P.Read_return text->Lwt.return text|P.Read_fail code->Lwt.fail(ops.error code)
 |P.Read_raw(disk,offset,size)->ops.read_string disk offset size
 |P.Read_sync body->Lwt.return(sync ops body)
let rec pread ops=function
 |P.Pread_kind(node,next)->pread ops(next(ops.kind node))
 |P.Pread_disk next->pread ops(next(ops.disk()))
 |P.Pread_return count->Lwt.return count|P.Pread_fail code->Lwt.fail(ops.error code)
 |P.Pread_sync(body,next)->pread ops(next(sync ops body))
 |P.Pread_raw(disk,offset,size,address,map)->Lwt.map map(ops.read_guest disk offset size address)
let rec update ops=function
 |P.Update_kind(node,next)->update ops(next(ops.kind node))
 |P.Update_map(body,map)->
  (match body with P.Initial_return->Lwt.return_unit|P.Initial_materialize node->memory ops(P.materialize node)>|=ignore)
  >|=fun()->sync ops(map())
let size ops node=sync ops(P.metadata_size node)
let mode ops node=sync ops(P.metadata_mode node)
let dtype ops node=sync ops(P.metadata_dtype node)
let ensure_cap ops record need=sync ops(P.ensure_capacity record need)
let to_mem ops node=memory ops(P.materialize node)
let read_string ops node=read ops(P.read_start node)
let pread_guest ops node position address count=pread ops(P.pread_start node position address count)
let write_bytes ops node position source source_offset count=update ops(P.write_start node position source source_offset count)
let truncate ops node count=update ops(P.truncate_start node count)
let new_file ops mode text=sync ops(P.new_file_start mode text)
