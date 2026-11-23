(* Typed canonical Lexer/Syntax bridges; no imported representation casts. *)
module P=Shell_lexical
let native={
 P.count=(fun result->result.Shell_lexer.lexical_slots);
 initialize=Array.init;reference=(fun text->ref text);
 bodies=(fun result->result.Shell_lexer.lexical_bodies);
 iterate=(fun callback bodies slots->List.iter(fun entry->ignore(callback entry))bodies;slots);
 get=Array.get;assign=(fun slot text->slot:=text;slot);
 tokens=(fun result->result.Shell_lexer.lexical_tokens);mapping=List.map;
 view=(function Shell_lexer.Lex_word text->P.Word text|Shell_lexer.Lex_op text->P.Operator text
  |Shell_lexer.Lex_redir text->P.Redirect text|Shell_lexer.Lex_heredoc index->P.Heredoc index);
 word=(fun text->Shell_parser.W text);operator=(fun text->Shell_parser.Op text);redirect=(fun text->Shell_parser.Redir text);
 heredoc=(fun slot->Shell_parser.Heredoc slot);
}
let run ~lexer native src=match P.after_lex(lexer src)with
|P.Exhausted->invalid_arg P.budget_error
|P.Ready result->P.materialize native result
let lex src=run~lexer:Shell_lexer.lex native src
