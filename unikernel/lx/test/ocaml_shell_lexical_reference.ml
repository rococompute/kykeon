(* Same frozen body with canonical Lexer/Syntax and observed native primitives. *)
module Syntax=Shell_parser
exception Fault of int
exception Harness_failure of string
let events=ref[]and ordinal=ref 0 and fail_at=ref None
let error:exn ref=ref(Fault 0)
let hook=ref(fun (_:string)->())
let slots:string ref array option ref=ref None
let slot_pool:string ref Weak.t list ref=ref[]
let retained_body:((int*string)->unit)option ref=ref None
let retained_token:(Shell_lexer.lexical_token->string ref Shell_parser.token)option ref=ref None
let emit name args=events:=(name,args)::!events;let n= !ordinal in incr ordinal;
 if Some n= !fail_at then raise !error;(!hook)name
module Array=struct include Array
 let init count make=emit"initialize"[string_of_int count];let values=Array.init count(fun index->emit"initializer"[string_of_int index];make index)in slots:=Some values;values
 let get values index=emit"get"[string_of_int index];Array.get values index
end
let reference text=emit"reference"[text];let slot=Stdlib.ref text in let weak=Weak.create 1 in Weak.set weak 0(Some slot);slot_pool:=weak::!slot_pool;slot
let assign slot text=emit"assign"[text];Stdlib.(:=)slot text
module List=struct include List
 let iter callback entries=emit"iterate"[];retained_body:=Some callback;List.iter callback entries
 let map callback tokens=emit"mapping"[];retained_token:=Some callback;List.map(fun token->emit"token"[];callback token)tokens
end
let ref=reference
let(:=)=assign
let using lexer src =
  let module L = struct include Shell_lexer let lex=lexer end in
  match L.lex src with
  | None -> invalid_arg "shell lexer budget exhausted"
  | Some result ->
      let slots = Array.init result.L.lexical_slots (fun _ -> ref "") in
      List.iter (fun (index, body) -> slots.(index) := body) result.L.lexical_bodies;
      List.map (function
        | L.Lex_word text -> Syntax.W text
        | L.Lex_op text -> Syntax.Op text
        | L.Lex_redir text -> Syntax.Redir text
        | L.Lex_heredoc index -> Syntax.Heredoc slots.(index)) result.L.lexical_tokens

(* End frozen materialization bodies. *)
