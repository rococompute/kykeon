(* Original run_script list/and-or/pipeline block from6bf1e2b, with only
   storage, AST classification, buffers and command execution parameterized. *)
open Lwt.Infix
module E = Shell_execution_adapter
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
| [c]->effects.E.run_command c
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
