(* Native stdlib byte/list operations, resolve-only catch, bind and iter_s. *)
open Lwt.Infix
module P=Shell_file
let native_strings={P.length=String.length;sub=String.sub;starts=Cmd.starts_with;split=String.split_on_char;head=List.hd;
 drop=Cmd.drop;trim=String.trim;reverse=List.rev;basename=Filename.basename;any_byte=String.exists;code=Char.code;first=(fun text->text.[0])}
type 'n operations={strings:P.strings;filter:(string->bool)->string list->string list;resolve:string->'n;view:'n->P.view;read:'n->string Lwt.t;stdout:string->unit Lwt.t}
let rec file_action e=function
|P.Write text->e.stdout text
|P.Resolve(path,next)->let found=match e.resolve path with node->Some node|exception Vfs.Err _->None in file_action e(next found)
|P.View(node,next)->file_action e(next(e.view node))
|P.Read(node,path)->
 let promise=e.read node in
 let strings=e.strings and stdout=e.stdout in
 promise >>=fun text->stdout(P.after_read strings path text)
let file e path=file_action e(P.file_start path)
let run e args=Lwt_list.iter_s(file e)(e.filter(P.operand e.strings)args)>|=P.final_status
