(* Typed canonical Lexer/Syntax bridges; no imported representation casts. *)
module P=Shell_lexical
let native={
 P.count=(fun result->result.Shell_lexer.lexical_slots);
 initialize=Array.init;empty_reference=(fun()->ref "");
 bodies=(fun result->result.Shell_lexer.lexical_bodies);
 iterate=(fun callback bodies slots->List.iter(fun entry->ignore(callback entry))bodies;slots);
 get=Array.get;assign=(fun slot text->slot:=text;slot);
 tokens=(fun result->result.Shell_lexer.lexical_tokens);mapping=List.map;
 view=(function Shell_lexer.Lex_word text->P.Word text|Shell_lexer.Lex_op text->P.Operator text
  |Shell_lexer.Lex_redir text->P.Redirect text|Shell_lexer.Lex_heredoc index->P.Heredoc index);
 word=(fun text->Shell_parser.W text);operator=(fun text->Shell_parser.Op text);redirect=(fun text->Shell_parser.Redir text);
 heredoc=(fun slot->Shell_parser.Heredoc slot);
}
let finish native=function
|P.Exhausted->invalid_arg P.budget_error
|P.Ready result->P.materialize(native())result
let run ~lexer native src=finish(fun()->native)(P.after_lex(lexer src))
(* The public Shell wrapper supplies this constructor from its own unit so
   initial empty strings keep the original backend-specific literal aliases. *)
let lex ?(empty_reference=native.P.empty_reference)src=
 finish(fun()->{native with P.empty_reference})(P.after_lex(Shell_lexer.lex src))
