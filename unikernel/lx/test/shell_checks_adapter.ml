(* Generic synchronous list/evaluator primitives and the original numeric
   scrutinee catches. Terminal maps retain only the Source-selected callback. *)
module P=Shell_checks
type 'o effects={
 reverse:string list->string list;pairs:(string->string*string)->string list->(string*string)list;
 test:bool->(string*string)list->(bool,string)result;expression:string list->(string,string)result;
 join:string->string list->string;arithmetic:string->int;
 fold:(int->string->int)->int->string list->int;arithmetic_error:exn->string option;
 output:'o;stdout:'o->string->unit Lwt.t;stderr:'o->string->unit Lwt.t;
}
let rec number e=function
 |P.Number_done value->value
 |P.Number_join(separator,args,next)->number e(next(e.join separator args))
 |P.Number_arithmetic(text,next)->number e(next(e.arithmetic text))
 |P.Number_fold(initial,args,body)->e.fold(fun before text->number e(body before text))initial args
let rec execute e=function
 |P.Done status->Lwt.return status
 |P.Reverse(args,next)->execute e(next(e.reverse args))
 |P.Pairs(args,next)->execute e(next(e.pairs P.pair args))
 |P.Test(double,pairs,next)->let answer=e.test double pairs in execute e(next(match answer with Ok value->P.Test_ok value|Error message->P.Test_error message))
 |P.Expression(args,next)->let answer=e.expression args in execute e(next(match answer with Ok value->P.Expression_ok value|Error message->P.Expression_error message))
 |P.Number_catch(program,next)->
  let answer=try P.Numeric_ok(number e program)with error->match e.arithmetic_error error with Some message->P.Numeric_error message|None->raise error in
  execute e(next answer)
 |P.Output(error,text,next)->Lwt.map next(if error then e.stderr e.output text else e.stdout e.output text)
let run e operation name args=execute e(P.start operation name args)
