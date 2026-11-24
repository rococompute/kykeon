(* Collection and formatting primitives with Source-provided callback bodies. *)
module P=Shell_lines
open Lwt.Infix
type text_effects={
 concat:string->string list->string;append:string->string->string;lines:string->string list;
 mapi:(int->string->string)->string list->string list;init:int->(int->string)->string list;
 render:int->string->string;
}
let line e=function P.Line_request(index,text)->e.render index text
let append e=function P.Append_request(left,right)->e.append left right
let rec build e=function
 |P.Built text->text
 |P.Concat(separator,items,next)->let text=e.concat separator items in build e(next text)
 |P.Append(left,right,next)->let text=e.append left right in build e(next text)
 |P.Lines(text,next)->let lines=e.lines text in build e(next lines)
 |P.Mapi(items,each,next)->let rows=e.mapi(fun index text->line e(each index text))items in build e(next rows)
 |P.Init(count,each,next)->let rows=e.init count(fun index->append e(each index))in build e(next rows)
type input_effects={strings:P.string_ops;filter:(string->bool)->string list->string list;stdin:unit->string Lwt.t;read_path:string->(string,string)result Lwt.t}
type 'r output_effects={text:text_effects;literals:P.literals;
 case:'a. 'r->ok:(string->'a)->error:(string->'a)->'a;
 stdout:string->unit Lwt.t;stderr:string->unit Lwt.t}
let rec output e=function
 |P.Result_case(reply,ok,error)->output e(e.case reply~ok~error)
 |P.Stdout(program,status)->let text=build e.text program in e.stdout text>|=fun()->status
 |P.Stderr(program,status)->let text=build e.text program in e.stderr text>|=fun()->status
let read e=function
 |P.From_stdin->e.stdin()>|=fun text->Ok text
 |P.From_path path->e.read_path path
let nl input finish args=
 let files=input.filter(P.candidate input.strings)args in
 let choice=P.choose_input files in
 Lwt.bind(read input choice)(fun reply->output finish(P.nl_after finish.literals reply))
let yes text output literals args=let message=build text(P.yes_text literals args)in output message>|=fun()->0
