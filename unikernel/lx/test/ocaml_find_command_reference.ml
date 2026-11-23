(* Top-level find from 9c48b01, adapted only at existing checked/native boundaries. *)
module P=Find_command
exception Bad of string
let run native args=
 let(follow,paths),tokens=native.P.checked_selection args in
 let state=native.P.native_create follow in
 let now=native.P.native_now()in
 let stream=native.P.native_stream tokens in
 let primary()=
  match native.P.native_pop stream with
  |None->native.P.native_bad"invalid expression"
  |Some token->match native.P.checked_predicate state now stream token with
  |P.Inr message->native.P.native_bad message
  |P.Inl(Some primitive)->native.P.native_primitive primitive
  |P.Inl None->match native.P.checked_action state stream token with
   |P.Inr message->native.P.native_bad message
   |P.Inl op->native.P.native_primitive(native.P.checked_evaluate state op)
 in
 match(if tokens=[]then native.P.native_primitive(native.P.checked_constant state true)else
  match native.P.checked_parse stream primary with P.Inl tree->tree|P.Inr message->native.P.native_bad message)with
 |exception Bad message->native.P.native_map_status(native.P.native_report("find: "^message^"\n"))1
 |expression->
  let expression=native.P.checked_default(native.P.native_has_action state)expression(native.P.checked_print state"\n")in
  native.P.native_bind(native.P.checked_traverse state paths expression)(fun()->native.P.checked_finish state)
