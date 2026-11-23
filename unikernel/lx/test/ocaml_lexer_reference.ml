(* Original lexer at 2c802b8; test oracle only. *)
open Ocaml_words_reference
module Syntax = Shell_parser

let lex src =
  (* ---- lexing ---- (markers: see "words" above) *)
  let n = String.length src in
  let toks = ref [] and cur = Buffer.create 32 and have = ref false in
  let heredocs = ref [] in
  (* inside [[ ]]: && || < > ( ) are words *)
  let in_dbl = ref false in
  let push () =
    if !have then begin
      let w = Buffer.contents cur in
      if w = "\003[\003[" && not !in_dbl then in_dbl := true else if w = "]]" then in_dbl := false;
      toks := Syntax.W w :: !toks;
      Buffer.clear cur;
      have := false
    end
  in
  let mark k payload = Buffer.add_char cur '\001'; Buffer.add_char cur k; Buffer.add_string cur payload; Buffer.add_char cur '\002' in
  let add s = Buffer.add_string cur s in
  let dollar i ~quoted = scan_dollar src i ~quoted ~mark ~add in
  let backtick i ~quoted =
    let j = match String.index_from_opt src (i + 1) '`' with Some j -> j | None -> n in
    mark (if quoted then 'c' else 'C') (String.sub src (i + 1) (max 0 (j - i - 1)));
    j + 1
  in
  (* the next char ends a reserved word like { or } *)
  let ends_word j = j >= n || (match src.[j] with ' ' | '\t' | '\n' | ';' | ')' | '&' | '|' -> true | _ -> false) in
  let i = ref 0 in
  while !i < n do
    let c = src.[!i] in
    (match c with
    | ' ' | '\t' -> push (); incr i
    | '\n' -> push (); toks := Syntax.Op ";" :: !toks; incr i;
        (* collect pending heredoc bodies *)
        List.iter
          (fun (delim, strip_tabs, slot) ->
            let b = Buffer.create 256 in
            let fin = ref false in
            while (not !fin) && !i < n do
              let e = match String.index_from_opt src !i '\n' with Some e -> e | None -> n in
              let line = String.sub src !i (e - !i) in
              i := e + 1;
              let line = if strip_tabs then (let k = ref 0 in while !k < String.length line && line.[!k] = '\t' do incr k done; drop !k line) else line in
              if line = delim || (String.trim line = delim && not strip_tabs) then fin := true else (Buffer.add_string b line; Buffer.add_char b '\n')
            done;
            slot := Buffer.contents b)
          (List.rev !heredocs);
        heredocs := []
    | '\'' ->
        have := true;
        let j = try String.index_from src (!i + 1) '\'' with Not_found -> n in
        Buffer.add_string cur (String.sub src (!i + 1) (max 0 (j - !i - 1)));
        i := j + 1
    | '"' ->
        have := true;
        incr i;
        while !i < n && src.[!i] <> '"' do
          if src.[!i] = '\\' && !i + 1 < n && (match src.[!i + 1] with '"' | '\\' | '$' | '`' -> true | '\n' -> true | _ -> false) then (if src.[!i + 1] <> '\n' then Buffer.add_char cur src.[!i + 1]; i := !i + 2)
          else if src.[!i] = '$' then i := dollar !i ~quoted:true
          else if src.[!i] = '`' then i := backtick !i ~quoted:true
          else (Buffer.add_char cur src.[!i]; incr i)
        done;
        incr i
    | '\\' when !i + 1 < n -> if src.[!i + 1] <> '\n' then (have := true; Buffer.add_char cur src.[!i + 1]); i := !i + 2
    | '$' -> have := true; i := dollar !i ~quoted:false
    | '`' -> have := true; i := backtick !i ~quoted:false
    | ('*' | '?' | '[') -> have := true; Buffer.add_char cur '\003'; Buffer.add_char cur c; incr i
    | '~' when not !in_dbl && (not !have || in_assignment (Buffer.contents cur)) -> (
        let assignment = !have in
        have := true;
        match tilde_prefix src !i ~assignment with
        | Some (u, j) -> mark 't' u; i := j
        | None -> Buffer.add_char cur '~'; incr i)
    | '#' when not !have -> (match String.index_from_opt src !i '\n' with Some j -> i := j | None -> i := n)
    | ('&' | '|') when !in_dbl && !i + 1 < n && src.[!i + 1] = c -> push (); toks := Syntax.W (String.make 2 c) :: !toks; i := !i + 2
    | ('<' | '>' | '(' | ')' | '|') when !in_dbl -> have := true; Buffer.add_char cur c; incr i
    | ';' when !i + 1 < n && src.[!i + 1] = ';' -> push (); toks := Syntax.Op ";;" :: !toks; i := !i + 2
    | ';' -> push (); toks := Syntax.Op ";" :: !toks; incr i
    | '&' when !i + 1 < n && src.[!i + 1] = '&' -> push (); toks := Syntax.Op "&&" :: !toks; i := !i + 2
    | '|' when !i + 1 < n && src.[!i + 1] = '|' -> push (); toks := Syntax.Op "||" :: !toks; i := !i + 2
    | '|' when !i + 1 < n && src.[!i + 1] = '&' -> push (); toks := Syntax.Redir "2>&" :: !toks; toks := Syntax.W "1" :: List.tl !toks |> (fun l -> Syntax.Op "|" :: Syntax.W "1" :: Syntax.Redir "2>&" :: List.tl l) |> (fun l -> l); i := !i + 2
    | '|' -> push (); toks := Syntax.Op "|" :: !toks; incr i
    | '&' when !i + 1 < n && src.[!i + 1] = '>' -> push (); (if !i + 2 < n && src.[!i + 2] = '>' then (toks := Syntax.Redir "&>>" :: !toks; i := !i + 3) else (toks := Syntax.Redir "&>" :: !toks; i := !i + 2))
    | '&' -> push (); incr i (* background: run in the foreground *)
    | '<' when !i + 1 < n && src.[!i + 1] = '<' && not (!i + 2 < n && src.[!i + 2] = '<') ->
        push ();
        i := !i + 2;
        let strip_tabs = !i < n && src.[!i] = '-' in
        if strip_tabs then incr i;
        while !i < n && src.[!i] = ' ' do incr i done;
        let j = ref !i in
        while !j < n && src.[!j] <> '\n' && src.[!j] <> ' ' && src.[!j] <> ';' && src.[!j] <> '|' && src.[!j] <> '&' && src.[!j] <> ')' && src.[!j] <> '>' && src.[!j] <> '<' do incr j done;
        let raw = String.sub src !i (!j - !i) in
        let quoted = String.contains raw '\'' || String.contains raw '"' || String.contains raw '\\' in
        let delim = String.concat "" (String.split_on_char '\\' (String.concat "" (String.split_on_char '\'' (String.concat "" (String.split_on_char '"' raw))))) in
        let slot = ref "" in
        heredocs := (delim, strip_tabs, slot) :: !heredocs;
        toks := Syntax.Heredoc slot :: !toks;
        (* an unquoted delimiter means the body expands $ and ` *)
        if not quoted then toks := Syntax.W "\001H\002" :: !toks;
        i := !j
    | '<' when !i + 2 < n && src.[!i + 1] = '<' && src.[!i + 2] = '<' ->
        (* <<< here-string: the next word, plus a newline *)
        push (); i := !i + 3; toks := Syntax.Redir "<<<" :: !toks
    | '>' | '<' ->
        let fdpfx = if !have && (let s = Buffer.contents cur in String.length s = 1 && s.[0] >= '0' && s.[0] <= '9') then (let s = Buffer.contents cur in Buffer.clear cur; have := false; s) else "" in
        push ();
        let op =
          if c = '>' && !i + 1 < n && src.[!i + 1] = '>' then (i := !i + 2; ">>")
          else if c = '>' && !i + 1 < n && src.[!i + 1] = '|' then (i := !i + 2; ">") (* >| ignores noclobber *)
          else if !i + 1 < n && src.[!i + 1] = '&' then (i := !i + 2; String.make 1 c ^ "&")
          else (incr i; String.make 1 c)
        in
        toks := Syntax.Redir (fdpfx ^ op) :: !toks
    | '(' when !i + 1 < n && src.[!i + 1] = ')' && !have && Buffer.length cur > 0 && Buffer.nth cur (Buffer.length cur - 1) = '=' ->
        (* x=() : an empty array, kept as a word *)
        Buffer.add_string cur "()"; i := !i + 2
    | '(' when !have && Buffer.length cur > 0 && Buffer.nth cur (Buffer.length cur - 1) = '=' ->
        (* x=(a b c): an array, kept as the words' text *)
        let j = close_paren src !i in
        Buffer.add_string cur (String.sub src (!i + 1) (max 0 (j - !i - 2))); i := j
    | '(' when !i + 1 < n && src.[!i + 1] = ')' -> push (); toks := Syntax.Op "()" :: !toks; i := !i + 2
    | '(' when (not !have) && !i + 1 < n && src.[!i + 1] = '(' ->
        (* (( arithmetic )) as a command *)
        let j = close_paren src !i in
        toks := Syntax.W ("\001A" ^ String.sub src (!i + 2) (max 0 (j - !i - 4)) ^ "\002") :: Syntax.W "((" :: !toks;
        i := j
    | '(' | ')' -> push (); toks := Syntax.Op (String.make 1 c) :: !toks; incr i
    | '{' when (not !have) && ends_word (!i + 1) -> toks := Syntax.Op "{" :: !toks; incr i
    | '}' when (not !have) && ends_word (!i + 1) -> toks := Syntax.Op "}" :: !toks; incr i
    | c -> have := true; Buffer.add_char cur c; incr i)
  done;
  push ();
  List.rev !toks
