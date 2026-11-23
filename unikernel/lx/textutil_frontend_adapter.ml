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
let parsed=function Ok(options,operands)->P.Parsed(options,operands)|Error message->P.Parse_error message
let text_result=function Ok text->P.Text_ok text|Error message->P.Text_error message
let date_result=function Ok(format,time)->P.Date_ok(format,time)|Error message->P.Date_error message
let rec execute effects=function
 (* Tail-project consumed action fields before entering allocating leaves. *)
 |P.Getopt(table,arguments,next)->getopt effects table arguments next
 |P.Head_parse(tail,arguments,table,next)->head_parse effects tail arguments table next
 |P.Diff_parse(arguments,table,next)->diff_parse effects arguments table next
 |P.Run(context,runner,options,operands)->effects.invoke runner context options operands
 |P.Usage(context,name,message,status)->effects.usage context name message status
 |P.Diff_error(context,formatter,message)->effects.diff_error context formatter message
 |P.Sequence(arguments,next)->sequence effects arguments next
 |P.Date_options(context,arguments,next)->date_options effects context arguments next
 |P.Inputs(context,name,files,process)->effects.inputs context name files(fun _ text->execute effects(process text))
 |P.Output(context,text,status)->output effects.output context text status
and getopt effects table arguments next=
 let result=effects.getopt table arguments in execute effects(next(parsed result))
and head_parse effects tail original table next=
 let rewritten=effects.head_arguments tail original in
 let result=effects.getopt table rewritten in execute effects(next(parsed result))
and diff_parse effects original table next=
 let rewritten=effects.diff_arguments original in
 let result=effects.getopt table rewritten in execute effects(next(parsed result))
and sequence effects arguments next=
 let result=effects.sequence arguments in
 (* Keep the original leaf/output frame until the output call, then tail-map
    without retaining it during the returned promise. Other routes tail-delegate. *)
 match next(text_result result)with
 |P.Output(context,text,status)->let promise=effects.output context text in promise>|=fun()->status
 |other->execute effects other
and date_options effects context arguments next=
 let result=effects.date_options context arguments in
 match next(date_result result)with
 |P.Output(context,text,status)->let promise=effects.output context text in promise>|=fun()->status
 |other->execute effects other
and output writer context text status=let promise=writer context text in promise>|=fun()->status
let run effects operation context arguments=execute effects(P.start effects.api operation context arguments)
