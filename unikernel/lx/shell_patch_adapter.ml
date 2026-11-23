(* Runtime IO and strict array primitives. Parser, file-operation ordering and
   edit/search decisions are checked Source policy. *)
open Lwt.Infix
module P=Shell_patch
let native_strings={P.native_trim=String.trim;native_split=String.split_on_char '\n';native_starts=Cmd.starts_with}
type ('d,'a)effects={
 strings:P.string_intrinsics;
 absolute:string->string;dirname:string->string;mkdir:string->unit;
 parent:string->'d*string;is_vfs_error:exn->bool;remove:'d->string->unit;
 read:string->(string,string)result Lwt.t;write:string->string->unit Lwt.t;
 array:string list->'a;values:'a->string list;length:'a->int;get:'a->int->string;slice:'a->int->int->'a;
 stdout:string->unit Lwt.t;stderr:string->unit Lwt.t;stdin:unit->string Lwt.t;
}
type outcome=Finished of int|Operation of int*string list
let rec execute effects=function
 |P.Patch_stdin->effects.stdin()>>=fun text->execute effects(P.patch_start effects.strings text)
 |P.Patch_done status->Lwt.return(Finished status)
 |P.Patch_operation_done(status,changed)->Lwt.return(Operation(status,changed))
 |P.Patch_error message->effects.stderr(P.error_message message)>|=fun()->Finished 1
 |P.Patch_success changed->effects.stdout(P.success_message changed)>|=fun()->Finished 0
 |P.Patch_operations(remaining,changed,status)->execute effects(P.operations_step remaining changed status)
 |P.Patch_operation(name,body,next,changed)->
   Lwt.apply(fun()->execute effects(P.operation_step effects.strings name body(fun status changed->P.Patch_operation_done(status,changed))changed))()>>=fun result->
   (match result with Operation(status,changed)->execute effects(next status changed)|Finished status->execute effects(next status changed))
 |P.Patch_absolute(path,next)->let path=effects.absolute path in execute effects(next path)
 |P.Patch_dirname(path,next)->let directory=effects.dirname path in execute effects(next directory)
 |P.Patch_mkdir(path,next)->effects.mkdir path;execute effects next
 |P.Patch_parent(path,next)->let parent=try Some(effects.parent path)with error->if effects.is_vfs_error error then None else raise error in execute effects(next parent)
 |P.Patch_remove(directory,name,next)->effects.remove directory name;execute effects next
 |P.Patch_write(path,text,next)->effects.write path text>>=fun()->execute effects next
 |P.Patch_read(path,next)->effects.read path>>=fun result->execute effects(next(match result with Ok text->P.Inr text|Error message->P.Inl message))
 |P.Patch_array(values,next)->let array=effects.array values in execute effects(next array)
 |P.Patch_values(array,next)->let values=effects.values array in execute effects(next values)
 |P.Patch_length(array,next)->let length=effects.length array in execute effects(next length)
 |P.Patch_get(array,index,next)->let value=effects.get array index in execute effects(next value)
 |P.Patch_slice(array,start,count,next)->let slice=effects.slice array start count in execute effects(next slice)
 |P.Patch_hunks(path,move,remaining,current,position,valid,changed,next)->execute effects(P.hunks_step effects.strings Fun.id path move remaining current position valid changed next)
 |P.Patch_search(array,old,replacement,count,position,start,phase,next)->execute effects(P.search_step array old replacement count position start phase next)
 |P.Patch_match(array,old,start,offset,trimmed,next)->execute effects(P.match_step effects.strings array old start offset trimmed next)
 |P.Patch_add_record(path,text,changed,next)->execute effects(P.add_record path text changed next)
 |P.Patch_delete_record(path,changed,next)->execute effects(P.delete_record path changed next)
 |P.Patch_update_record(path,current,changed,next)->execute effects(P.update_record path current changed next)
let apply effects text=execute effects(P.patch_start effects.strings text)>|=function Finished status->status|Operation _->assert false

let command effects args=execute effects(P.patch_command effects.strings args)>|=function Finished status->status|Operation _->assert false
