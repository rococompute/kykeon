(* Native string/buffer/IO operations, scoped state storage and async scopes. *)
open Lwt.Infix
module P=Shell_launch
let native_strings={P.native_at=String.get;native_fold_from=(fun start step initial text->
 let state=ref initial in String.iteri(fun index character->if index>=start then state:=step character !state)text;!state)}
type ('b,'q)effects={
 strings:P.string_intrinsics;
 wrapper:string;stdin:'q->string Lwt.t;read:string->(string,string)result Lwt.t;
 subshell:(unit->int Lwt.t)->int Lwt.t;script_exit:(unit->int Lwt.t)->int Lwt.t;
 empty_input:'q->'q;merged_output:'q->'q;run_script:string->'q->int Lwt.t;
 arg0:string->unit;positions:string list->unit;clear_functions:unit->unit;clear_locals:unit->unit;
 condition:int->unit;put_trap:string option->unit;get_trap:unit->string option;
 flag:P.flag->bool->unit;status:int->unit;
 environment:unit->(string*string)list;put_environment:(string*string)list->unit;
 buffer:unit->'b;read_descriptor:int->int->string Lwt.t;index:string->char->int option;slice:string->int->int->string;append:'b->string->unit;contents:'b->string;
 report:'q->string->unit Lwt.t;
}
let input effects context=function P.Input_current->context|P.Input_empty->effects.empty_input context|P.Input_merged->effects.merged_output context
let rec slurp effects=function
 |P.Slurp_done->Lwt.return_unit
 |P.Slurp_read buffer->effects.read_descriptor 5 65536 >>=fun text->slurp effects(P.slurp_step effects.index effects.slice buffer text)
 |P.Slurp_append(buffer,text,next)->effects.append buffer text;slurp effects next
let rec execute effects context=function
 |P.Launch_done status->Lwt.return status
 |P.Launch_report(text,status)->effects.report context text>|=fun()->status
 |P.Launch_stdin next->effects.stdin context>>=fun text->execute effects context(next text)
 |P.Launch_read(path,next)->effects.read path>>=fun result->execute effects context(next(match result with Ok text->P.Inr text|Error message->P.Inl message))
 |P.Launch_context(mode,body)->execute effects(input effects context mode)body
 |P.Launch_body(state,source,arg0,positions,mode)->execute effects context(P.body_start state source arg0 positions mode)
 |P.Launch_subshell(mode,body)->let context=input effects context mode in effects.subshell(fun()->execute effects context body)
 |P.Launch_arg0(value,next)->effects.arg0 value;execute effects context next
 |P.Launch_positions(values,next)->effects.positions values;execute effects context next
 |P.Launch_clear_functions next->effects.clear_functions();execute effects context next
 |P.Launch_clear_locals next->effects.clear_locals();execute effects context next
 |P.Launch_condition(value,next)->effects.condition value;execute effects context next
 |P.Launch_put_trap(value,next)->effects.put_trap value;execute effects context next
 |P.Launch_flag(which,value,next)->effects.flag which value;execute effects context next
 |P.Launch_order_flags(reversed,next)->execute effects context(P.flags_order reversed next)
 |P.Launch_flags(remaining,next)->execute effects context(P.flags_step remaining next)
 |P.Launch_script(source,mode,next)->effects.script_exit(fun()->effects.run_script source(input effects context mode))>>=fun status->execute effects context(next status)
 |P.Launch_exit_trap status->execute effects context(P.trap_step status(effects.get_trap()))
 |P.Launch_trap(source,status)->effects.script_exit(fun()->effects.run_script source(effects.empty_input context))>|=fun _->status
 |P.Launch_status(value,next)->effects.status value;execute effects context next
 |P.Launch_buffer next->let buffer=effects.buffer()in execute effects context(next buffer)
 |P.Launch_grok buffer->slurp effects(P.Slurp_read buffer)>>=fun()->execute effects context(P.grok_finish buffer)
 |P.Launch_environment next->execute effects context(next(effects.environment()))
 |P.Launch_put_environment(values,next)->effects.put_environment values;execute effects context next
 |P.Launch_contents(buffer,next)->let text=effects.contents buffer in execute effects context(next text)
 |P.Launch_direct_script(source,mode)->effects.run_script source(input effects context mode)
let run effects name args context=execute effects context(P.start effects.strings effects.wrapper name args)
