(* Original run_script list/and-or/pipeline block from6bf1e2b, with only
   storage, AST classification, buffers and command execution parameterized. *)
open Lwt.Infix
module E = Shell_execution
let in_cond effects f =
 effects.E.put_condition (effects.E.get_condition () + 1);
 Lwt.finalize f (fun () -> effects.E.put_condition (effects.E.get_condition () - 1); Lwt.return_unit)
let rec run_list effects l =
 Lwt_list.fold_left_s (fun _ a -> run_andor effects a) (effects.E.get_status ()) l
and run_andor effects (first,rest) =
 let total=List.length rest in
 let negated=function [c]->effects.E.is_negated c | _->false in
 (if total>0 then in_cond effects.E.condition (fun()->run_pipeline effects first) else run_pipeline effects first) >>= fun rc ->
 effects.E.put_status rc;
 let rec go rc idx last=function
 | []->Lwt.return(rc,last)
 | (op,p)::r->
   if (op="&&" && rc=0)||(op="||" && rc<>0) then
    (if idx=total then run_pipeline effects p else in_cond effects.E.condition (fun()->run_pipeline effects p)) >>= fun rc ->
    effects.E.put_status rc;go rc (idx+1) (Some(idx,p)) r
   else go rc (idx+1) last r
 in
 go rc 1 (if total=0 then Some(0,first) else None) rest >>= fun (rc,last)->
 match last with
 | Some(idx,p) when rc<>0 && effects.E.get_errexit () && effects.E.condition.get_condition ()=0 && idx=total && not(negated p)->Lwt.fail(effects.E.exit rc)
 | _->Lwt.return rc
and run_pipeline effects cmds=match cmds with
| []->Lwt.return 0
| [c]->effects.E.run_command_effect c
| _->
 let rec go input statuses=function
 | []->Lwt.return(List.rev statuses)
 | [c]->effects.E.stage c input None >|= fun rc->List.rev(rc::statuses)
 | c::rest->let b=effects.E.capture () in
   effects.E.stage c input (Some b) >>= fun rc->
   go (Some(effects.E.contents b)) (rc::statuses) rest
 in
 go None [] cmds >|= fun statuses->
 let last=List.nth statuses (List.length statuses-1) in
 if effects.E.get_pipefail () then List.fold_left(fun acc rc->if rc<>0 then rc else acc)0 statuses else last

(* Original command pause/catch and initial AST branches. Residual loop/case/
   function handlers and runtime operations are opaque callbacks. *)
let run_command effects context command =
 effects.E.pause () >>= fun () ->
 Lwt.catch
  (fun () -> match effects.E.view command with
   | Shell_execution.Command_simple_view items -> effects.E.simple items context
   | Shell_execution.Command_not_view command -> in_cond effects.E.command_condition (fun()->effects.E.invoke_command command context) >|= fun rc->if rc=0 then 1 else 0
   | Shell_execution.Command_group_view (body,rd) -> effects.E.redirect rd context (fun context->effects.E.command_list body context)
   | Shell_execution.Command_subshell_view (body,rd) -> effects.E.redirect rd context (fun context->effects.E.subshell(fun()->effects.E.command_list body context))
   | Shell_execution.Command_if_view (arms,otherwise,rd) ->
     effects.E.redirect rd context (fun context->
      let rec go=function
       | (cond,body)::rest->in_cond effects.E.command_condition (fun()->effects.E.command_list cond context) >>= fun rc->if rc=0 then effects.E.command_list body context else go rest
       | []->if otherwise=[] then Lwt.return 0 else effects.E.command_list otherwise context
      in go arms)
   | Shell_execution.Command_while_view (until,cond,body,rd) ->
     effects.E.redirect rd context (fun context->
      let context,cleanup=effects.E.consumable context in
      Lwt.finalize(fun()->
       let rec loop last k =
        if k>100_000 then Lwt.return last else
        in_cond effects.E.command_condition (fun()->effects.E.command_list cond context) >>= fun rc->
        if (rc=0)<>until then
          Lwt.catch(fun()->effects.E.command_list body context >|= fun r->`Next r)
            (fun e->match effects.E.classify_loop e with
             | Shell_execution.Failure_break n->Lwt.return(`Break n)
             | Shell_execution.Failure_continue n->Lwt.return(`Cont n)
             | Shell_execution.Failure_loop_other e->Lwt.fail e) >>= function
          |`Next r->effects.E.pause() >>= fun()->loop r (k+1)
          |`Break n->if n>1 then Lwt.fail(effects.E.break(n-1))else Lwt.return 0
          |`Cont n->if n>1 then Lwt.fail(effects.E.continue(n-1))else loop 0(k+1)
        else Lwt.return last
       in loop 0 0)cleanup)
   | Shell_execution.Command_for_view (name,words,body,rd) ->
     effects.E.redirect rd context (fun context->
      (match words with Some words->effects.E.expand_values words context|None->Lwt.return(effects.E.positions())) >>= fun values->
      let rec loop last=function
       |[]->Lwt.return last
       |value::remaining->effects.E.set_variable name value;
         Lwt.catch(fun()->effects.E.command_list body context >|= fun r->`Next r)
          (fun e->match effects.E.classify_loop e with
           |Shell_execution.Failure_break n->Lwt.return(`Break n)
           |Shell_execution.Failure_continue n->Lwt.return(`Cont n)
           |Shell_execution.Failure_loop_other e->Lwt.fail e) >>= function
         |`Next r->loop r remaining
         |`Break n->if n>1 then Lwt.fail(effects.E.break(n-1))else Lwt.return 0
         |`Cont n->if n>1 then Lwt.fail(effects.E.continue(n-1))else loop 0 remaining
      in loop 0 values)
   | Shell_execution.Command_case_view (subject,arms,rd) ->
     effects.E.redirect rd context (fun context->
       effects.E.expand_subject (Option.value~default:""(effects.E.word subject))context >>= fun subject->
       let subject=String.concat " " subject in
       let rec go=function
       |(patterns,body)::remaining->
          Lwt_list.map_s(fun token->match effects.E.word token with Some word->effects.E.expand_pattern word context|None->Lwt.return[])patterns
          >|=List.concat >>= fun patterns->
          if List.exists(fun pattern->effects.E.matches pattern subject)patterns then effects.E.command_list body context else go remaining
       |[]->Lwt.return 0
       in go arms)
   | Shell_execution.Command_function_view (name,body) ->
     effects.E.put_functions((name,body)::List.remove_assoc name(effects.E.get_functions()));Lwt.return 0)
  (fun error -> match effects.E.classify error with
   | Shell_execution.Failure_unbound name -> effects.E.report ("sh: "^name^": unbound variable\n") context >>= fun () -> Lwt.fail(effects.E.command_exit 1)
   | Shell_execution.Failure_command status -> Lwt.return status
   | Shell_execution.Failure_filesystem code ->
      let name=match effects.E.simple_word command with Some word->Shell.display word^": "|None->""in
      effects.E.report ("sh: "^name^effects.E.strerror code^"\n") context >|= fun ()->1
   | Shell_execution.Failure_other error -> Lwt.fail error)
