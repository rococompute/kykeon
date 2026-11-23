(* Generic native list operations and original fold/map boundaries. Keep the
   actual output record, including peer callbacks, until the fold releases it. *)
open Lwt.Infix
module P=Shell_lookup
type ('f,'o)effects={
 byte:string->char;filter:(string->bool)->string list->string list;
 functions:unit->'f;has_function:string->'f->bool;builtin:string->bool;lookup:string->string option;
 output:'o;stdout:'o->string->unit Lwt.t;stderr:'o->string->unit Lwt.t;
}
let rec execute e=function
 |P.Done status->Lwt.return status
 |P.Filter(args,next)->execute e(next(e.filter(P.keep e.byte)args))
 |P.Fold(state,files)->Lwt_list.fold_left_s(fun status name->execute e(P.one_file state status name))0 files
 |P.Functions next->execute e(next(e.functions()))
 |P.Has_function(name,functions,next)->execute e(next(e.has_function name functions))
 |P.Builtin(name,next)->execute e(next(e.builtin name))
 |P.Lookup(name,next)->execute e(next(e.lookup name))
 |P.Output(error,text,status)->(if error then e.stderr e.output text else e.stdout e.output text)>|=fun()->status
 |P.Silent status->Lwt.return_unit>|=fun()->status
let type_command e args=execute e(P.start_type args)
let which_command e command args=execute e(P.start_which command args)
