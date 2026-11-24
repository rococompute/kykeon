(* Typed bindings for checked find policies; storage, clock and Lwt are native. *)
module P=Find_command
module A=Find_action_native
let pop stream=match !stream with token::rest->stream:=rest;Some token|[]->None
let run ~failure ~catch_bad ~quit ~is_quit ctx args=
 let native={
  P.checked_selection=Find_expression.initial;
  native_create=(fun follow->A.create ctx follow quit);
  native_now=(fun()-> !Vfs.now());native_stream=ref;native_pop=pop;
  checked_predicate=(fun (state : A.state) now stream token->
   let controls=Find_predicate_adapter.{follow=state.follow;maxdepth=state.maxdepth;mindepth=state.mindepth;depth_first=state.depth_first;regex_bre=state.regex_bre}in
   let arg=Find_action.argument(fun()->pop stream)failure in
   match Find_predicate_adapter.build ~now ~arg ~lookup:(A.lookup state)controls token with
   |Ok value->P.Inl value|Error message->P.Inr message);
  checked_action=(fun state stream token->let next()=pop stream in let argument=Find_action.argument next failure in
   match A.compilation state argument next token with Ok op->P.Inl op|Error message->P.Inr message);
  checked_evaluate=A.evaluate;checked_constant=(fun state value->A.evaluate state(Find_action.Noop value));
  checked_print=(fun state suffix->A.evaluate state(Find_action.Print suffix));
  native_primitive=(fun primitive->Find_expression.Prim primitive);
  checked_parse=(fun stream primary->match Find_expression_adapter.parse_with primary stream with Ok value->P.Inl value|Error message->P.Inr message);
  native_bad=(fun message->raise(failure message));
  native_catch_bad=(fun body->match catch_bad body with Ok value->P.Inl value|Error message->P.Inr message);
  native_has_action=(fun state-> !(state.has_action));checked_default=Find_expression.default_action;
  checked_traverse=(fun state paths expression->Find_traversal_adapter.traverse ~cwd:ctx.Cmd.cwd ~follow:state.follow
   ~maxdepth:state.maxdepth ~mindepth:state.mindepth ~depth_first:state.depth_first
   ~is_quit ~evaluate:(Find_expression_adapter.evaluate expression)
   ~flush:(fun()->A.flush state) ~report:ctx.err ~status:state.status paths);
  checked_finish=A.finish;native_bind=Lwt.bind;native_report=ctx.err;
  native_map_status=(fun promise status->Lwt.map(fun()->status)promise)
 }in P.run native args
