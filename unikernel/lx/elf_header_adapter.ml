(* Only primitive reads and exact Lwt bind/map boundaries live here. *)
module P=Elf_header
type ('node,'disk,'buffer) head_operations={
 inspect:'node->'buffer P.backing;disk:unit->'disk option;
 read:'disk->int->int->string Lwt.t;memory:'buffer->int->int->string;
}
let head_with ops bad node length=
 let rec run=function
 |P.Head_inspect(node,length)->run(P.head_view length(ops.inspect node))
 |P.Head_disk(offset,length)->run(P.head_disk offset length(ops.disk()))
 |P.Head_read(disk,offset,length)->ops.read disk offset length
 |P.Head_memory(buffer,length)->Lwt.return(ops.memory buffer 0 length)
 |P.Head_fail message->Lwt.fail(bad message)
 in run(P.Head_inspect(node,length))
type ('node,'header) operations={
 head:'node->int->string Lwt.t;length:string->int;sub:string->int->int->string;
 byte:string->int->int;u16:string->int->int;u32:string->int->int;u64:string->int->int;
 header:int->int->int->int->int->int->'header;
}
let parse_with ops bad node=
 let rec table=function
 |P.Table_u32(text,offset,next)->table(next(ops.u32 text offset))
 |P.Table_u64(text,offset,next)->table(next(ops.u64 text offset))
 |P.Table_make(typ,flags,offset,vaddr,filesz,memsz,next)->table(next(ops.header typ flags offset vaddr filesz memsz))
 |P.Table_done result->result.P.parsed_type,result.P.parsed_entry,result.P.parsed_offset,result.P.parsed_count,result.P.parsed_headers
 |action->table(P.table_step action)
 in
 let finish meta promise=Lwt.map(fun text->table(P.table_start meta text))promise in
 let rec run=function
 |P.Parse_first(node,length)->Lwt.bind(ops.head node length)(fun text->run(P.parse_header node text))
 |P.Parse_length(text,next)->run(next(ops.length text))
 |P.Parse_sub(text,offset,length,next)->run(next(ops.sub text offset length))
 |P.Parse_byte(text,offset,next)->run(next(ops.byte text offset))
 |P.Parse_u16(text,offset,next)->run(next(ops.u16 text offset))
 |P.Parse_u64(text,offset,next)->run(next(ops.u64 text offset))
 |P.Parse_cached(meta,text)->finish meta(Lwt.return text)
 |P.Parse_again(node,length,meta)->finish meta(ops.head node length)
 |P.Parse_fail message->Lwt.fail(bad message)
 in run(P.start node)
