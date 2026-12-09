(* Promise orchestration only; decisions and completion data come from Source.
   Narrow phase continuations deliberately drop consumed header/range state,
   the main claim callback, and the resolver at their original lifetime points. *)
module P=Elf_load
type ('node,'header,'fixed,'image) operations={
 parse:'node->(int*int*int*int*'header list)Lwt.t;
 map_main:'node->int->int->'header list->(int*int*(int*int)list*int)Lwt.t;
 map_interpreter:'node->int->int->'header list->(int*int*(int*int)list*int)Lwt.t;
 field:'header->P.field->int;range:int->int->bool->'fixed;
 head:'node->int->string Lwt.t;sub:string->int->int->string;
 resolve:string->'node option;sync:unit->unit;image:'fixed P.image->'image;
}
let parsed(etype,entry,offset,count,headers)={P.parsed_type=etype;parsed_entry=entry;parsed_offset=offset;parsed_count=count;parsed_headers=headers}
let mapping(bias,phdr,ranges,brk)={P.map_bias=bias;map_phdr=phdr;map_ranges=ranges;map_break=brk}
let load_with ops bad node=
 let {parse;map_main;map_interpreter;field;range;head;sub;resolve;sync;image}=ops in
 let rec complete=function
 |P.Complete_sync next->sync();complete(next())
 |P.Complete_image value->image value
 in
 let final_map=function
 |P.Load_map_last(node,etype,offset,headers,next)->
   Lwt.map(fun value->complete(next(mapping value)))(map_interpreter node etype offset headers)
 |_->invalid_arg "ELF interpreter mapping phase"
 in
 let interpreter=function
 |P.Load_parse(node,next)->Lwt.bind(parse node)(fun value->final_map(next(parsed value)))
 |_->invalid_arg "ELF interpreter parsing phase"
 in
 let rec files=function
 |P.Load_field(header,which,next)->files(next(field header which))
 |P.Load_range(start,length,writable,next)->files(next(range start length writable))
 |P.Load_invalid message->invalid_arg message
 |P.Load_head(node,offset,length,next)->Lwt.bind(head node (offset+length))(fun text->files(next 0 text))
 |P.Load_sub(text,offset,length,next)->files(next(sub text offset length))
 |P.Load_resolve(path,next)->
   let resolved=P.resolve_result path(resolve path)in
   let promise=match resolved with P.Resolved_node node->Lwt.return node|P.Resolved_fail message->Lwt.fail(bad message)in
   Lwt.bind promise(fun node->interpreter(next node))
 |P.Load_complete plan->Lwt.return(complete plan)
 |action->files(P.step action)
 in
 let main_map=function
 |P.Load_map(node,etype,offset,headers,next)->Lwt.bind(map_main node etype offset headers)(fun value->files(next(mapping value)))
 |_->invalid_arg "ELF main mapping phase"
 in
 match P.start node with
 |P.Load_parse(node,next)->Lwt.bind(parse node)(fun value->main_map(next(parsed value)))
 |_->invalid_arg "ELF main parsing phase"
