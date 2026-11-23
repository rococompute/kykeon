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

type ('c,'i,'t,'q) command_effects = {
 command_condition : condition_effects;
 pause : unit -> unit Lwt.t;
 view : 'c -> ('c,'i,'t) P.command_view;
 simple : 'i -> 'q -> int Lwt.t;
 command : 'c -> 'q -> int Lwt.t;
 list : ('c list * (string * 'c list) list) list -> 'q -> int Lwt.t;
 redirect : 'i -> 'q -> ('q -> int Lwt.t) -> int Lwt.t;
 subshell : (unit -> int Lwt.t) -> int Lwt.t;
 consumable : 'q -> 'q * (unit -> unit Lwt.t);
 expand_values : 'i -> 'q -> string list Lwt.t;
 positions : unit -> string list;
 set_variable : string -> string -> unit;
 classify_loop : exn -> exn P.loop_failure;
 break : int -> exn;
 continue : int -> exn;
 word : 't -> string option;
 expand_subject : string -> 'q -> string list Lwt.t;
 expand_pattern : string -> 'q -> string list Lwt.t;
 matches : string -> string -> bool;
 get_functions : unit -> (string * 'c) list;
 put_functions : (string * 'c) list -> unit;
 classify : exn -> exn P.command_failure;
 simple_word : 'c -> string option;
 strerror : int -> string;
 report : string -> 'q -> unit Lwt.t;
 command_exit : int -> exn;
}
let rec execute_command effects context = function
 | P.Command_done status -> Lwt.return status
 | P.Command_pause command -> effects.pause () >>= fun () -> execute_command effects context (P.Command_protected command)
 | P.Command_protected command -> Lwt.catch
    (fun () -> execute_command effects context (P.command_dispatch (effects.view command)))
    (fun error -> execute_command effects context (P.command_error command (effects.classify error)))
 | P.Command_simple items -> effects.simple items context
 | P.Command_negate command -> in_cond effects.command_condition (fun () -> effects.command command context) >|= P.negate_status
 | P.Command_redirect (items,body) -> effects.redirect items context (fun context -> execute_command effects context body)
 | P.Command_subshell body -> effects.subshell (fun () -> execute_command effects context body)
 | P.Command_list body -> effects.list body context
 | P.Command_if (arms,otherwise) -> execute_command effects context (P.command_if_step arms otherwise)
 | P.Command_if_condition (body,next) ->
    in_cond effects.command_condition (fun () -> effects.list body context) >>= fun status -> execute_command effects context (next status)
 | P.Command_consumable body ->
    let context,cleanup=effects.consumable context in
    Lwt.finalize (fun () -> execute_command effects context body) cleanup
 | P.Command_while (until,condition,body,last,count) -> execute_command effects context (P.command_while_step until condition body last count)
 | P.Command_for (name,body,last,remaining) -> execute_command effects context (P.command_for_step name body last remaining)
 | P.Command_expand_values (words,next) -> effects.expand_values words context >>= fun values -> execute_command effects context (next values)
 | P.Command_positions next -> let values=effects.positions () in execute_command effects context (next values)
 | P.Command_set_variable (name,value,next) -> effects.set_variable name value; execute_command effects context next
 | P.Command_loop_body (body,next) ->
    Lwt.catch (fun () -> effects.list body context >|= fun status -> P.Loop_next status)
      (fun error -> match P.loop_error (effects.classify_loop error) with P.Inl error -> Lwt.fail error | P.Inr outcome -> Lwt.return outcome)
    >>= fun outcome -> execute_command effects context (next outcome)
 | P.Command_loop_pause next -> effects.pause () >>= fun () -> execute_command effects context next
 | P.Command_break depth -> Lwt.fail (effects.break depth)
 | P.Command_continue depth -> Lwt.fail (effects.continue depth)
 | P.Command_word (token,next) -> let word=effects.word token in execute_command effects context (next word)
 | P.Command_expand_subject (word,next) -> effects.expand_subject word context >>= fun words -> execute_command effects context (next words)
 | P.Command_case (subject,arms) -> execute_command effects context (P.command_case_step subject arms)
 | P.Command_patterns (remaining,reversed,next) -> execute_command effects context (P.command_patterns_step remaining reversed next)
 | P.Command_pattern (token,next) ->
    Lwt.apply (fun token -> match P.pattern_input (effects.word token) with
      | P.Pattern_empty -> Lwt.return_nil | P.Pattern_expand word -> effects.expand_pattern word context) token
    >>= fun words -> execute_command effects context (next words)
 | P.Command_match_patterns (subject,patterns,next) -> execute_command effects context (P.command_match_step subject patterns next)
 | P.Command_match (pattern,subject,next) -> let matched=effects.matches pattern subject in execute_command effects context (next matched)
 | P.Command_get_functions next -> let functions=effects.get_functions () in execute_command effects context (next functions)
 | P.Command_put_functions (functions,next) -> effects.put_functions functions;execute_command effects context next
 | P.Command_name (command,next) -> let name=effects.simple_word command in execute_command effects context (next name)
 | P.Command_strerror (code,next) -> let message=effects.strerror code in execute_command effects context (next message)
 | P.Command_report_return (text,status) -> effects.report text context >|= fun () -> status
 | P.Command_report_exit (text,status) -> effects.report text context >>= fun () -> Lwt.fail (effects.command_exit status)
 | P.Command_fail error -> Lwt.fail error
let run_command effects context command = execute_command effects context (P.command_start command)
