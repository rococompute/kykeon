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
