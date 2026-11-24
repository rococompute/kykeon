(* Native floating scalars and original promise boundaries. *)
module P=Shell_clock
open Lwt.Infix
let compatibility output pool operation args=output(P.compat pool operation args)>|=fun()->0
type timeout_effects={length:string->int;drop:int->string->string;all:(char->bool)->string->bool;delegate:string list->int Lwt.t;missing:unit->int Lwt.t}
let rec timeout e=function
 |P.Timeout_strip args->timeout e(P.timeout_start args)
 |P.Timeout_length(text,tail)->let length=e.length text in timeout e(P.timeout_length text tail length)
 |P.Timeout_numeric(text,offset,tail)->let text=e.drop offset text in let numeric=e.all P.duration_character text in timeout e(P.timeout_numeric tail numeric)
 |P.Timeout_delegate cmd->e.delegate cmd
 |P.Timeout_missing->e.missing()
let timeout_command e args=timeout e(P.timeout_start args)
type 'f sleep_effects={fold:('f->string->'f)->'f->string list->'f;length:string->int;last:string->int->char;substring:string->int->int->string;parse:string->'f;zero:unit->'f;constant:P.scale->'f;multiply:'f->'f->'f;add:'f->'f->'f}
let rec parse_string e=function
 |P.Parse_done text->text
 |P.Parse_length(text,next)->parse_string e(next(e.length text))
 |P.Parse_last(text,index,next)->parse_string e(next(e.last text index))
 |P.Parse_substring(text,length)->e.substring text 0 length
let parse e text=try e.parse(parse_string e(P.parse_text text))with _->e.zero()
let rec sleep_step e=function
 |P.Sleep_parse(text,next)->sleep_step e(next(parse e text))
 |P.Sleep_length(text,next)->sleep_step e(next(e.length text))
 |P.Sleep_last(text,index,next)->sleep_step e(next(e.last text index))
 |P.Sleep_constant(unit,next)->sleep_step e(next(e.constant unit))
 |P.Sleep_multiply(left,right,next)->sleep_step e(next(e.multiply left right))
 |P.Sleep_add(left,right,next)->sleep_step e(next(e.add left right))
 |P.Sleep_value value->value
let sleep e initial convert wait args=
 let total=e.fold(fun acc text->sleep_step e(P.sleep_item acc text))initial args in
 let duration=sleep_step e(P.sleep_duration total)in
 wait(convert duration)>|=fun()->0
type 'f time_finish={now:unit->'f;subtract:'f->'f->'f;render:'f->string;emit:string->unit Lwt.t}
let rec time_finish e=function
 |P.Time_clock next->time_finish e(next(e.now()))
 |P.Time_subtract(now,start,next)->time_finish e(next(e.subtract now start))
 |P.Time_render(duration,next)->time_finish e(next(e.render duration))
 |P.Time_emit(text,status)->e.emit text>|=fun()->status
 |P.Time_call _|P.Time_pure _->assert false
let rec time_start clock command finish=function
 |P.Time_clock next->time_start clock command finish(next(clock()))
 |P.Time_call(cmd,next)->Lwt.bind(command cmd)(fun status->time_finish finish(next status))
 |P.Time_pure(status,next)->Lwt.bind(Lwt.return status)(fun status->time_finish finish(next status))
 |_->assert false
let time clock command finish args=time_start clock command finish(P.time_start args)
