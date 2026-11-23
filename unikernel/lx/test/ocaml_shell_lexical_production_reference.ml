(* Raw frozen Shell.lex body from57586b7. *)
module Syntax=Shell_parser
let lex src =
  let module L = Shell_lexer in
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
