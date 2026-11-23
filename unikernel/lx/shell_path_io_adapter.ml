(* VFS/storage primitives and the original native catch/map/bind scopes. *)
open Lwt.Infix
module P=Shell_path_io
type literal_answers={null_content:(string,string)result;empty_content:(string,string)result;directory_content:(string,string)result}
type ('d,'n,'b,'o,'i)effects={
 literals:literal_answers;
 cwd:'d->string;resolve:string->string->'n;classify:exn->int option;kind:'n->P.node_kind;
 image:string->string;strerror:int->string;read_string:'n->string Lwt.t;
 size:'n->int;truncate:'n->int->unit Lwt.t;length:string->int;bytes:string->'b;
 write_bytes:'n->int->'b->int->int->int Lwt.t;parent:string->string->'n*string;
 new_file:string->'n;add:'n->string->'n->unit;
 input:'i->string Lwt.t;stdout:'o->string->unit Lwt.t;first:string->char;filter:(string->bool)->string list->string list;
}
let protect effects body=match body()with
 |node->P.Found node
 |exception error->match effects.classify error with Some code->P.Absent code|None->raise error
let resolve effects cwd path=protect effects(fun()->effects.resolve cwd path)
let lookup_cwd effects io=protect effects(fun()->effects.cwd io)
let answer literals=function P.Content text->Ok text|P.Read_error text->Error text
 |P.Null_content->literals.null_content|P.Empty_content->literals.empty_content|P.Directory_content->literals.directory_content
let rec read_execute effects=function
 |P.Read_return result->Lwt.return(answer effects.literals result)
 |P.Read_cwd(io,next)->let cwd=lookup_cwd effects io in read_execute effects(next cwd)
 |P.Read_resolve(cwd,path,next)->let found=resolve effects cwd path in read_execute effects(next found)
 |P.Read_kind(node,next)->let kind=effects.kind node in read_execute effects(next kind)
 |P.Read_image(name,next)->let text=effects.image name in read_execute effects(next text)
 |P.Read_strerror(code,next)->let text=effects.strerror code in read_execute effects(next text)
 |P.Read_data(node,next)->
  (* Keep only literal values, not the consumed operations/provider record. *)
  let literals=effects.literals in effects.read_string node>|=fun text->answer literals(next text)
let rec write_execute effects=function
 |P.Write_done->Lwt.return_unit
 |P.Write_lookup_cwd(io,next)->let cwd=lookup_cwd effects io in write_execute effects(next cwd)
 |P.Write_cwd(io,next)->let cwd=effects.cwd io in write_execute effects(next cwd)
 |P.Write_resolve(cwd,path,next)->let found=resolve effects cwd path in write_execute effects(next found)
 |P.Write_kind(node,next)->let kind=effects.kind node in write_execute effects(next kind)
 |P.Write_size(node,next)->let position=effects.size node in write_execute effects(next position)
 |P.Write_ready next->Lwt.return_unit >>=fun()->write_execute effects(next())
 |P.Write_truncate(node,next)->effects.truncate node 0 >>=fun()->write_execute effects(next())
 |P.Write_length(text,next)->let length=effects.length text in write_execute effects(next length)
 |P.Write_bytes(text,next)->let bytes=effects.bytes text in write_execute effects(next bytes)
 |P.Write_store(node,position,data,offset,length)->effects.write_bytes node position data offset length>|=ignore
 |P.Write_parent(cwd,path,next)->let parent=effects.parent cwd path in write_execute effects(next parent)
 |P.Write_new_file(text,next)->let node=effects.new_file text in write_execute effects(next node)
 |P.Write_add(directory,name,node,next)->effects.add directory name node;write_execute effects next
let read effects io path=read_execute effects(P.read_start io path)
let write effects ~append io path text=write_execute effects(P.write_start append io path text)
let rec tee_execute effects=function
 |P.Tee_input(input,next)->tee_input effects input next
 |P.Tee_files(io,append,text,paths,next)->
  Lwt_list.iter_s(fun path->write effects~append io path text)paths >>=fun()->tee_execute effects(next())
 |P.Tee_output(output,text,status)->tee_output effects.stdout output text status
and tee_input effects input next=let promise=effects.input input in promise >>=fun text->tee_execute effects(next text)
and tee_output stdout output text status=let promise=stdout output text in promise>|=fun()->status
let tee effects io output args input=tee_execute effects(P.tee_start effects.first effects.filter io output args input)
