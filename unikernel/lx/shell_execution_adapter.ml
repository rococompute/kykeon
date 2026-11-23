(* Mutable storage, native output buffers, async scopes and command execution.
   List/and-or/pipeline decisions are checked Soma policy. *)
open Lwt.Infix
module P = Shell_execution
type condition_effects = { get_condition : unit -> int; put_condition : int -> unit }
let in_cond effects body =
 let rec cleanup = function
  | P.Condition_get next -> cleanup (next (effects.get_condition ()))
  | P.Condition_put (value,next) -> effects.put_condition value;cleanup next
  | P.Condition_finished -> Lwt.return_unit
  | P.Condition_protected -> assert false
 in
 let rec enter = function
  | P.Condition_get next -> enter (next (effects.get_condition ()))
  | P.Condition_put (value,next) -> effects.put_condition value;enter next
  | P.Condition_protected -> Lwt.finalize body (fun () -> cleanup (P.leave_condition ()))
  | P.Condition_finished -> assert false
 in enter (P.enter_condition ())
type ('c,'b) effects = {
 condition : condition_effects;
 get_status : unit -> int; put_status : int -> unit;
 get_errexit : unit -> bool; get_pipefail : unit -> bool;
 is_negated : 'c -> bool;
 run_command : 'c -> int Lwt.t;
 stage : 'c -> string option -> 'b option -> int Lwt.t;
 capture : unit -> 'b; contents : 'b -> string;
 exit : int -> exn;
}
let rec execute effects = function
 | P.Execution_done status -> Lwt.return status
 | P.Execution_exit status -> Lwt.fail (effects.exit status)
 | P.Execution_get_status next -> execute effects (next (effects.get_status ()))
 | P.Execution_put_status (status,next) -> effects.put_status status;execute effects next
 | P.Execution_pipeline (conditional,commands,next) ->
   (if conditional then in_cond effects.condition (fun () -> pipeline effects commands) else pipeline effects commands) >>= fun status -> execute effects (next status)
 | P.Execution_list (status,remaining) -> execute effects (P.list_step status remaining)
 | P.Execution_andor (first,remaining,next) ->
   Lwt.apply (fun () -> andor effects (first,remaining)) () >>= fun status -> execute effects (next status)
 | P.Execution_andor_more (total,status,index,last,remaining) -> execute effects (P.andor_step total status index last remaining)
 | P.Execution_check_exit (total,status,last) -> execute effects (P.check_exit effects.is_negated total status last)
 | P.Execution_errexit next -> execute effects (next (effects.get_errexit ()))
 | P.Execution_condition next -> execute effects (next (effects.condition.get_condition ()))
 | P.Execution_direct_command command -> effects.run_command command
 | P.Execution_capture next -> let capture=effects.capture () in execute effects (next capture)
 | P.Execution_stage (command,input,capture,next) -> effects.stage command input capture >>= fun status -> execute effects (next status)
 | P.Execution_final_stage (command,input,next) ->
   (* The original final stage and pipeline finish use Lwt.map. Lwt.bind
      can throw a continuation error synchronously for a returned promise;
      catch only that continuation to retain the original failed promise. *)
   let stage=effects.stage command input None in
   stage >>= fun status -> Lwt.catch (fun () -> execute effects (next status)) Lwt.fail
 | P.Execution_contents (capture,next) -> let text=effects.contents capture in execute effects (next text)
 | P.Execution_pipeline_more (input,statuses,remaining) -> execute effects (P.pipeline_step input statuses remaining)
 | P.Execution_pipefail next -> execute effects (next (effects.get_pipefail ()))
and pipeline effects commands = execute effects (P.pipeline_start commands)
and andor effects (first,remaining) = execute effects (P.andor_start Fun.id first remaining)
let run_list effects script = execute effects (P.list_start script)
