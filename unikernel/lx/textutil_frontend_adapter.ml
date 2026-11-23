(* Canonical checked leaves and native direct/map/input-callback scopes. *)
open Lwt.Infix
module P=Textutil_frontend
type ('c,'s,'f,'r,'o,'t)effects={
 api:('s,'f,'r,'t)P.interface;
 getopt:'s->string list->('o*string list,string)result;
 head_arguments:bool->string list->string list;diff_arguments:string list->string list;
 invoke:'r->'c->'o->string list->int Lwt.t;usage:'c->string->string->int->int Lwt.t;
 diff_error:'c->'f->string->int Lwt.t;sequence:string list->(string,string)result;
 date_options:'c->string list->(string*'t,string)result;
 inputs:'c->string->string list->(string->string->int Lwt.t)->int Lwt.t;
 output:'c->string->unit Lwt.t;
}
let rec execute effects=function
 |P.Getopt(table,arguments,next)->let result=effects.getopt table arguments in
  execute effects(next(match result with Ok(options,operands)->P.Parsed(options,operands)|Error message->P.Parse_error message))
 |P.Head_arguments(tail,arguments,next)->let arguments=effects.head_arguments tail arguments in execute effects(next arguments)
 |P.Diff_arguments(arguments,next)->let arguments=effects.diff_arguments arguments in execute effects(next arguments)
 |P.Run(context,runner,options,operands)->effects.invoke runner context options operands
 |P.Usage(context,name,message,status)->effects.usage context name message status
 |P.Diff_error(context,formatter,message)->effects.diff_error context formatter message
 |P.Sequence(arguments,next)->let result=effects.sequence arguments in execute effects(next(match result with Ok text->P.Text_ok text|Error message->P.Text_error message))
 |P.Date_options(context,arguments,next)->let result=effects.date_options context arguments in execute effects(next(match result with Ok(format,time)->P.Date_ok(format,time)|Error message->P.Date_error message))
 |P.Inputs(context,name,files,process)->effects.inputs context name files(fun _ text->execute effects(process text))
 |P.Output(context,text,status)->output effects.output context text status
and output writer context text status=let promise=writer context text in promise>|=fun()->status
let run effects operation context arguments=execute effects(P.start effects.api operation context arguments)
