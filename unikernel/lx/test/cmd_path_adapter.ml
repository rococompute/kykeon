(* Native VFS calls, byte conversion and scoped Lwt combinators. Terminal
   mappers capture only closed Source continuations, never the operations. *)
open Lwt.Infix
module P=Cmd_path
let result=function P.Inl value->Ok value|P.Inr error->Error error
let strerror=P.strerror string_of_int
let kind node=match node.Vfs.kind with Vfs.Chr _->P.Character|Vfs.Dir _->P.Directory|Vfs.Builtin name->P.Builtin name|_->P.Other
type 'n read_operations={resolve:string->'n;kind:'n->P.kind;read:'n->string Lwt.t;stdin:unit->string Lwt.t}
let rec read ops=function
|P.Read_done value->Lwt.return(result value)
|P.Read_stdin map->ops.stdin() >|=fun text->result(map text)
|P.Read_string(node,map)->ops.read node >|=fun text->result(map text)
|P.Read_kind(node,next)->read ops(next(ops.kind node))
|P.Read_resolve(path,next)->
 let found=match ops.resolve path with node->P.Inr node|exception Vfs.Err code->P.Inl code in
 read ops(next found)
let read_with ops path=read ops(P.read_start string_of_int path)
let read_path ~cwd ~stdin path=read_with{resolve=(fun path->fst(Vfs.resolve ~cwd path));kind;read=Vfs.read_string;stdin}path

type 'n write_operations={resolve:string->'n;kind:'n->P.kind;size:'n->int;truncate:'n->int->unit Lwt.t;
 write:'n->int->bytes->int->int->int Lwt.t;parent:string->'n*string;new_file:string->'n;add:'n->string->'n->unit}
let mapped_write write=function
|P.Write_request(node,position,text,offset,length,map)->
 write node position(Bytes.of_string text)offset length >|=fun count->result(map count)
let rec write ops=function
|P.Write_done value->Lwt.return(result value)
|P.Write_kind(node,next)->write ops(next(ops.kind node))
|P.Write_size(node,next)->write ops(next(ops.size node))
|P.Write_resolve(path,next)->
 let found=match ops.resolve path with node->Some node|exception Vfs.Err _->None in write ops(next found)
|P.Write_parent(path,next)->
 let found=match ops.parent path with value->Some value|exception Vfs.Err _->None in write ops(next found)
|P.Write_new(text,next)->write ops(next(ops.new_file text))
|P.Write_add(parent,name,node,next)->ops.add parent name node;write ops(next())
|P.Write_bind(before,next)->
 let issue=ops.write in
 (match before with P.Ready->Lwt.return_unit|P.Truncate(node,length)->ops.truncate node length)
 >>=fun()->mapped_write issue(next())
let write_with ?(append=false) ops path text=write ops(P.write_start append path text)
let write_path ?(append=false) ~cwd path text=write_with ~append{
 resolve=(fun path->fst(Vfs.resolve ~cwd path));kind;size=Vfs.size;truncate=Vfs.truncate;write=Vfs.write_bytes;
 parent=Vfs.parent ~cwd;new_file=(fun text->Vfs.new_file text);add=(fun dir name node->ignore(Vfs.add dir name node))}path text
