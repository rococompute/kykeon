(* OCaml conversion/regex primitives, and an unbounded tail-recursive driver. *)
module P = Shell_predicates
let expr_native : (Regex.t, Re.Group.t) P.expr_intrinsics = {
  P.integer_parse=int_of_string_opt; integer_text=string_of_int; native_word=Fun.id;
  text_compare=compare; text_substring=String.sub;
  regex_compile=(fun text -> match Regex.compile Regex.Bre text with Ok r -> P.Inr r | Error m -> P.Inl m);
  regex_execute=(fun regex text -> Regex.exec regex text); regex_groups=(fun r -> r.Regex.groups);
  regex_offset=(fun g -> Re.Group.offset g 0);
  regex_group=(fun g k -> try Re.Group.get g k with Not_found -> "");
}
let expr_eval_with native args =
  let rec run state = match P.expr_step native state with
    | P.Expr_more state -> run state
    | P.Expr_done value -> Ok value
    | P.Expr_error message -> Error message
  in try run (P.expr_start args) with Failure message -> Error message
let expr_eval = expr_eval_with expr_native

type ('n,'r,'g) test_effects = {
  lookup : bool -> string -> 'n option;
  variable : string -> bool;
  option_flag : P.predicate_option -> bool;
  arithmetic : string -> int;
  clear_rematch : unit -> unit;
  compile : string -> ('r,string) result;
  execute : 'r -> string -> 'g option;
  group_count : 'r -> int;
  group : 'g -> int -> string;
  set : string -> string -> unit;
}
let test_eval_with native effects ~dbl args =
  let rec run = function
    | P.Predicate_resume state -> run (P.test_step native dbl state)
    | P.Predicate_done value -> Ok value
    | P.Predicate_error message -> Error message
    | P.Predicate_lookup (follow,path,next) -> let node=effects.lookup follow path in run (next node)
    | P.Predicate_variable (name,next) -> let present=effects.variable name in run (next present)
    | P.Predicate_option (name,next) -> let enabled=effects.option_flag name in run (next enabled)
    | P.Predicate_arithmetic (text,next) -> let number=effects.arithmetic text in run (next number)
    | P.Predicate_clear_rematch next -> effects.clear_rematch ();run next
    | P.Predicate_compile (pattern,next) -> let compiled=match effects.compile pattern with Ok regex->P.Inr regex|Error message->P.Inl message in run (next compiled)
    | P.Predicate_execute (regex,text,next) -> let matched=effects.execute regex text in run (next matched)
    | P.Predicate_group_count (regex,next) -> let count=effects.group_count regex in run (next count)
    | P.Predicate_group (optional,groups,number,next) ->
        let text=if optional then (try effects.group groups number with Not_found->"") else effects.group groups number in run (next text)
    | P.Predicate_set (name,text,next) -> effects.set name text;run next
    | P.Predicate_captures (groups,index,count,next) -> run (P.capture_step native groups index count next)
  in try run (P.Predicate_resume (P.test_start args)) with Failure message -> Error message
