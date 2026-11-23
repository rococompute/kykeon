(* Native state, word expansion, generic async maps and scoped cleanup. *)
open Lwt.Infix
module P=Shell_simple
type ('t,'c,'q) effects={
 view:'t->P.token_view;reset:unit->unit;
 expand:string->string list Lwt.t;expand_assignment:string->string list Lwt.t;expand_test:string->(string*string)Lwt.t;
 environment:unit->(string*string)list;variable:string->string option;set:string->string->unit;unset:string->unit;
 xtrace:unit->bool;trace_output:string->unit Lwt.t;
 redirect:persist:bool->delimiter:char option->'t list->'q->('q->int Lwt.t)->int Lwt.t;
 substitution_status:unit->int;status:unit->int;
 assign_builtin:string->string list->unit;builtins:string list;
 command:string list->'q->int Lwt.t;exit:int->exn;
 functions:unit->(string*'c)list;positions:unit->string list;put_positions:string list->unit;
 locals:unit->(string*string option)list list;put_locals:(string*string option)list list->unit;
 run_function:'c->'q->int Lwt.t;return_status:exn->int option;
 test:(string*string)list->(bool,string)result;report:'q->string->unit Lwt.t;
}
let rec cleanup effects=function
 |P.Clean_done->Lwt.return_unit
 |P.Clean_restore(remaining,next)->cleanup effects(P.restore_step remaining next)
 |P.Clean_set(name,value,next)->effects.set name value;cleanup effects next
 |P.Clean_unset(name,next)->effects.unset name;cleanup effects next
 |P.Clean_positions(values,next)->effects.put_positions values;cleanup effects next
 |P.Clean_locals->cleanup effects(P.local_cleanup(effects.locals()))
 |P.Clean_put_locals(values,next)->effects.put_locals values;cleanup effects next
let rec execute effects context=function
 |P.Simple_done status->Lwt.return status
 |P.Simple_scan(original,remaining,reversed)->execute effects context(P.scan_step original remaining reversed)
 |P.Simple_inspect(token,next)->execute effects context(next(effects.view token))
 |P.Simple_prepare(items,words)->execute effects context(P.prepare items words)
 |P.Simple_reset(items,assignments,commands)->effects.reset();execute effects context(P.Simple_choose(items,assignments,commands))
 |P.Simple_choose(items,assignments,commands)->execute effects context(P.choose items assignments commands)
 |P.Simple_expand_commands(commands,next)->
  Lwt_list.map_s effects.expand commands >|=List.concat >>=fun argv->execute effects context(next argv)
 |P.Simple_expand_assignments(assignments,next)->
  Lwt_list.map_s(fun word->match P.assignment_word word with
   |P.Assignment_empty->Lwt.return P.empty_assignment
   |P.Assignment_expand(name,append,value)->effects.expand_assignment value>|=P.assemble_assignment name append)assignments
  >>=fun assignments->execute effects context(next assignments)
 |P.Simple_after_expansion(items,argv,assignments)->execute effects context(P.after_expansion items argv assignments)
 |P.Simple_save(items,argv,delimiter,assignments,remaining,reversed)->execute effects context(P.save_step items argv delimiter assignments remaining reversed)
 |P.Simple_environment next->execute effects context(next(effects.environment()))
 |P.Simple_apply(remaining,next)->execute effects context(P.apply_step remaining next)
 |P.Simple_variable(name,next)->execute effects context(next(effects.variable name))
 |P.Simple_set(name,value,next)->effects.set name value;execute effects context next
 |P.Simple_assignment_trace(items,assignments)->execute effects context(P.assignment_trace_step items assignments)
 |P.Simple_trace(words,next)->execute effects context(P.trace_step words next)
 |P.Simple_trace_flag next->execute effects context(next(effects.xtrace()))
 |P.Simple_trace_output(text,next)->effects.trace_output text>>=fun()->execute effects context next
 |P.Simple_redirect(persist,delimiter,items,body)->effects.redirect~persist~delimiter items context(fun context->execute effects context body)
 |P.Simple_command_redirect(items,argv,delimiter,temporary)->execute effects context(P.command_redirect items argv delimiter temporary)
 |P.Simple_substitution_status->Lwt.return(effects.substitution_status())
 |P.Simple_status->Lwt.return(effects.status())
 |P.Simple_finalize(body,restore)->Lwt.finalize(fun()->execute effects context body)(fun()->cleanup effects restore)
 |P.Simple_dispatch(argv,temporary)->execute effects context(P.dispatch argv temporary)
 |P.Simple_assign_builtin(name,args,next)->effects.assign_builtin name args;execute effects context next
 |P.Simple_exec args->execute effects context(P.exec_step effects.builtins args)
 |P.Simple_command(argv,exit)->if exit then effects.command argv context>>=fun status->Lwt.fail(effects.exit status)else effects.command argv context
 |P.Simple_functions next->execute effects context(next(effects.functions()))
 |P.Simple_function(name,args)->execute effects context(P.function_start name args)
 |P.Simple_positions next->execute effects context(next(effects.positions()))
 |P.Simple_put_positions(values,next)->effects.put_positions values;execute effects context next
 |P.Simple_locals next->execute effects context(next(effects.locals()))
 |P.Simple_put_locals(values,next)->effects.put_locals values;execute effects context next
 |P.Simple_catch_return body->Lwt.catch(fun()->execute effects context body)(fun error->match effects.return_status error with Some status->Lwt.return status|None->Lwt.fail error)
 |P.Simple_lookup_function name->execute effects context(P.lookup_step name(effects.functions()))
 |P.Simple_run_function body->effects.run_function body context
 |P.Simple_not_found->raise Not_found
 |P.Simple_expand_tests(words,next)->Lwt_list.map_s effects.expand_test words >>=fun values->execute effects context(next values)
 |P.Simple_trace_tests values->execute effects context(P.test_trace_step values)
 |P.Simple_test values->execute effects context(P.test_result(match effects.test values with Ok value->P.Inr value|Error message->P.Inl message))
 |P.Simple_report(text,status)->effects.report context text>|=fun()->status
let run effects items context=execute effects context(P.start items)
