(* Promise orchestration only; decisions and completion data come from Source. *)
module P=Elf_load
type ('node,'header,'fixed,'image) operations={
 parse:'node->(int*int*int*int*'header list)Lwt.t;
 map:bool->'node->int->int->'header list->(int*int*(int*int)list*int)Lwt.t;
 field:'header->P.field->int;range:int->int->bool->'fixed;
 head:'node->int->string Lwt.t;sub:string->int->int->string;
 resolve:string->'node option;sync:unit->unit;image:'fixed P.image->'image;
}
let parsed(etype,entry,offset,count,headers)={P.parsed_type=etype;parsed_entry=entry;parsed_offset=offset;parsed_count=count;parsed_headers=headers}
let mapping(bias,phdr,ranges,brk)={P.map_bias=bias;map_phdr=phdr;map_ranges=ranges;map_break=brk}
let load_with ops bad node=
 let rec complete=function
 |P.Complete_sync next->ops.sync();complete(next())
 |P.Complete_image image->ops.image image
 in
 let rec run=function
 |P.Load_parse(node,next)->Lwt.bind(ops.parse node)(fun value->run(next(parsed value)))
 |P.Load_map(node,etype,offset,headers,next)->Lwt.bind(ops.map true node etype offset headers)(fun value->run(next(mapping value)))
 |P.Load_field(header,which,next)->run(next(ops.field header which))
 |P.Load_range(start,length,writable,next)->run(next(ops.range start length writable))
 |P.Load_invalid message->invalid_arg message
 |P.Load_head(node,length,next)->Lwt.bind(ops.head node length)(fun text->run(next text))
 |P.Load_sub(text,offset,length,next)->run(next(ops.sub text offset length))
 |P.Load_resolve(path,next)->
   let resolved=P.resolve_result path(ops.resolve path)in
   let promise=match resolved with P.Resolved_node node->Lwt.return node|P.Resolved_fail message->Lwt.fail(bad message)in
   Lwt.bind promise(fun node->run(next node))
 |P.Load_map_last(node,etype,offset,headers,next)->Lwt.map(fun value->complete(next(mapping value)))(ops.map false node etype offset headers)
 |P.Load_complete plan->Lwt.return(complete plan)
 |action->run(P.step action)
 in run(P.start node)
